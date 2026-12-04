using System.Collections.ObjectModel;
using System.IO;
using System.Globalization;
using System.Text;
using System.Windows.Input;
using NetPanel.Services;

namespace NetPanel.ViewModels;

public sealed class DiagnoseStep
{
    public DiagnoseStep(int index, DiagItem item)
    {
        Index = index;
        Item = item;
    }

    public int Index { get; }
    public DiagItem Item { get; }
    public string State => Item.State;
    public string StateLabel => State switch
    {
        "ok" => "已通过",
        "warn" => "警告",
        "fail" => "失败",
        "skip" => "未执行",
        _ => "检查中",
    };
    public string Name => Item.Name;
    public string Detail => Item.Detail;
    public string Elapsed => Item.Ms > 0 ? $"{Item.Ms} ms" : "—";
}

public sealed record SitePresetGroup(string Name, IReadOnlyList<string> Sites);

public sealed class DiagnoseSiteRow
{
    public DiagnoseSiteRow(SiteResult result)
    {
        Result = result;
        Host = string.IsNullOrWhiteSpace(result.Host) ? result.Input : result.Host;
        Status = result.Ok ? result.Status.ToString(CultureInfo.InvariantCulture) : result.Error;
        Timing = result.StageDetail();
        FirstByte = result.TtfbMs < 0 ? "—" : $"{result.TtfbMs:F0} ms";
        Total = $"{result.TotalMs:F0} ms";
    }

    public SiteResult Result { get; }
    public string Host { get; }
    public string Status { get; }
    public string Timing { get; }
    public string FirstByte { get; }
    public string Total { get; }
}

public sealed class DiagnoseViewModel : ViewModelBase
{
    // Site lists and game-ping choices carry over from the previous diagnostics page.
    private static readonly string[] SitesDomestic =
    {
        "baidu.com", "bilibili.com", "zhihu.com", "taobao.com", "qq.com", "weibo.com",
        "163.com", "jd.com", "aliyun.com", "cnki.net"
    };

    private static readonly string[] SitesInternational =
    {
        "youtube.com", "google.com", "x.com", "facebook.com", "instagram.com", "wikipedia.org",
        "reddit.com", "discord.com", "twitch.tv", "netflix.com", "chatgpt.com", "steamcommunity.com"
    };

    private static readonly string[] SitesGitHub =
    {
        "github.com", "api.github.com", "raw.githubusercontent.com", "gist.github.com",
        "codeload.github.com", "github.io", "objects.githubusercontent.com"
    };

    private readonly RemoteConfig? _remoteConfig;
    private readonly AppSettings _settings;
    private readonly CancellationToken _lifetime;
    private CancellationTokenSource? _operationCts;
    private bool _diagnoseRefreshStarted;
    private int _operationTabIndex;
    private bool _hasDiagnoseResult;
    private bool _hasSiteResult;
    private bool _hasProxyResult;
    private bool _hasGameResult;
    private bool _isLoading;
    private bool _isStale;
    private bool _onlyFailed;
    private int _selectedTabIndex;
    private int _selectedGamePacketCount = 20;
    private int _selectedGameRoundCount = 3;
    private PingTarget? _selectedGameTarget;
    private string _siteInput;
    private string _statusText = "点“重新诊断”开始检查。";
    private string _errorReason = "";
    private string _errorCause = "";
    private string _errorSolution = "";
    private bool _hasError;
    private string _conclusion = "尚未运行诊断。";
    private string _conclusionState = "idle";
    private string _observation = "";
    private string _possibleCause = "";
    private string _suggestedAction = "";
    private string _diagnoseDuration = "";
    private string _proxySummary = "尚未检查代理与出口。";
    private string _proxyLocalText = "尚未检查。";
    private string _proxyRemoteText = "尚未检查。";
    private string _proxyLatencyText = "尚未检查。";
    private string _gameHost = "";
    private string _gameStatus = "选好目标后开始检测。";
    private string _gameProgress = "";
    private string _gameGrade = "—";
    private string _gameVerdict = "";
    private string _gameAverage = "—";
    private string _gameJitter = "—";
    private string _gameLoss = "—";
    private string _siteSummary = "尚未检测站点。";

