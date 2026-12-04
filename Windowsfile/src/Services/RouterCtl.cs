using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Net;
using System.Net.Sockets;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

namespace NetPanel.Services;

/// <summary>远端遥控（grayrouter-ctl）：切模式 / 回滚 / 加固，装一次后不用密码。</summary>
public static class RouterCtl
{
    public static string Script => LoadEmbeddedResource("grayrouter-ctl.sh");
    public static string Service => LoadEmbeddedResource("grayrouter-ctl.service");
    public static string PathUnit => LoadEmbeddedResource("grayrouter-ctl.path");
    private static string TmpfilesTemplate => LoadEmbeddedResource("grayrouter-tmpfiles.conf");

    private static string LoadEmbeddedResource(string name)
    {
        using var stream = typeof(RouterCtl).Assembly.GetManifestResourceStream(name)
            ?? throw new InvalidOperationException($"缺少 {name} 嵌入资源");
        using var reader = new StreamReader(stream, Encoding.UTF8);
        return reader.ReadToEnd();
    }

    public const string Install = """
#!/usr/bin/env bash
# ============================================================
#  安装 grayrouter-ctl（面板遥控）：只需要 sudo 执行一次
#  用法：sudo bash grayrouter-ctl/install-ctl.sh
# ============================================================
set -uo pipefail
SRC=$(cd "$(dirname "$0")" && pwd)
[ "$(id -u)" -eq 0 ] || { echo "需要 root：sudo bash grayrouter-ctl/install-ctl.sh"; exit 1; }

echo "[1/5] 安装程序"
install -m 755 "$SRC/grayrouter-ctl.sh" /usr/local/bin/grayrouter-ctl.sh || exit 1
install -m 644 "$SRC/grayrouter-ctl.service" /etc/systemd/system/grayrouter-ctl.service || exit 1
install -m 644 "$SRC/grayrouter-ctl.path" /etc/systemd/system/grayrouter-ctl.path || exit 1
install -d -m 755 /etc/tmpfiles.d

echo "[2/5] 准备请求 / 结果文件"
mkdir -p /etc/grayrouter
GR_USER="${SUDO_USER:-$(id -un)}"
getent passwd "$GR_USER" >/dev/null 2>&1 || { echo "面板账号不存在：$GR_USER"; exit 1; }
GR_GROUP=$(id -gn "$GR_USER" 2>/dev/null) || { echo "无法读取面板账号主组：$GR_USER"; exit 1; }
printf 'GR_USER="%s"\n' "$GR_USER" > /etc/grayrouter/ctl.conf
chown root:root /etc/grayrouter/ctl.conf
chmod 640 /etc/grayrouter/ctl.conf
echo "      账号：$GR_USER（脚本从它的家目录找）"
sed "s/@GR_GROUP@/$GR_GROUP/g" "$SRC/grayrouter-tmpfiles.conf" > /etc/tmpfiles.d/grayrouter.conf
chown root:root /etc/tmpfiles.d/grayrouter.conf
chmod 644 /etc/tmpfiles.d/grayrouter.conf
systemd-tmpfiles --create /etc/tmpfiles.d/grayrouter.conf || { echo "创建运行时 IPC 失败"; exit 1; }
touch /var/log/grayrouter-ctl.log; chmod 644 /var/log/grayrouter-ctl.log

echo "[3/5] 重载 systemd"
systemctl daemon-reload

echo "[4/5] 启动监听"
systemctl enable --now grayrouter-ctl.path

echo "[5/5] 检查"
systemctl is-active grayrouter-ctl.path
echo
echo "✅ 装好了：面板现在可以切模式 / 回滚 / 加固伪装，都不用输密码"
echo "   日志：/var/log/grayrouter-ctl.log"
""";


    private static readonly string[] Names =
        { "grayrouter-ctl.sh", "grayrouter-ctl.service", "grayrouter-ctl.path", "grayrouter-tmpfiles.conf", "install-ctl.sh" };

