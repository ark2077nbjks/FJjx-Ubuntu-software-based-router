using System.Collections.ObjectModel;
using System.Globalization;
using System.IO;
using System.Text;
using System.Windows.Input;
using NetPanel.Services;

namespace NetPanel.ViewModels;

public sealed record SpeedHistoryRow(string Time, string Source, string Down, string Up);
public sealed record SpeedChartPoint(double Seconds, double Mbps);

public sealed class SpeedTestViewModel : ViewModelBase
{
    private readonly CancellationToken _lifetime;
    private readonly SynchronizationContext? _uiContext;
    private readonly bool _useSampleData;
    private CancellationTokenSource? _testCts;
    private bool _isRunning;
    private bool _hasError;
    private bool _hasResult;
    private SpeedSource? _selectedSource;
    private string _customUrl = "";
    private int _connections = 4;
    private int _durationSeconds = 20;
    private double _download;
    private double _upload;
    private double _gaugeMaximum = 200;
    private string _sourceText = "选择测速源";
    private string _phaseText = "待机";
    private string _elapsedText = "—";
    private string _downloadText = "—";
    private string _uploadText = "—";
    private string _latencyText = "—";
    private string _averageText = "点开始测速";
    private string _errorReason = "";
    private string _errorCause = "";
    private string _errorSolution = "";
    private SpeedResult? _lastResult;
    private double _lastUpload;
    private int _lastLatency = -1;
    private double _downloadDuration;

    #if DEBUG
    public SpeedTestViewModel() : this(default, true) { }
    public SpeedTestViewModel(bool useSampleData) : this(default, useSampleData) { }
    #endif

    public SpeedTestViewModel(CancellationToken lifetime = default) : this(lifetime, false) { }

#if DEBUG
    public SpeedTestViewModel(CancellationToken lifetime, bool useSampleData)
#else
    private SpeedTestViewModel(CancellationToken lifetime, bool useSampleData)
#endif
    {
        _lifetime = lifetime;
        _uiContext = SynchronizationContext.Current;
        _useSampleData = useSampleData;
        SelectedSource = SpeedTest.Sources.FirstOrDefault();
        StartCommand = new AsyncCommand(StartAsync, () => !IsRunning);
        StopCommand = new AsyncCommand(StopAsync, () => IsRunning);
        RefreshHistoryCommand = new AsyncCommand(RefreshHistoryAsync, () => !IsRunning);
        if (_useSampleData) LoadSampleData();
    }

    public IReadOnlyList<SpeedSource> Sources => SpeedTest.Sources;
    public IReadOnlyList<int> ConnectionOptions { get; } = new[] { 1, 4, 8 };
    public IReadOnlyList<int> DurationOptions { get; } = new[] { 10, 20, 30 };
    public ObservableCollection<SpeedHistoryRow> History { get; } = new();
    public ObservableCollection<SpeedChartPoint> DownloadPoints { get; } = new();
    public ObservableCollection<SpeedChartPoint> UploadPoints { get; } = new();
    public ICommand StartCommand { get; }
    public ICommand StopCommand { get; }
    public ICommand RefreshHistoryCommand { get; }
    public Action? OpenHistoryRequested { get; set; }
    public Func<string?>? SelectExportPathRequested { get; set; }

    public bool IsRunning
    {
        get => _isRunning;
        private set
        {
            if (SetProperty(ref _isRunning, value))
            {
                (StartCommand as AsyncCommand)?.RaiseCanExecuteChanged();
                (StopCommand as AsyncCommand)?.RaiseCanExecuteChanged();
                (RefreshHistoryCommand as AsyncCommand)?.RaiseCanExecuteChanged();
            }
        }
    }