    public DiagnoseViewModel(RemoteConfig? remoteConfig = null, CancellationToken lifetime = default)
    {
#if DEBUG
        _remoteConfig = remoteConfig ?? new RemoteConfig();
        _settings = new AppSettings();
#else
        _remoteConfig = remoteConfig ?? RemoteConfig.Load();
        _settings = AppSettings.Load();
#endif
        _lifetime = lifetime;
        _siteInput = string.IsNullOrWhiteSpace(_settings.Sites) ? "baidu.com" : _settings.Sites;
        SelectedGameTarget = GamePing.Targets.FirstOrDefault();
        GameTargets = new ObservableCollection<PingTarget>(GamePing.Targets);
        SiteGroups = new ObservableCollection<SitePresetGroup>
        {
            new("国内常用", SitesDomestic),
            new("境外常用", SitesInternational),
            new("GitHub", SitesGitHub),
        };

        RefreshCommand = new AsyncCommand(RefreshSelectedAsync, () => !IsLoading, label: "刷新诊断");
        CancelCommand = new AsyncCommand(CancelAsync, () => IsLoading);
        StartGameCommand = new AsyncCommand(StartGamePingAsync, () => !IsLoading, label: "游戏延迟检测");
        SiteCheckCommand = new AsyncCommand(() => RunSiteChecksAsync(SiteInput), () => !IsLoading, label: "站点连通检测");
#if DEBUG
        if (UseSampleData) LoadSampleData();
#endif
    }

    public ObservableCollection<DiagnoseStep> DiagnoseItems { get; } = new();
    public ObservableCollection<DiagnoseSiteRow> SiteResults { get; } = new();
    public ObservableCollection<DiagnoseSiteRow> VisibleSiteResults { get; } = new();
    public ObservableCollection<PingTarget> GameTargets { get; }
    public ObservableCollection<SitePresetGroup> SiteGroups { get; }
    // Values match the previous diagnostics page.
    public IReadOnlyList<int> GamePacketCounts { get; } = new[] { 20, 50, 100 };
    public IReadOnlyList<int> GameRoundCounts { get; } = new[] { 1, 3, 5 };
    public ICommand RefreshCommand { get; }
    public ICommand CancelCommand { get; }
    public ICommand StartGameCommand { get; }
    public ICommand SiteCheckCommand { get; }
#if DEBUG
    // Design and debug preview entry. Set false in the debugger to call the real services.
    public bool UseSampleData { get; set; } = true;
#endif

    public bool IsLoading
    {
        get => _isLoading;
        private set
        {
            if (!SetProperty(ref _isLoading, value)) return;
            RaiseCommands();
        }
    }