    private static string StageFiles()
    {
        var dir = Path.Combine(AppPaths.TmpDir, "grctl");
        Directory.CreateDirectory(dir);
        var map = new (string Name, string Body)[]
        {
            ("grayrouter-ctl.sh", Script),
            ("grayrouter-ctl.service", Service),
            ("grayrouter-ctl.path", PathUnit),
            ("grayrouter-tmpfiles.conf", TmpfilesTemplate),
            ("install-ctl.sh", Install),
        };
        foreach (var (name, body) in map)
            File.WriteAllText(Path.Combine(dir, name), body.Replace("\r\n", "\n"), new UTF8Encoding(false));
        return dir;
    }

    /// <summary>远端装没装（systemd 单元在 + 改 WiFi 名脚本在）</summary>
    public static async Task<bool> IsInstalledAsync(RemoteConfig cfg)
    {
        if (!cfg.IsConfigured) return false;
        var (rc, o, _) = await Remote.RunAsync("ssh.exe",
            Remote.BaseArgs(cfg, true) + cfg.Target +
            " \"test -f /etc/systemd/system/grayrouter-ctl.path && echo YES\"");
        return rc == 0 && o.Contains("YES");
    }

    /// <summary>上传 + 弹真终端跑 sudo 安装（只需这一次密码）</summary>
    public static async Task<(bool Ok, string Detail)> InstallAsync(RemoteConfig cfg)
    {
        if (!cfg.IsConfigured) return (false, "还没配置远端地址");

        var dir = StageFiles();
        var (rc, _, err) = await Remote.RunAsync("ssh.exe",
            Remote.BaseArgs(cfg, true) + cfg.Target + " \"mkdir -p ~/grayrouter-ctl\"");
        if (rc != 0) return (false, "连不上远端：" + err.Trim());

        var files = string.Join(" ", Names.Select(n => "\"" + Path.Combine(dir, n) + "\""));
        var (rc2, o2, e2) = await Remote.RunAsync("scp.exe",
            "-q -P " + cfg.Port + " -o StrictHostKeyChecking=accept-new " + files + " " + cfg.Target + ":~/grayrouter-ctl/");
        if (rc2 != 0)
            return (false, "上传失败：" + (string.IsNullOrWhiteSpace(e2) ? o2 : e2).Trim());

        Remote.RunInTerminal(cfg, "安装遥控助手", "sudo bash ~/grayrouter-ctl/install-ctl.sh");
        return (true, "文件已上传，终端里输一次密码即可");
    }

    /// <summary>切 5GHz（远端自带 150 秒死手回滚）</summary>
    public static Task<(bool Ok, string Detail)> Set5GAsync(RemoteConfig cfg, int channel = 36, Action<string>? progress = null)
        => RunAsync(cfg, "wifi-5g " + channel, progress);

    /// <summary>切回 2.4GHz</summary>
    public static Task<(bool Ok, string Detail)> Set2GAsync(RemoteConfig cfg, int channel = 6, Action<string>? progress = null)
        => RunAsync(cfg, "wifi-2g " + channel, progress);

    /// <summary>发一条命令，等远端执行完（最多等 4 分钟）</summary>
    private static readonly SemaphoreSlim _gate = new(1, 1);
    private static int _seq;

    /// <summary>连续失败次数：给面板的轮询做指数退避用（成功一次就归零）</summary>
    public static int Fails { get; private set; }

    /// <summary>按失败次数放大轮询间隔：基础 3s → 6/12/24…，封顶 maxSec</summary>
    public static TimeSpan Backoff(TimeSpan baseIv, int maxSec = 300)
    {
        if (Fails <= 0) return baseIv;
        double s = baseIv.TotalSeconds * Math.Pow(2, Math.Min(Fails, 6));
        return TimeSpan.FromSeconds(Math.Min(maxSec, Math.Max(baseIv.TotalSeconds, s)));
    }