    public bool HasError { get => _hasError; private set => SetProperty(ref _hasError, value); }
    public bool HasResult { get => _hasResult; private set => SetProperty(ref _hasResult, value); }
    public SpeedSource? SelectedSource { get => _selectedSource; set => SetProperty(ref _selectedSource, value); }
    public string CustomUrl { get => _customUrl; set => SetProperty(ref _customUrl, value); }
    public int Connections { get => _connections; set => SetProperty(ref _connections, value); }
    public int DurationSeconds { get => _durationSeconds; set => SetProperty(ref _durationSeconds, value); }
    public double DownloadMbps { get => _download; private set => SetProperty(ref _download, value); }
    public double UploadMbps { get => _upload; private set => SetProperty(ref _upload, value); }
    public double GaugeMaximum { get => _gaugeMaximum; private set => SetProperty(ref _gaugeMaximum, value); }
    public double GaugeProgress => Math.Clamp(DownloadMbps / GaugeMaximum * 100, 0, 100);
    public string SourceText { get => _sourceText; private set => SetProperty(ref _sourceText, value); }
    public string PhaseText { get => _phaseText; private set => SetProperty(ref _phaseText, value); }
    public string ElapsedText { get => _elapsedText; private set => SetProperty(ref _elapsedText, value); }
    public string DownloadText { get => _downloadText; private set => SetProperty(ref _downloadText, value); }
    public string UploadText { get => _uploadText; private set => SetProperty(ref _uploadText, value); }
    public string LatencyText { get => _latencyText; private set => SetProperty(ref _latencyText, value); }
    public string AverageText { get => _averageText; private set => SetProperty(ref _averageText, value); }
    public string ErrorReason { get => _errorReason; private set => SetProperty(ref _errorReason, value); }
    public string ErrorCause { get => _errorCause; private set => SetProperty(ref _errorCause, value); }
    public string ErrorSolution { get => _errorSolution; private set => SetProperty(ref _errorSolution, value); }
    public bool IsHistoryEmpty => History.Count == 0;
    public double ChartDuration => Math.Max(_downloadDuration + DurationSeconds / 2.0, 1);

    public void OpenHistory()
    {
        if (!_useSampleData) OpenHistoryRequested?.Invoke();
    }

    public async Task RefreshHistoryAsync()
    {
        History.Clear();
        if (_useSampleData)
        {
            History.Add(new SpeedHistoryRow("10:24", "清华 TUNA", "86.7 Mbps", "72.2 Mbps"));
            History.Add(new SpeedHistoryRow("09:58", "腾讯云", "64.3 Mbps", "51.8 Mbps"));
            History.Add(new SpeedHistoryRow("09:12", "华为云", "92.1 Mbps", "66.4 Mbps"));
            OnPropertyChanged(nameof(IsHistoryEmpty));
            return;
        }
        foreach (var entry in await Task.Run(() => SpeedHistory.ReadLast(3), _lifetime))
        {
            History.Add(new SpeedHistoryRow(
                entry.When.ToString("HH:mm"),
                entry.Source,
                entry.Down.ToString("F1", CultureInfo.InvariantCulture) + " Mbps",
                entry.Up.ToString("F1", CultureInfo.InvariantCulture) + " Mbps"));
        }
        OnPropertyChanged(nameof(IsHistoryEmpty));
    }