    public bool IsStale { get => _isStale; private set => SetProperty(ref _isStale, value); }
    public bool HasError { get => _hasError; private set => SetProperty(ref _hasError, value); }
    public string ErrorReason { get => _errorReason; private set => SetProperty(ref _errorReason, value); }
    public string ErrorCause { get => _errorCause; private set => SetProperty(ref _errorCause, value); }
    public string ErrorSolution { get => _errorSolution; private set => SetProperty(ref _errorSolution, value); }
    public string StatusText { get => _statusText; private set => SetProperty(ref _statusText, value); }
    public string Conclusion { get => _conclusion; private set => SetProperty(ref _conclusion, value); }
    public string ConclusionState
    {
        get => _conclusionState;
        private set
        {
            if (!SetProperty(ref _conclusionState, value)) return;
            OnPropertyChanged(nameof(ConclusionLabel));
        }
    }
    public string ConclusionLabel => ConclusionState switch { "ok" => "正常", "warn" => "警告", "fail" => "中断", _ => "待诊断" };
    public string Observation { get => _observation; private set => SetProperty(ref _observation, value); }
    public string PossibleCause { get => _possibleCause; private set => SetProperty(ref _possibleCause, value); }
    public string SuggestedAction { get => _suggestedAction; private set => SetProperty(ref _suggestedAction, value); }
    public string DiagnoseDuration { get => _diagnoseDuration; private set => SetProperty(ref _diagnoseDuration, value); }
    public string ProxySummary { get => _proxySummary; private set => SetProperty(ref _proxySummary, value); }
    public string ProxyLocalText { get => _proxyLocalText; private set => SetProperty(ref _proxyLocalText, value); }
    public string ProxyRemoteText { get => _proxyRemoteText; private set => SetProperty(ref _proxyRemoteText, value); }
    public string ProxyLatencyText { get => _proxyLatencyText; private set => SetProperty(ref _proxyLatencyText, value); }
    public string GameStatus { get => _gameStatus; private set => SetProperty(ref _gameStatus, value); }
    public string GameProgress { get => _gameProgress; private set => SetProperty(ref _gameProgress, value); }
    public string GameGrade { get => _gameGrade; private set => SetProperty(ref _gameGrade, value); }
    public string GameVerdict { get => _gameVerdict; private set => SetProperty(ref _gameVerdict, value); }
    public string GameAverage { get => _gameAverage; private set => SetProperty(ref _gameAverage, value); }
    public string GameJitter { get => _gameJitter; private set => SetProperty(ref _gameJitter, value); }
    public string GameLoss { get => _gameLoss; private set => SetProperty(ref _gameLoss, value); }
    public string SiteSummary { get => _siteSummary; private set => SetProperty(ref _siteSummary, value); }

    public int SelectedTabIndex
    {
        get => _selectedTabIndex;
        set
        {
            if (!SetProperty(ref _selectedTabIndex, value)) return;
            IsStale = IsLoading && SelectedTabIndex == _operationTabIndex && HasSelectedTabData();
        }
    }

    public bool OnlyFailed
    {
        get => _onlyFailed;
        set
        {
            if (!SetProperty(ref _onlyFailed, value)) return;
            RefreshVisibleSites();
        }
    }

    public string SiteInput { get => _siteInput; set => SetProperty(ref _siteInput, value); }

    public PingTarget? SelectedGameTarget
    {
        get => _selectedGameTarget;
        set
        {
            if (!SetProperty(ref _selectedGameTarget, value) || value is null) return;
            GameHost = value.Host;
        }
    }

    public int SelectedGamePacketCount { get => _selectedGamePacketCount; set => SetProperty(ref _selectedGamePacketCount, value); }
    public int SelectedGameRoundCount { get => _selectedGameRoundCount; set => SetProperty(ref _selectedGameRoundCount, value); }
    public string GameHost { get => _gameHost; set => SetProperty(ref _gameHost, value); }

    public async Task LoadAsync()
    {
        if (_hasDiagnoseResult || IsLoading) return;
        await RunDiagnoseAsync();
    }

    public async Task RefreshSelectedAsync()
    {
        switch (SelectedTabIndex)
        {
            case 0:
                await RunDiagnoseAsync();
                break;
            case 1:
                await RunSiteChecksAsync(SiteInput);
                break;
            case 2:
                await RunProxyCheckAsync();
                break;
            case 3:
                await StartGamePingAsync();
                break;
        }
    }

    public void SelectSiteGroup(SitePresetGroup group)
    {
        SiteInput = string.Join(Environment.NewLine, group.Sites);
    }

