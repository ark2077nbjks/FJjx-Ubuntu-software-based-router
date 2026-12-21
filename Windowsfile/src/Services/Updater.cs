using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Text.Json;

namespace NetPanel.Services;

/// <summary>面板自更新：查 GitHub Release → 下载 → 换文件 → 重启</summary>
public static class Updater
{
    private const string Owner = "ark2077nbjks";
    private const string Repo = "FJjx-Ubuntu-software-based-router";

    public sealed record ReleaseInfo(string Tag, string AssetUrl, long Size, string Sha256);

    public static string CurrentVersion()
    {
        var v = System.Reflection.Assembly.GetExecutingAssembly().GetName().Version;
        return v == null ? "0.0.0" : $"{v.Major}.{v.Minor}.{v.Build}";
    }

    /// <summary>查最新 Release（超时 15 秒；不弹认证框）</summary>
    public static async Task<(ReleaseInfo? Info, string Error)> CheckAsync(CancellationToken cancellationToken = default)
    {
        using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(15) };
        http.DefaultRequestHeaders.UserAgent.ParseAdd("NetPanel-Updater");
        return await CheckAsync(http, cancellationToken).ConfigureAwait(false);
    }

    internal static async Task<(ReleaseInfo? Info, string Error)> CheckAsync(HttpClient http, CancellationToken cancellationToken)
    {
        try
        {
            // 与另一条产品线（openwrt-lite）共用仓库：/releases/latest 只有一个全局指针，
            // 会被对方的 Release 占走。改为翻 Release 列表，按面板 tag 规则挑最新的那条。
            JsonElement picked = default;
            var found = false;
            for (var page = 1; page <= 10 && !found; page++)
            {
                var url = $"https://api.github.com/repos/{Owner}/{Repo}/releases?per_page=100&page={page}";
                using var doc = JsonDocument.Parse(await http.GetStringAsync(url, cancellationToken).ConfigureAwait(false));
                if (doc.RootElement.ValueKind != JsonValueKind.Array)
                    return (null, "发布列表格式无效");
                var count = 0;
                foreach (var item in doc.RootElement.EnumerateArray())
                {
                    count++;
                    if (item.TryGetProperty("draft", out var draft) && draft.GetBoolean()) continue;
                    if (item.TryGetProperty("prerelease", out var pre) && pre.GetBoolean()) continue;
                    var itemTag = item.TryGetProperty("tag_name", out var tagProp) ? tagProp.GetString() ?? "" : "";
                    if (!Regex.IsMatch(itemTag, @"\A[vV]?[0-9]+\.[0-9]+\.[0-9]+(-rc\.[1-9][0-9]*)?\z")) continue;
                    picked = item.Clone();
                    found = true;
                    break;
                }
                if (count == 0) break;
            }
            if (!found) return (null, "未找到面板发布版本");
            var root = picked;
            var tag = root.GetProperty("tag_name").GetString() ?? "";

            var assets = root.GetProperty("assets").EnumerateArray().ToArray();
            JsonElement RequireAsset(string name)
            {
                var matches = assets.Where(a => string.Equals(a.GetProperty("name").GetString(), name,
                    StringComparison.OrdinalIgnoreCase)).ToArray();
                var expected = $"https://github.com/{Owner}/{Repo}/releases/download/{tag}/{name}";
                if (matches.Length != 1 || matches[0].GetProperty("browser_download_url").GetString() != expected)
                    throw new InvalidDataException($"发布附件 {name} 缺失、重复或地址不符");
                return matches[0];
            }

            var exe = RequireAsset("NetPanel.exe");
            var size = exe.GetProperty("size").GetInt64();
            if (size < 200_000) return (null, "发布附件过小，不像面板程序"); // 沿用原下载大小下限。
            var manifest = RequireAsset("SHA256SUMS");
            var sums = await http.GetStringAsync(manifest.GetProperty("browser_download_url").GetString(),
                cancellationToken).ConfigureAwait(false);
            var lines = sums.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                .Select(line => line.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries))
                .Where(parts => parts.Length > 0 && parts[^1].Equals("NetPanel.exe", StringComparison.OrdinalIgnoreCase))
                .ToArray();
            if (lines.Length != 1 || lines[0].Length != 2 || !Regex.IsMatch(lines[0][0], "^[A-Fa-f0-9]{64}$"))
                return (null, "SHA256SUMS 缺少唯一有效的 NetPanel.exe 摘要");
            var hash = lines[0][0];
            if (exe.TryGetProperty("digest", out var digest) && digest.GetString() is string apiDigest
                && !apiDigest.Equals("sha256:" + hash, StringComparison.OrdinalIgnoreCase))
                return (null, "GitHub 附件摘要与 SHA256SUMS 不符");
            return (new ReleaseInfo(tag, exe.GetProperty("browser_download_url").GetString()!, size, hash), "");
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex)
        {
            return (null, "检查失败：" + ex.Message);
        }
    }

    /// <summary>tag（v1.33.2）是否比当前版本新</summary>
    public static bool IsNewer(string tag)
    {
        var clean = (tag ?? "").TrimStart('v', 'V');
        if (!Version.TryParse(clean, out var remote)) return false;
        var cur = System.Reflection.Assembly.GetExecutingAssembly().GetName().Version ?? new Version(0, 0);
        return remote > new Version(cur.Major, cur.Minor, Math.Max(cur.Build, 0));
    }

    /// <summary>只向调用方交付完整且校验通过的独立临时文件。</summary>
    public static async Task<(bool Ok, string Msg, string Path)> DownloadAsync(
        ReleaseInfo info,
        Action<long, long>? progress = null,
        CancellationToken cancellationToken = default)
    {
        using var http = new HttpClient { Timeout = TimeSpan.FromMinutes(5) };
        http.DefaultRequestHeaders.UserAgent.ParseAdd("NetPanel-Updater");
        return await DownloadAsync(http, info, AppPaths.TmpDir, progress, cancellationToken).ConfigureAwait(false);
    }

    internal static async Task<(bool Ok, string Msg, string Path)> DownloadAsync(
        HttpClient http, ReleaseInfo info, string directory, Action<long, long>? progress, CancellationToken cancellationToken)
    {
        var path = Path.Combine(directory, $"netpanel-{Guid.NewGuid():N}.exe");
        var discard = false;
        try
        {
            Directory.CreateDirectory(directory);
            using var resp = await http.GetAsync(info.AssetUrl, HttpCompletionOption.ResponseHeadersRead, cancellationToken)
                .ConfigureAwait(false);
            resp.EnsureSuccessStatusCode();
            using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            long got = 0;
            await using (var src = await resp.Content.ReadAsStreamAsync(cancellationToken).ConfigureAwait(false))
            await using (var dst = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                discard = true;
                var buf = new byte[81920];
                int n;
                while ((n = await src.ReadAsync(buf.AsMemory(), cancellationToken).ConfigureAwait(false)) > 0)
                {
                    got += n;
                    if (got > info.Size) throw new InvalidDataException("附件超过发布大小");
                    hash.AppendData(buf, 0, n);
                    await dst.WriteAsync(buf.AsMemory(0, n), cancellationToken).ConfigureAwait(false);
                    progress?.Invoke(got, info.Size);
                }
            }
            cancellationToken.ThrowIfCancellationRequested();
            if (got != info.Size || !Convert.ToHexString(hash.GetHashAndReset()).Equals(info.Sha256, StringComparison.OrdinalIgnoreCase))
                return (false, "下载的面板大小或 SHA256 不符，已取消更新", "");
            discard = false;
            return (true, $"下载完成 {got / 1024.0 / 1024.0:F1} MB", path);
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex)
        {
            return (false, "下载失败：" + ex.Message, "");
        }
        finally
        {
            if (discard) try { File.Delete(path); } catch { }
        }
    }

    // 先复制到目标同目录再校验，避免下载后文件被改或复制中断时损坏现有程序。
    internal const string ReplaceFileScript = """
function Replace-Panel($src, $dst, $expected) {
    $stage = $dst + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
    [IO.File]::Copy($src, $stage, $false)
    try {
        $actual = (Get-FileHash -LiteralPath $stage -Algorithm SHA256 -ErrorAction Stop).Hash
        if ($actual -ne $expected) { throw [IO.InvalidDataException]::new('SHA256 mismatch') }
        [IO.File]::Replace($stage, $dst, [System.Management.Automation.Language.NullString]::Value)
    } finally {
        if ([IO.File]::Exists($stage)) { [IO.File]::Delete($stage) }
    }
}
""";

    /// <summary>本地切换版本没有远端清单，使用已保留副本当前的摘要。</summary>
    public static bool LaunchUpdater(string newExe, string targetExe, out string error, string? expectedHash = null)
    {
        error = "";
        try
        {
            var downloaded = expectedHash != null;
            if (!downloaded)
            {
                using var local = File.OpenRead(newExe);
                expectedHash = Convert.ToHexString(SHA256.HashData(local));
            }
            if (!Regex.IsMatch(expectedHash!, @"\A[A-Fa-f0-9]{64}\z"))
                throw new InvalidDataException("面板校验值无效");
            Directory.CreateDirectory(AppPaths.TmpDir);
            var ps1 = Path.Combine(AppPaths.TmpDir, $"netpanel-update-{Guid.NewGuid():N}.ps1");
            var script = $$"""
param([string]$src,[string]$dst,[int]$procId,[string]$log,[string]$expected,[switch]$downloaded)
$ErrorActionPreference = 'Stop'
{{ReplaceFileScript}}
function Note($m) { Add-Content -LiteralPath $log -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $m) -ErrorAction SilentlyContinue }
Note ("等待面板退出 pid=" + $procId)
for ($i = 0; $i -lt 120; $i++) {
    if (-not (Get-Process -Id $procId -ErrorAction SilentlyContinue)) { break }
    Start-Sleep -Milliseconds 500
}
Start-Sleep -Milliseconds 700
$installed = $false
for ($k = 1; $k -le 30; $k++) {
    try {
        Replace-Panel $src $dst $expected
        $installed = $true
        break
    } catch [IO.InvalidDataException] {
        Note '面板摘要不符，保留旧版'
        break
    } catch {
        Note ("第 " + $k + " 次失败：" + $_.Exception.Message)
        Start-Sleep -Milliseconds 700
    }
}
if ($downloaded) { Remove-Item -LiteralPath $src -ErrorAction SilentlyContinue }
Remove-Item -LiteralPath $PSCommandPath -ErrorAction SilentlyContinue
Start-Process -FilePath $dst
if (-not $installed) { exit 1 }
""";
            File.WriteAllText(ps1, script, new UTF8Encoding(true)); // Windows PowerShell 5 依靠 BOM 识别中文。
            var psi = new ProcessStartInfo("powershell.exe")
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden
            };
            foreach (var arg in new[] { "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-ExecutionPolicy",
                "Bypass", "-File", ps1, "-src", newExe, "-dst", targetExe, "-procId", Environment.ProcessId.ToString(),
                "-log", Path.Combine(AppPaths.LogDir, "update.log"), "-expected", expectedHash! })
                psi.ArgumentList.Add(arg);
            if (downloaded) psi.ArgumentList.Add("-downloaded");
            using var process = Process.Start(psi);
            return process != null;
        }
        catch (Exception ex)
        {
            error = ex.Message;
            return false;
        }
    }

    /// <summary>当前 exe 的完整路径（单文件发布也准）</summary>
    public static string CurrentExePath()
    {
        var p = Environment.ProcessPath;
        if (!string.IsNullOrEmpty(p) && p.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) return p;
        return System.IO.Path.Combine(AppContext.BaseDirectory, "NetPanel.exe");
    }
}