    public async Task StartAsync()
    {
        if (_useSampleData)
        {
            PhaseText = "Debug 示例数据仅用于界面预览";
            return;
        }
        if (IsRunning) return;
        var source = CreateSelectedSource();
        if (source is null)
        {
            ShowError("测速参数无效", "测速地址必须是有效的 HTTP 或 HTTPS 地址", "选择内置测速源或修改自定义地址后重试");
            return;
        }

        IsRunning = true;
        HasError = false;
        HasResult = false;
        _lastResult = null;
        _lastUpload = 0;
        _lastLatency = -1;
        DownloadPoints.Clear();
        UploadPoints.Clear();
        _downloadDuration = 0;
        OnPropertyChanged(nameof(ChartDuration));
        DownloadMbps = 0;
        UploadMbps = 0;
        GaugeMaximum = 200;
        LatencyText = "检测中";
        DownloadText = "—";
        UploadText = "—";
        PhaseText = "检测延迟";
        SourceText = source.Name;
        AverageText = "测速进行中";
        _testCts?.Dispose();
        _testCts = CancellationTokenSource.CreateLinkedTokenSource(_lifetime);
        var token = _testCts.Token;
        var elapsed = System.Diagnostics.Stopwatch.StartNew();
        AppPaths.Log($"[测速] 开始 {source.Name}，{Connections} 连接");

        try
        {
            var latency = await SpeedTest.MeasurePingAsync(source.Url, 5, token);
            token.ThrowIfCancellationRequested();
            _lastLatency = latency.Avg;
            LatencyText = latency.Avg < 0 ? "失败" : $"{latency.Avg} ms";
            var sourceIp = await SpeedTest.ResolveIpAsync(source.Url);
            SourceText = $"{source.Name} · {sourceIp}";

            SpeedResult? result = null;
            string? lastFailure = null;
            var candidates = new[] { source }.Concat(
                SpeedTest.Sources.Where(candidate => candidate.Name != source.Name)).Take(3);
            foreach (var candidate in candidates)
            {
                token.ThrowIfCancellationRequested();
                PhaseText = "下行测速";
                SourceText = candidate.Name;
                DownloadPoints.Clear();
                var progress = new Progress<SpeedSample>(sample =>
                {
                    if (sample.Mbps <= 0.01) return;
                    DownloadMbps = sample.Mbps;
                    DownloadText = sample.Mbps.ToString("F1", CultureInfo.InvariantCulture) + " Mbps";
                    ElapsedText = elapsed.Elapsed.ToString(@"mm\:ss");
                    DownloadPoints.Add(new SpeedChartPoint(sample.Seconds, sample.Mbps));
                    UpdateGauge();
                });
                try
                {
                    result = await SpeedTest.RunAsync(
                        candidate,
                        TimeSpan.FromSeconds(Math.Clamp(DurationSeconds, 10, 30)),
                        Math.Clamp(Connections, 1, 8),
                        progress,
                        token);
                    source = candidate;
                    break;
                }
                catch (OperationCanceledException) when (token.IsCancellationRequested)
                {
                    throw;
                }
                catch (Exception ex)
                {
                    lastFailure = ex.Message;
                    AppPaths.Log($"[测速] {candidate.Name} 失败，自动切换测速源");
                }
            }

            if (result is null)
            {
                ShowError("测速失败", "所选测速源和两个备用源都没有返回数据", string.IsNullOrWhiteSpace(lastFailure) ? "选择其他测速源后重试" : "更换网络或稍后重试");
                return;
            }

            DownloadMbps = result.AverageMbps;
            DownloadText = $"{result.AverageMbps:F1} Mbps";
            AverageText = $"峰值 {result.PeakMbps:F1} Mbps · {result.Bytes / 1048576.0:F1} MB";
            _lastResult = result;
            _downloadDuration = result.Seconds;
            OnPropertyChanged(nameof(ChartDuration));
            UpdateGauge();
            PhaseText = "上行测速";
            SourceText = source.Name;
            _upload = 0;
            var uploadDuration = TimeSpan.FromSeconds(Math.Max(6, DurationSeconds / 2.0));
            var uploadWatch = System.Diagnostics.Stopwatch.StartNew();
            var uploadTask = Task.Run(() => SpeedTest.UploadAsync(
                uploadDuration,
                Math.Clamp(Connections, 1, 4),
                value =>
                {
                    var elapsedSeconds = uploadWatch.Elapsed.TotalSeconds;
                    DispatchToUi(() =>
                    {
                        UploadMbps = value;
                        UploadText = value.ToString("F1", CultureInfo.InvariantCulture) + " Mbps";
                        ElapsedText = elapsed.Elapsed.ToString(@"mm\:ss");
                        UploadPoints.Add(new SpeedChartPoint(_downloadDuration + elapsedSeconds, value));
                    });
                },
                token), token);
            try
            {
                _lastUpload = await uploadTask;
                UploadMbps = _lastUpload;
                UploadText = $"{_lastUpload:F1} Mbps";
            }
            catch (OperationCanceledException) when (token.IsCancellationRequested)
            {
                PhaseText = "已停止";
            }

            PhaseText = token.IsCancellationRequested ? "已停止" : "完成";
            if (!token.IsCancellationRequested && !result.Cancelled && result.AverageMbps > 0)
            {
                SpeedHistory.Append(source.Name, result.AverageMbps, result.PeakMbps, _lastUpload);
                HasResult = true;
            }
            OnPropertyChanged(nameof(GaugeProgress));
            await RefreshHistoryAsync();
        }
        catch (OperationCanceledException)
        {
            PhaseText = "已停止";
            AverageText = "测速已停止";
        }
        catch (Exception ex)
        {
            AppPaths.Log("[测速] 异常：" + ex.GetType().Name);
            ShowError("测速异常", "测速过程没有完成", "更换测速源或稍后重试");
        }
        finally
        {
            IsRunning = false;
            _testCts?.Dispose();
            _testCts = null;
        }
    }

    public Task StopAsync()
    {
        if (_useSampleData) return Task.CompletedTask;
        _testCts?.Cancel();
        PhaseText = "正在停止";
        return Task.CompletedTask;
    }