    public async Task RunSiteChecksAsync(string input)
    {
        var sites = ParseSites(input);
        if (IsLoading) return;
        if (sites.Count == 0)
        {
            ShowError("站点检测没有开始", "没有可检测的域名或网址。", "填写一个域名，或选择常用站点后重试。");
            return;
        }

#if DEBUG
        if (UseSampleData)
        {
            await RunOperationAsync("正在载入站点示例结果", _ =>
            {
                LoadSampleSites(sites);
                return Task.CompletedTask;
            }, () => StatusText = $"已载入 {SiteResults.Count} 条站点示例结果。");
            return;
        }
#endif

#if !DEBUG
        _settings.Sites = input;
        _settings.Save();
#endif
        var previousSummary = SiteSummary;
        await RunOperationAsync("正在检测站点", async ct =>
        {
            var results = new DiagnoseSiteRow[sites.Count];
            SiteSummary = $"正在检测 {sites.Count} 个站点…";
            using var gate = new SemaphoreSlim(6); // Existing site checker limit.
            try
            {
                var tasks = sites.Select(async (site, index) =>
                {
                    await gate.WaitAsync(ct);
                    try
                    {
                        var result = await Task.Run(() => SiteCheck.CheckAsync(site, ct: ct), ct);
                        ct.ThrowIfCancellationRequested();
                        results[index] = new DiagnoseSiteRow(result);
                    }
                    finally
                    {
                        gate.Release();
                    }
                });

                await Task.WhenAll(tasks);
                ct.ThrowIfCancellationRequested();
                SiteResults.Clear();
                foreach (var row in results.OrderBy(row => row.Result.TtfbMs < 0 ? double.MaxValue : row.Result.TtfbMs))
                    SiteResults.Add(row);
                RefreshVisibleSites();
                _hasSiteResult = true;
                UpdateSiteSummary();
            }
            catch (OperationCanceledException)
            {
                SiteSummary = previousSummary;
                throw;
            }
        }, () => StatusText = $"站点检测完成，共 {SiteResults.Count} 项。");
    }

    public async Task RunProxyCheckAsync()
    {
        if (IsLoading) return;
#if DEBUG
        if (UseSampleData)
        {
            await RunOperationAsync("正在载入代理示例结果", _ =>
            {
                LoadSampleProxy();
                return Task.CompletedTask;
            }, () => StatusText = "已载入代理与出口示例结果。");
            return;
        }
#endif
        await RunOperationAsync("正在检查代理与出口", async ct =>
        {
            var report = await Task.Run(() => ProxyCheck.RunAsync(ct: ct), ct);
            ct.ThrowIfCancellationRequested();
            ProxySummary = report.Verdict;
            ProxyLocalText = report.LocalText;
            ProxyRemoteText = report.RemoteText;
            ProxyLatencyText = report.LatencyText;
            _hasProxyResult = true;
        }, () => StatusText = "代理与出口检查完成。");
    }

    public async Task ExportSitesAsync(string path)
    {
        if (IsLoading) return;
        if (SiteResults.Count == 0)
        {
            ShowError("导出没有开始", "当前没有站点检测结果。", "先运行站点检测，再导出结果。");
            return;
        }

        var csv = BuildSiteCsv();
        await RunOperationAsync("正在导出站点结果", ct => File.WriteAllTextAsync(path, csv, new UTF8Encoding(true), ct),
            () => StatusText = $"已导出 {SiteResults.Count} 条站点结果。");
    }