    /// <summary>同一条通道同一时刻只能有一个请求：远端只会执行「最新一条」，并发会互相顶掉。</summary>
    public static async Task<(bool Ok, string Detail)> RunAsync(
        RemoteConfig cfg,
        string cmd,
        Action<string>? progress = null,
        CancellationToken cancellationToken = default)
    {
        await _gate.WaitAsync(cancellationToken);
        try
        {
            var r = await RunCoreAsync(cfg, cmd, progress, cancellationToken);
            if (r.Ok) Fails = 0;
            else Fails = Math.Min(Fails + 1, 6);
            return r;
        }
        finally { _gate.Release(); }
    }

    public static Task<(bool Ok, string Detail)> RunDeviceAsync(
        RemoteConfig cfg,
        string cmd,
        Action<string>? progress = null,
        CancellationToken cancellationToken = default)
    {
        if (!IsAllowedDeviceCommand(cmd))
            return Task.FromResult<(bool, string)>((false, "设备命令参数无效"));
        return RunAsync(cfg, cmd, progress, cancellationToken);
    }

    public static Task<(bool Ok, string Detail)> RunSystemUpdateAsync(
        RemoteConfig cfg,
        string cmd,
        Action<string>? progress = null,
        CancellationToken cancellationToken = default)
    {
        if (!IsAllowedSystemUpdateCommand(cmd))
            return Task.FromResult<(bool, string)>((false, "系统更新命令参数无效"));
        return RunAsync(cfg, cmd, progress, cancellationToken);
    }

    private static bool IsAllowedSystemUpdateCommand(string cmd)
    {
        var parts = cmd.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length == 1)
        {
            return parts[0] is "rescue" or "panic" or "restore-scripts";
        }

        if (parts.Length == 2)
        {
            return parts[0] switch
            {
                "script-update" => parts[1] == "preview",
                "script-rollback" => parts[1] == "previous" || Regex.IsMatch(parts[1], @"^[0-9]+\.[0-9]+\.[0-9]+$"),
                "scriptpack-version-set" => parts[1] == "unknown" || Regex.IsMatch(parts[1], @"^[0-9]+\.[0-9]+\.[0-9]+$"),
                _ => false,
            };
        }