    public async Task ExportAsync()
    {
        if (_useSampleData)
        {
            AverageText = "Debug 示例数据不会导出";
            return;
        }
        if (IsRunning || _lastResult is null || !HasResult)
        {
            ShowError("导出失败", "还没有可导出的测速结果", "完成一次测速后重试");
            return;
        }
        var path = SelectExportPathRequested?.Invoke();
        if (string.IsNullOrWhiteSpace(path)) return;

        try
        {
            var csv = new StringBuilder();
            csv.AppendLine("时间,测速源,连接数,下行 Mbps,峰值 Mbps,上行 Mbps,延迟 ms,状态");
            csv.AppendLine(string.Join(",",
                EscapeCsv(DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture)),
                EscapeCsv(_lastResult.Source),
                _lastResult.Connections.ToString(CultureInfo.InvariantCulture),
                _lastResult.AverageMbps.ToString("F1", CultureInfo.InvariantCulture),
                _lastResult.PeakMbps.ToString("F1", CultureInfo.InvariantCulture),
                _lastUpload.ToString("F1", CultureInfo.InvariantCulture),
                EscapeCsv(_lastLatency < 0 ? "失败" : _lastLatency.ToString(CultureInfo.InvariantCulture)),
                EscapeCsv(_lastResult.Cancelled ? "已停止" : "完成")));
            await File.WriteAllTextAsync(path, csv.ToString(), new UTF8Encoding(false), _lifetime);
            HasError = false;
            AverageText = "结果已导出";
            var exportDirectory = Path.GetDirectoryName(path);
            if (!string.IsNullOrWhiteSpace(exportDirectory))
            {
                var settings = AppSettings.Load();
                settings.LastExportDir = exportDirectory;
                await Task.Run(settings.Save, _lifetime);
            }
            AppPaths.Log("[测速] 已导出本次结果");
        }
        catch (OperationCanceledException)
        {
            AverageText = "导出已取消";
        }
        catch (Exception ex)
        {
            AppPaths.Log("[测速] 导出异常：" + ex.GetType().Name);
            ShowError("导出失败", "无法写入所选文件", "选择有写入权限的目录后重试");
        }
    }

    public void Cancel() => _testCts?.Cancel();

    private void DispatchToUi(Action action)
    {
        if (_uiContext is null)
        {
            action();
            return;
        }

        _uiContext.Post(_ => action(), null);
    }

    private SpeedSource? CreateSelectedSource()
    {
        var custom = CustomUrl.Trim();
        if (custom.Length == 0) return SelectedSource;
        if (!Uri.TryCreate(custom, UriKind.Absolute, out var uri)
            || uri.Scheme is not ("http" or "https"))
            return null;
        return new SpeedSource { Name = "自定义", Url = custom };
    }

    private void UpdateGauge()
    {
        if (DownloadMbps > GaugeMaximum)
            GaugeMaximum = DownloadMbps <= 500 ? 500 : DownloadMbps <= 1000 ? 1000 : 2000;
        OnPropertyChanged(nameof(GaugeProgress));
    }

    private static string EscapeCsv(string text)
        => "\"" + text.Replace("\"", "\"\"", StringComparison.Ordinal) + "\"";

    private void LoadSampleData()
    {
        HasError = false;
        HasResult = false;
        SourceText = "清华 TUNA · 示例";
        PhaseText = "Debug 示例数据";
        ElapsedText = "00:20";
        DownloadMbps = 86.7;
        UploadMbps = 72.2;
        DownloadText = "86.7 Mbps";
        UploadText = "72.2 Mbps";
        LatencyText = "8 ms";
        AverageText = "示例结果 · 仅供界面预览";
        GaugeMaximum = 200;
        DownloadPoints.Clear();
        UploadPoints.Clear();
        DownloadPoints.Add(new SpeedChartPoint(0, 12));
        DownloadPoints.Add(new SpeedChartPoint(4, 46));
        DownloadPoints.Add(new SpeedChartPoint(8, 58));
        DownloadPoints.Add(new SpeedChartPoint(12, 82));
        DownloadPoints.Add(new SpeedChartPoint(16, 76));
        DownloadPoints.Add(new SpeedChartPoint(20, 86.7));
        UploadPoints.Add(new SpeedChartPoint(22, 14));
        UploadPoints.Add(new SpeedChartPoint(25, 42));
        UploadPoints.Add(new SpeedChartPoint(28, 64));
        UploadPoints.Add(new SpeedChartPoint(32, 58));
        UploadPoints.Add(new SpeedChartPoint(36, 72.2));
        _downloadDuration = 20;
        OnPropertyChanged(nameof(GaugeProgress));
        OnPropertyChanged(nameof(ChartDuration));
        _ = RefreshHistoryAsync();
    }

    private void ShowError(string reason, string cause, string solution)
    {
        HasError = true;
        ErrorReason = string.IsNullOrWhiteSpace(reason) ? "测速失败" : reason;
        ErrorCause = string.IsNullOrWhiteSpace(cause) ? "未知原因" : cause;
        ErrorSolution = string.IsNullOrWhiteSpace(solution) ? "请重试" : solution;
        PhaseText = "失败";
    }
}