    public async Task StartGamePingAsync()
    {
        if (IsLoading) return;
        var host = GameHost.Trim();
        if (host.Length == 0)
        {
            ShowError("游戏延迟检测没有开始", "没有填写目标域名或地址。", "选择一个预设目标，或填写可访问的游戏服务器域名。");
            return;
        }

#if DEBUG
        if (UseSampleData)
        {
            await RunOperationAsync("正在载入游戏延迟示例结果", _ =>
            {
                LoadSampleGame(host);
                return Task.CompletedTask;
            }, () => StatusText = "已载入游戏延迟示例结果。");
            return;
        }
#endif

        await RunOperationAsync("正在检测游戏延迟", async ct =>
        {
            var packetCount = SelectedGamePacketCount;
            var rounds = SelectedGameRoundCount;
            var averages = new List<double>();
            var jitters = new List<double>();
            var losses = new List<double>();
            PingStats? last = null;

            for (var round = 1; round <= rounds; round++)
            {
                GameProgress = $"第 {round}/{rounds} 轮 · 准备检测";
                var progress = new Progress<(int Done, int Rtt, int Total)>(value =>
                {
                    GameProgress = $"第 {round}/{rounds} 轮 · {value.Done}/{value.Total} 包";
                });
                var result = await Task.Run(() => GamePing.RunAsync(host, packetCount, 100, progress, ct), ct);
                ct.ThrowIfCancellationRequested();
                last = result;
                if (result.Avg >= 0) averages.Add(result.Avg);
                if (result.Jitter >= 0) jitters.Add(result.Jitter);
                losses.Add(result.LossPct);
            }

            var completed = last!;
            var average = averages.Count > 0 ? averages.Average() : -1;
            var jitter = jitters.Count > 0 ? jitters.Average() : -1;
            var loss = losses.Count > 0 ? losses.Average() : 100;
            var grade = GamePing.Judge(average, jitter, loss);
            GameGrade = average < 0 ? completed.Grade : grade.Grade;
            GameVerdict = rounds > 1 ? $"{grade.Verdict}（{rounds} 轮平均）" : completed.Verdict;
            GameAverage = average < 0 ? "—" : $"{average:F0} ms";
            GameJitter = jitter < 0 ? "—" : $"{jitter:F1} ms";
            GameLoss = $"{loss:F0}%";
            GameProgress = "";
            GameStatus = $"{host} · {packetCount} 包 · {rounds} 轮";
            _hasGameResult = true;
        }, () => StatusText = "游戏延迟检测完成。");
    }

    public Task CancelAsync()
    {
        _operationCts?.Cancel();
        return Task.CompletedTask;
    }

    public void NotifyCopied() => StatusText = "已复制到剪贴板。";

    public void ReportCopyFailure(Exception exception)
    {
        ShowError("复制诊断结果失败", $"{exception.GetType().Name}: {exception.Message}", "检查剪贴板是否被其他程序占用，然后重试。");
    }

    public string BuildCopyText()
    {
        return SelectedTabIndex switch
        {
            1 => BuildSiteReport(),
            2 => string.Join(Environment.NewLine + Environment.NewLine,
                ProxySummary, ProxyLocalText, ProxyRemoteText, ProxyLatencyText),
            3 => $"游戏延迟 {DateTime.Now:yyyy-MM-dd HH:mm:ss}{Environment.NewLine}{GameStatus}{Environment.NewLine}" +
                 $"延迟 {GameAverage} · 抖动 {GameJitter} · 丢包 {GameLoss}{Environment.NewLine}{GameGrade} · {GameVerdict}",
            _ => BuildDiagnoseReport(),
        };
    }

    public string BuildProxySectionCopy(int section) => section switch
    {
        0 => ProxyLocalText,
        1 => ProxyRemoteText,
        _ => ProxyLatencyText,
    };