        return parts.Length == 3
            && parts[0] == "script-update"
            && parts[1] == "apply"
            && parts[2] == "--dry-run";
    }

    private static bool IsAllowedDeviceCommand(string cmd)
    {
        var parts = cmd.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length == 0) return false;

        return parts[0] switch
        {
            "dev-block" or "dev-unblock" => parts.Length == 2 && Regex.IsMatch(parts[1], @"^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$"),
            "dev-unblock-all" or "dev-list" or "lease-list" => parts.Length == 1,
            "lease-set" => parts.Length == 3 && Regex.IsMatch(parts[1], @"^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$") &&
                IPAddress.TryParse(parts[2], out var leaseIp) && leaseIp.AddressFamily == AddressFamily.InterNetwork,
            "lease-del" => parts.Length == 2 && Regex.IsMatch(parts[1], @"^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$"),
            "limit-set" => parts.Length is 3 or 4 && IPAddress.TryParse(parts[1], out var limitIp) &&
                limitIp.AddressFamily == AddressFamily.InterNetwork && IsLimit(parts[2]) &&
                (parts.Length == 3 || IsLimit(parts[3])),
            "limit-del" => parts.Length == 2 && IPAddress.TryParse(parts[1], out var deleteIp) &&
                deleteIp.AddressFamily == AddressFamily.InterNetwork,
            _ => false,
        };
    }

    private static bool IsLimit(string value) =>
        Regex.IsMatch(value, @"^[0-9]{1,6}$") &&
        int.TryParse(value, out var limit) && (limit == 0 || limit is >= 64 and <= 999999);

    private static string NewId()
        => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds().ToString() + (_seq++ % 1000).ToString("D3");

    private static async Task<(bool Ok, string Detail)> RunCoreAsync(
        RemoteConfig cfg,
        string cmd,
        Action<string>? progress = null,
        CancellationToken cancellationToken = default)
    {
        if (!cfg.IsConfigured) return (false, "还没配置远端地址");

        var id = NewId();
        var writeFor = new Func<string, string>(wid =>
            "echo '" + wid + " " + cmd + "' > /run/grayrouter/request 2>/dev/null && echo CTL_OK");
        var (rc, o, e) = await Remote.RunAsync("ssh.exe",
            Remote.BaseArgs(cfg, true) + cfg.Target + " \"" + writeFor(id) + "\"",
            cancellationToken: cancellationToken);
        var txt = (o + e).Trim();
        if (rc != 0 || !txt.Contains("CTL_OK"))
            return (false, "远端没接受命令——遥控助手可能还没装（先点「安装遥控」）");

        var miss = 0;
        var retries = 0;
        for (int i = 0; i < 80; i++)
        {
            // 单文件通道的已知问题：别的写者（如 SQM 轮询）覆盖 request 会让本条命令被静默吞掉。
            // 轮询中每约 8 秒用新 id 重写一次（最多 3 次）；换新 id 是为了绕开 ctl 的 SEEN 去重。
            if (i > 0 && i % 15 == 0 && retries < 3)
            {
                retries++;
                id = NewId();
                await Remote.RunAsync("ssh.exe", Remote.BaseArgs(cfg, true) + cfg.Target + " \"" + writeFor(id) + "\"",
                    cancellationToken: cancellationToken);
            }
            // 快起步：前 12 次 0.4 秒一探，之后 1 秒，再往后 3 秒；短命令（读状态/列租约）不再干等 3 秒
            var waitMs = i < 12 ? 400 : i < 30 ? 1000 : 3000;
            await Task.Delay(waitMs, cancellationToken);
            var elapsed = (i < 12 ? (i + 1) * 0.4 : i < 30 ? 4.8 + (i - 11) * 1.0 : 4.8 + 18 + (i - 29) * 3.0);
            progress?.Invoke(i < 5 ? "正在执行…" : "还在跑（" + (int)elapsed + " 秒）…");

            var (rc2, out2, _) = await Remote.RunAsync("ssh.exe",
                Remote.BaseArgs(cfg, true) + cfg.Target + " \"cat /run/grayrouter/res/" + id + ".json 2>/dev/null || cat /run/grayrouter/result.json 2>/dev/null\"",
                cancellationToken: cancellationToken);
            if (rc2 != 0 || string.IsNullOrWhiteSpace(out2))
            {
                // 切模式/切频段时远端会断开几十秒，连不上是正常的；但别死等到 4 分钟
                miss++;
                if (miss >= 16)
                    return (false, "远端连不上了（切换时正常现象）。等 Wi-Fi 回来点「刷新」看结果；" +
                                   "要确认就去看远端的 /var/log/grayrouter-ctl.log");
                continue;
            }
            miss = 0;

            try
            {
                using var doc = JsonDocument.Parse(out2.Trim());
                var root = doc.RootElement;
                var rid = root.TryGetProperty("id", out var rEl) ? rEl.ToString() : "";
                var state = root.TryGetProperty("state", out var sEl) ? (sEl.GetString() ?? "") : "";
                var msg = root.TryGetProperty("msg", out var mEl) ? (mEl.GetString() ?? "") : "";

                if (rid != id) continue;
                if (state == "running") continue;
                if (state == "done") return (true, string.IsNullOrWhiteSpace(msg) ? "完成" : msg);
                if (state == "unknown") return (false, "远端不认识这条命令：" + msg);
                var code = root.TryGetProperty("exit", out var eEl) ? eEl.ToString() : "?";
                return (false, "执行失败（exit " + code + "）：" + msg);
            }
            catch { }
        }
        return (false, "等太久了（4 分钟）——去远端看 /var/log/grayrouter-ctl.log");
    }
}
