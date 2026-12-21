using System.Net;
using System.Security.Cryptography;
using System.Text.Json;
using NetPanel.Services;
using Xunit;

namespace NetPanel.Tests;

public sealed class UpdaterContractTests : IDisposable
{
    private const string Exe = "NetPanel.exe";
    private const string Sums = "SHA256SUMS";
    private readonly string _tmp = Path.Combine(AppContext.BaseDirectory, "../../../../../..", "tmp", "release-contract", Guid.NewGuid().ToString("N"));
    private readonly byte[] _bytes = new byte[200_000]; // 沿用更新器的最小 EXE 大小。
    private static string Digest(byte[] bytes) => Convert.ToHexString(SHA256.HashData(bytes));

    private sealed class Assets(string[] names, string sums, byte[] bytes) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
        {
            const string root = "https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases/download/v1.52.0/";
            var json = JsonSerializer.Serialize(new[]
            {
                new
                {
                    tag_name = "v1.52.0", draft = false, prerelease = false,
                    assets = names.Select(name => new { name, size = name == Exe ? bytes.Length : sums.Length,
                                                        browser_download_url = root + name })
                }
            });
            HttpContent content = request.RequestUri!.Segments.Last() switch
            {
                "releases" => new StringContent(json),
                Sums => new StringContent(sums),
                Exe => new ByteArrayContent(bytes),
                _ => throw new InvalidOperationException()
            };
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = content });
        }
    }

    private sealed class MixedReleases(string sums, byte[] bytes) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
        {
            const string root = "https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases/download/v1.52.0/";
            var panel = new
            {
                tag_name = "v1.52.0", draft = false, prerelease = false,
                assets = new[] { Exe, Sums }.Select(name => new { name, size = name == Exe ? bytes.Length : sums.Length,
                                                                   browser_download_url = root + name }).ToArray()
            };
            var other = new { tag_name = "openwrt-lite-v0.7.9", draft = false, prerelease = false, assets = Array.Empty<object>() };
            var json = JsonSerializer.Serialize(new object[] { other, panel });
            HttpContent content = request.RequestUri!.Segments.Last() switch
            {
                "releases" => new StringContent(json),
                Sums => new StringContent(sums),
                Exe => new ByteArrayContent(bytes),
                _ => throw new InvalidOperationException()
            };
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = content });
        }
    }

    [Fact]
    public async Task PicksPanelReleaseAmongOtherProductLineReleases()
    {
        var sums = $"{Digest(_bytes)}  {Exe}\n";
        using var http = new HttpClient(new MixedReleases(sums, _bytes));
        var (release, error) = await Updater.CheckAsync(http, default);
        Assert.True(release != null, error);
        Assert.Equal("v1.52.0", release!.Tag);
    }

    [Fact]
    public async Task VerifiedDownloadUsesExportedAssets()
    {
        var folder = Environment.GetEnvironmentVariable("NETPANEL_TEST_RELEASE");
        var names = folder == null ? [Exe, Sums] : Directory.GetFiles(folder).Select(p => Path.GetFileName(p)).ToArray();
        var bytes = folder == null ? _bytes : File.ReadAllBytes(Path.Combine(folder, Exe));
        var sums = folder == null ? $"{Digest(bytes)}  {Exe}\n" : File.ReadAllText(Path.Combine(folder, Sums));
        using var http = new HttpClient(new Assets(names, sums, bytes));
        var (release, error) = await Updater.CheckAsync(http, default);
        Assert.True(release != null, error);
        var result = await Updater.DownloadAsync(http, release, _tmp, null, default);
        Assert.True(result.Ok, result.Msg);
        using var stream = File.OpenRead(result.Path);
        Assert.Equal(Digest(bytes), Convert.ToHexString(SHA256.HashData(stream)));
        if (folder != null) File.WriteAllText(Path.Combine(folder, "..", "verified.txt"), release.Sha256);
    }

    [Theory]
    [InlineData("NetPanel-1.52.0.zip,SHA256SUMS")]
    [InlineData("NetPanel.exe")]
    [InlineData("NetPanel.exe,NetPanel.exe,SHA256SUMS")]
    [InlineData("NetPanel.exe,SHA256SUMS,SHA256SUMS")]
    public async Task MissingOrDuplicateAssetFails(string names)
    {
        using var http = new HttpClient(new Assets(names.Split(','), $"{Digest(_bytes)}  {Exe}\n", _bytes));
        Assert.Null((await Updater.CheckAsync(http, default)).Info);
    }

    [Theory]
    [InlineData("HASH  NetPanel-1.52.0.zip\n")]
    [InlineData("HASH  other/NetPanel.exe\n")]
    [InlineData("HASH  NetPanel.exe\nHASH  NetPanel.exe\n")]
    [InlineData("bad  NetPanel.exe\n")]
    public async Task MissingOrAmbiguousDigestFails(string sums)
    {
        using var http = new HttpClient(new Assets([Exe, Sums], sums.Replace("HASH", Digest(_bytes)), _bytes));
        Assert.Null((await Updater.CheckAsync(http, default)).Info);
    }

    [Fact]
    public async Task SameSizeTamperingLeavesExistingFilesUntouched()
    {
        Directory.CreateDirectory(_tmp);
        var previous = Path.Combine(_tmp, "netpanel-new.exe");
        File.WriteAllText(previous, "existing");
        var sums = $"{Digest(_bytes)}  {Exe}\n";
        _bytes[0] ^= 1;
        using var http = new HttpClient(new Assets([Exe, Sums], sums, _bytes));
        var (release, _) = await Updater.CheckAsync(http, default);
        Assert.NotNull(release);
        var result = await Updater.DownloadAsync(http, release, _tmp, null, default);
        Assert.False(result.Ok);
        Assert.Empty(result.Path);
        Assert.Equal("existing", File.ReadAllText(previous));
        Assert.Single(Directory.GetFiles(_tmp));
    }

    [Theory]
    [InlineData("original", true)]
    [InlineData("tampered", false)]
    [InlineData(null, false)]
    public async Task ReplacementRechecksStagedFile(string? candidate, bool valid)
    {
        // 仅对临时文本执行生产替换函数，不启动面板。
        if (!OperatingSystem.IsWindows()) return;
        Directory.CreateDirectory(_tmp);
        var src = Path.Combine(_tmp, "source.txt");
        var dst = Path.Combine(_tmp, "target.txt");
        if (candidate != null) File.WriteAllText(src, candidate);
        File.WriteAllText(dst, "existing");
        var script = Path.Combine(_tmp, "test.ps1");
        File.WriteAllText(script, "param($src,$dst,$expected)\n$ErrorActionPreference='Stop'\n" +
            Updater.ReplaceFileScript + "\nReplace-Panel $src $dst $expected\n");
        var hash = Digest("original"u8.ToArray());
        var (code, output) = await Proc.RunAsync("powershell.exe",
            $"-NoProfile -NonInteractive -WindowStyle Hidden -File \"{script}\" \"{src}\" \"{dst}\" {hash}");
        Assert.True((code == 0) == valid, output);
        Assert.Equal(valid ? "original" : "existing", File.ReadAllText(dst));
        Assert.Empty(Directory.GetFiles(_tmp, "*.tmp"));
    }

    public void Dispose()
    {
        if (!Directory.Exists(_tmp)) return;
        foreach (var file in Directory.GetFiles(_tmp)) File.Delete(file);
        Directory.Delete(_tmp);
    }
}