    private async Task RunDiagnoseAsync()
    {
        if (IsLoading) return;
#if DEBUG
        if (UseSampleData)
        {
            await RunOperationAsync("正在载入网络诊断示例结果", _ =>
            {
                LoadSampleDiagnosis();
                return Task.CompletedTask;
            }, () => StatusText = "已载入网络诊断示例结果。");
            return;
        }
#endif
        _diagnoseRefreshStarted = false;
        var startedAt = DateTime.UtcNow;
        await RunOperationAsync("正在逐项诊断网络", async ct =>
        {
            var progressIndex = 0;
            IProgress<DiagItem> progress = new Progress<DiagItem>(item => AppendDiagnoseItem(++progressIndex, item));
            var result = await Task.Run(() => Diagnose.RunAsync(_remoteConfig, item => progress.Report(item), ct), ct);
            ct.ThrowIfCancellationRequested();

            for (var i = 0; i < result.Items.Count; i++)
            {
                var step = new DiagnoseStep(i + 1, result.Items[i]);
                if (i < DiagnoseItems.Count) DiagnoseItems[i] = step;
                else DiagnoseItems.Add(step);
            }
            while (DiagnoseItems.Count > result.Items.Count) DiagnoseItems.RemoveAt(DiagnoseItems.Count - 1);
            _diagnoseRefreshStarted = true;

            Conclusion = result.Verdict;
            var firstIssue = result.Items.FirstOrDefault(item => item.State is "fail" or "warn");
            Observation = firstIssue is null ? result.Verdict : $"{firstIssue.Name}：{firstIssue.Detail}";
            ConclusionState = result.Items.Any(item => item.State == "fail") ? "fail"
                : result.Items.Any(item => item.State == "warn") ? "warn" : "ok";
            ParseAdvice(result.Advice);
            DiagnoseDuration = $"{(DateTime.UtcNow - startedAt).TotalSeconds:F1} 秒 · {result.Items.Count} 项";
            _hasDiagnoseResult = true;
        }, () => StatusText = "网络诊断完成。");
    }

#if DEBUG
    private void LoadSampleData()
    {
        SiteInput = string.Join(Environment.NewLine, new[]
        {
            "baidu.com", "example.com", "example.org", "example.net", "github.com"
        });
        LoadSampleDiagnosis();
        LoadSampleSites(ParseSites(SiteInput));
        LoadSampleProxy();
        LoadSampleGame(GameHost);
        StatusText = "Debug 示例数据 · 不会执行网络探测。";
    }

    private void LoadSampleDiagnosis()
    {
        DiagnoseItems.Clear();
        var examples = new[]
        {
            new DiagItem { Layer = "本机", Name = "网卡与地址", State = "ok", Detail = "已获取 IPv4 地址与默认网关", Ms = 4 },
            new DiagItem { Layer = "本机", Name = "网关连通", State = "ok", Detail = "默认网关可达，平均 2 ms", Ms = 12 },
            new DiagItem { Layer = "解析", Name = "DNS 解析", State = "ok", Detail = "www.baidu.com 已解析", Ms = 18 },
            new DiagItem { Layer = "出口", Name = "HTTP 204 探测", State = "ok", Detail = "探测点返回 204", Ms = 62 },
            new DiagItem { Layer = "出口", Name = "公网出口 IP", State = "ok", Detail = "已获取出口地址", Ms = 74 },
            new DiagItem { Layer = "出口", Name = "强制门户 / 认证", State = "warn", Detail = "检测到登录页特征", Ms = 91 },
            new DiagItem { Layer = "远端", Name = "软路由可达", State = "skip", Detail = "示例中未执行远端检查" },
            new DiagItem { Layer = "远端", Name = "远端出口", State = "skip", Detail = "示例中未执行远端检查" },
            new DiagItem { Layer = "延迟", Name = "延迟基准", State = "skip", Detail = "示例中未执行延迟探测" },
        };
        for (var i = 0; i < examples.Length; i++) DiagnoseItems.Add(new DiagnoseStep(i + 1, examples[i]));

        Conclusion = "能打开网页，但可能需要完成校园网认证。";
        ConclusionState = "warn";
        Observation = "HTTP 204 探测返回正常，检测到登录页特征。";
        PossibleCause = "认证会话可能已到期，或当前网络要求网页认证。";
        SuggestedAction = "打开浏览器访问常用网站并完成认证，然后重新诊断。";
        DiagnoseDuration = "2.4 秒 · 9 项";
        _hasDiagnoseResult = true;
    }

    private void LoadSampleSites(IReadOnlyList<string> sites)
    {
        SiteResults.Clear();
        for (var i = 0; i < sites.Count; i++)
        {
            var site = sites[i];
            var unavailable = i == 1;
            var dnsMs = 8 + i * 3;
            var tcpMs = 18 + i * 5;
            var totalMs = dnsMs + tcpMs + 24;
            SiteResults.Add(new DiagnoseSiteRow(new SiteResult
            {
                Input = site,
                Host = site,
                Ok = !unavailable,
                Status = unavailable ? 0 : 200,
                Error = unavailable ? "连接超时（示例）" : "",
                DnsMs = dnsMs,
                TcpMs = unavailable ? -1 : tcpMs,
                TlsMs = unavailable ? -1 : 16,
                TtfbMs = unavailable ? -1 : 24 + i * 5,
                TotalMs = totalMs,
            }));
        }
        var orderedResults = SiteResults
            .OrderBy(row => row.Result.TtfbMs < 0 ? double.MaxValue : row.Result.TtfbMs)
            .ToArray();
        SiteResults.Clear();
        foreach (var row in orderedResults) SiteResults.Add(row);
        RefreshVisibleSites();
        UpdateSiteSummary();
        _hasSiteResult = true;
    }

    private void LoadSampleProxy()
    {
        ProxySummary = "Debug 示例 · 检测到本机代理配置";
        ProxyLocalText = "系统代理未开启\n未发现虚拟网卡或代理进程";
        ProxyRemoteText = "出口身份：示例数据\n运营商：示例网络";
        ProxyLatencyText = "国内基准 32 ms\n境外基准 85 ms";
        _hasProxyResult = true;
    }

    private void LoadSampleGame(string host)
    {
        GameGrade = "良好";
        GameVerdict = "线路适合正常游戏，结果仅用于界面预览。";
        GameAverage = "38 ms";
        GameJitter = "4.2 ms";
        GameLoss = "0%";
        GameProgress = "";
        GameStatus = $"{host} · {SelectedGamePacketCount} 包 · {SelectedGameRoundCount} 轮 · 示例数据";
        _hasGameResult = true;
    }
#endif

    private void AppendDiagnoseItem(int index, DiagItem item)
    {
        if (!_diagnoseRefreshStarted)
        {
            DiagnoseItems.Clear();
            Conclusion = "正在检查网络连接…";
            Observation = "逐项探测中。";
            _hasDiagnoseResult = true;
            _diagnoseRefreshStarted = true;
            IsStale = false;
        }
        var step = new DiagnoseStep(index, item);
        if (index <= DiagnoseItems.Count) DiagnoseItems[index - 1] = step;
        else DiagnoseItems.Add(step);
    }

    private async Task RunOperationAsync(string message, Func<CancellationToken, Task> operation, Action onSuccess)
    {
        if (IsLoading) return;

        using var cts = CancellationTokenSource.CreateLinkedTokenSource(_lifetime);
        _operationCts = cts;
        _operationTabIndex = SelectedTabIndex;
        IsLoading = true;
        IsStale = HasSelectedTabData();
        HasError = false;
        StatusText = message;

        try
        {
            await operation(cts.Token);
            cts.Token.ThrowIfCancellationRequested();
            IsStale = false;
            onSuccess();
        }
        catch (OperationCanceledException) when (cts.IsCancellationRequested)
        {
            IsStale = SelectedTabIndex == _operationTabIndex && HasSelectedTabData();
            StatusText = "检查已取消。";
        }
        catch (Exception exception)
        {
            IsStale = SelectedTabIndex == _operationTabIndex && HasSelectedTabData();
            ShowError($"{message.TrimEnd('…')}失败", $"{exception.GetType().Name}: {exception.Message}", "保留结果仍可查看。检查网络状态后重试，或取消后稍候再试。");
        }
        finally
        {
            _operationCts = null;
            IsLoading = false;
        }
    }

    private void ParseAdvice(string advice)
    {
        const string causeHeader = "可能原因：";
        const string actionHeader = "怎么解决：";
        var causeStart = advice.IndexOf(causeHeader, StringComparison.Ordinal);
        var actionStart = advice.IndexOf(actionHeader, StringComparison.Ordinal);
        PossibleCause = causeStart >= 0
            ? advice[(causeStart + causeHeader.Length)..(actionStart > causeStart ? actionStart : advice.Length)].Trim()
            : "未发现明确原因。";
        SuggestedAction = actionStart >= 0
            ? advice[(actionStart + actionHeader.Length)..].Trim()
            : advice.Trim();
    }

    private void ShowError(string reason, string cause, string solution)
    {
        HasError = true;
        ErrorReason = reason;
        ErrorCause = cause;
        ErrorSolution = solution;
        StatusText = "检查未完成。";
    }

    private bool HasSelectedTabData() => SelectedTabIndex switch
    {
        1 => _hasSiteResult,
        2 => _hasProxyResult,
        3 => _hasGameResult,
        _ => _hasDiagnoseResult,
    };

    private static List<string> ParseSites(string input) => input
        .Replace('，', ',')
        .Split(new[] { '\n', '\r', ',', ' ', ';', '；' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
        .Distinct(StringComparer.OrdinalIgnoreCase)
        .ToList();

    private void RefreshVisibleSites()
    {
        VisibleSiteResults.Clear();
        foreach (var row in SiteResults)
            if (!OnlyFailed || !row.Result.Ok) VisibleSiteResults.Add(row);
    }

    private void UpdateSiteSummary()
    {
        var passed = SiteResults.Count(row => row.Result.Ok);
        SiteSummary = SiteResults.Count == 0 ? "尚未检测站点。" : $"{passed}/{SiteResults.Count} 个站点可连接。";
    }

    private string BuildDiagnoseReport()
    {
        var text = new StringBuilder();
        text.AppendLine($"网络诊断  {DateTime.Now:yyyy-MM-dd HH:mm:ss}");
        text.AppendLine(Conclusion);
        foreach (var step in DiagnoseItems)
            text.AppendLine($"[{step.Item.Layer}] {step.Name}  {step.Detail}  ({step.Elapsed})");
        if (!string.IsNullOrWhiteSpace(PossibleCause)) text.AppendLine($"可能原因：{PossibleCause}");
        if (!string.IsNullOrWhiteSpace(SuggestedAction)) text.AppendLine($"怎么解决：{SuggestedAction}");
        return text.ToString().TrimEnd();
    }

    private string BuildSiteReport()
    {
        var text = new StringBuilder();
        text.AppendLine($"站点连通  {DateTime.Now:yyyy-MM-dd HH:mm:ss}");
        text.AppendLine(SiteSummary);
        foreach (var row in SiteResults)
            text.AppendLine($"{row.Host}  {row.Status}  {row.Timing}");
        return text.ToString().TrimEnd();
    }

    private string BuildSiteCsv()
    {
        var text = new StringBuilder();
        text.AppendLine("站点,结果,状态码,IP,DNS毫秒,连接毫秒,TLS毫秒,首字节毫秒,总计毫秒,说明");
        foreach (var row in SiteResults)
        {
            var result = row.Result;
            text.AppendLine(string.Join(",", new[]
            {
                Csv(result.Host.Length > 0 ? result.Host : result.Input),
                Csv(result.Ok ? (result.Status is >= 200 and < 400 ? "能连" : "能连但返回异常") : "不通"),
                result.Status.ToString(CultureInfo.InvariantCulture),
                Csv(result.Ip),
                result.DnsMs.ToString("F0", CultureInfo.InvariantCulture),
                result.TcpMs.ToString("F0", CultureInfo.InvariantCulture),
                result.TlsMs.ToString("F0", CultureInfo.InvariantCulture),
                result.TtfbMs.ToString("F0", CultureInfo.InvariantCulture),
                result.TotalMs.ToString("F0", CultureInfo.InvariantCulture),
                Csv(result.Error),
            }));
        }
        return text.ToString();
    }

    private static string Csv(string value) => value.Contains(',') || value.Contains('"') || value.Contains('\n')
        ? $"\"{value.Replace("\"", "\"\"")}\""
        : value;

    private void RaiseCommands()
    {
        (RefreshCommand as AsyncCommand)?.RaiseCanExecuteChanged();
        (CancelCommand as AsyncCommand)?.RaiseCanExecuteChanged();
        (StartGameCommand as AsyncCommand)?.RaiseCanExecuteChanged();
        (SiteCheckCommand as AsyncCommand)?.RaiseCanExecuteChanged();
    }
}
