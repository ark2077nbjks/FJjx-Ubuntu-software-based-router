using System.Collections.ObjectModel;
using System.IO;
using System.Globalization;
using System.Text;
using System.Windows.Input;
using NetPanel.Services;

namespace NetPanel.ViewModels;

public sealed class TrafficViewModel : ViewModelBase
{
#if DEBUG
    private readonly bool _useDesignTimeData;
#endif
    private readonly CancellationToken _lifetimeToken;
    private readonly ITrafficHourService _trafficHourService;
    private IReadOnlyList<HourlyTrafficPoint> _todayHourlyPoints = Array.Empty<HourlyTrafficPoint>();
    private Func<Task<string?>>? _chooseExportPath;
    private AsyncCommand? _refreshCommand;
    private AsyncCommand? _exportCommand;
    private bool _isLoading;
    private bool _hasData;
    private bool _hasError;
    private bool _isStale;
    private bool _isExporting;
    private string _statusText = "尚未读取";
    private string _lastUpdatedText = "";
    private string _todayDownText = "—";
    private string _todayUpText = "—";
    private string _weekDownText = "—";
    private string _weekUpText = "—";
    private string _errorReason = "";
    private string _errorCause = "";
    private string _errorSolution = "";
    private TrafficPeriod _selectedPeriod;
    private DateTime? _lastSuccessfulRefresh;
    private TrafficSnapshot _snapshot = TrafficSnapshot.Empty;

    public TrafficViewModel(
        CancellationToken lifetimeToken = default,
        ITrafficHourService? trafficHourService = null)
        : this(lifetimeToken, useDesignTimeData: false, trafficHourService: trafficHourService)
    {
    }

#if DEBUG
    /// <summary>WPF 设计器入口：使用内存中的示例流量，不访问真实网卡或本机历史文件。</summary>
    public TrafficViewModel() : this(default, useDesignTimeData: true, trafficHourService: null)
    {
    }

#endif
#if DEBUG
    public TrafficViewModel(
        CancellationToken lifetimeToken,
        bool useDesignTimeData,
        ITrafficHourService? trafficHourService = null)
#else
    private TrafficViewModel(
        CancellationToken lifetimeToken,
        bool useDesignTimeData,
        ITrafficHourService? trafficHourService = null)
#endif
    {
        _lifetimeToken = lifetimeToken;
        _trafficHourService = trafficHourService ?? new TrafficHourService();
#if DEBUG
        _useDesignTimeData = useDesignTimeData;
#endif
        RefreshCommand = _refreshCommand = new AsyncCommand(RefreshAsync, () => CanRefresh);
        ExportCommand = _exportCommand = new AsyncCommand(ExportAsync, () => CanExport);
        ClearHistoryCommand = new AsyncCommand(() => Task.CompletedTask, () => false);
#if DEBUG
        if (useDesignTimeData)
        {
            Apply(DesignTimeTrafficService.ReadSnapshot());
            StatusText = "设计示例数据";
            LastUpdatedText = StatusText;
        }
#endif
    }

    public ObservableCollection<TrafficHourBar> HourlyBars { get; } = new();
    public ObservableCollection<TrafficAdapterShare> AdapterShares { get; } = new();
    public ICommand RefreshCommand { get; }
    public ICommand ExportCommand { get; }
    public ICommand ClearHistoryCommand { get; }

    public bool IsLoading
    {
        get => _isLoading;
        private set
        {
            if (!SetProperty(ref _isLoading, value)) return;
            OnPropertyChanged(nameof(IsFirstLoad));
            OnPropertyChanged(nameof(ShowEmptyState));
            OnPropertyChanged(nameof(ShowUnavailableState));
            OnPropertyChanged(nameof(DataOpacity));
            OnPropertyChanged(nameof(CanRefresh));
            _refreshCommand?.RaiseCanExecuteChanged();
            _exportCommand?.RaiseCanExecuteChanged();
        }
    }

    public bool IsFirstLoad => IsLoading && !HasData;
    public double DataOpacity => IsLoading && HasData ? 0.55 : 1;
    public bool HasData
    {
        get => _hasData;
        private set
        {
            if (!SetProperty(ref _hasData, value)) return;
            OnPropertyChanged(nameof(IsFirstLoad));
            OnPropertyChanged(nameof(ShowEmptyState));
            OnPropertyChanged(nameof(ShowUnavailableState));
            OnPropertyChanged(nameof(CanExport));
            _exportCommand?.RaiseCanExecuteChanged();
        }
    }
    public bool ShowEmptyState => !IsLoading && !HasData && !HasError;
    public bool ShowUnavailableState => !IsLoading && !HasData && HasError;
    public bool CanRefresh => !IsLoading && !IsExporting;
    public bool CanExport => HasData && !IsLoading && !IsExporting;
    private bool IsExporting
    {
        get => _isExporting;
        set
        {
            if (!SetProperty(ref _isExporting, value)) return;
            OnPropertyChanged(nameof(CanRefresh));
            OnPropertyChanged(nameof(CanExport));
            _refreshCommand?.RaiseCanExecuteChanged();
            _exportCommand?.RaiseCanExecuteChanged();
        }
    }
    public bool HasError
    {
        get => _hasError;
        private set
        {
            if (!SetProperty(ref _hasError, value)) return;
            OnPropertyChanged(nameof(ShowEmptyState));
            OnPropertyChanged(nameof(ShowUnavailableState));
        }
    }
    public bool IsStale { get => _isStale; private set => SetProperty(ref _isStale, value); }
    public bool HasAdapterShares => AdapterShares.Count > 0;
    public bool HasNoAdapterShares => !HasAdapterShares;
    public bool HasChartData => HourlyBars.Any(bar => bar.HasData);
    public bool HasNoChartData => !HasChartData;
    public string StatusText { get => _statusText; private set => SetProperty(ref _statusText, value); }
    public string LastUpdatedText { get => _lastUpdatedText; private set => SetProperty(ref _lastUpdatedText, value); }
    public string TodayDownText { get => _todayDownText; private set => SetProperty(ref _todayDownText, value); }
    public string TodayUpText { get => _todayUpText; private set => SetProperty(ref _todayUpText, value); }
    public string WeekDownText { get => _weekDownText; private set => SetProperty(ref _weekDownText, value); }
    public string WeekUpText { get => _weekUpText; private set => SetProperty(ref _weekUpText, value); }
    public string ErrorReason { get => _errorReason; private set => SetProperty(ref _errorReason, value); }
    public string ErrorCause { get => _errorCause; private set => SetProperty(ref _errorCause, value); }
    public string ErrorSolution { get => _errorSolution; private set => SetProperty(ref _errorSolution, value); }

    public bool IsToday { get => _selectedPeriod == TrafficPeriod.Today; set { if (value) SelectPeriod(TrafficPeriod.Today); } }
    public bool IsYesterday { get => _selectedPeriod == TrafficPeriod.Yesterday; set { if (value) SelectPeriod(TrafficPeriod.Yesterday); } }
    public bool IsLast7Days { get => _selectedPeriod == TrafficPeriod.Last7Days; set { if (value) SelectPeriod(TrafficPeriod.Last7Days); } }

    public void SetExportPathProvider(Func<Task<string?>> chooseExportPath)
        => _chooseExportPath = chooseExportPath ?? throw new ArgumentNullException(nameof(chooseExportPath));

    public void SelectPeriod(string period)
    {
        if (!Enum.TryParse<TrafficPeriod>(period, ignoreCase: true, out var parsed)) return;
        SelectPeriod(parsed);
    }

    public void CheckStale()
    {
        IsStale = HasData && _lastSuccessfulRefresh is { } refreshedAt && DateTime.Now - refreshedAt >= TimeSpan.FromMinutes(3);
    }

    public async Task RefreshAsync()
    {
        if (!CanRefresh) return;
        IsLoading = true;
        HasError = false;
        StatusText = HasData ? "更新中…" : "读取中…";

        try
        {
            using var linked = CancellationTokenSource.CreateLinkedTokenSource(_lifetimeToken);
            var snapshot = await Task.Run(() => ReadSnapshot(linked.Token), linked.Token);
            var hourlyResult = await _trafficHourService.ReadTodayAsync(linked.Token);
            if (hourlyResult.IsSuccess && hourlyResult.Value is not null)
                _todayHourlyPoints = hourlyResult.Value;

            Apply(snapshot);
            IsStale = false;
            _lastSuccessfulRefresh = DateTime.Now;
            LastUpdatedText = $"更新于 {_lastSuccessfulRefresh:HH:mm:ss}";
            StatusText = HasData ? $"已更新 {_lastSuccessfulRefresh:HH:mm:ss}" : "暂无本机流量记录";
        }
        catch (OperationCanceledException)
        {
            StatusText = "读取已取消";
            CheckStale();
        }
        catch (Exception ex)
        {
            ShowError("读取本机流量失败", $"{ex.GetType().Name}: {ex.Message}", "检查网卡状态和本机数据目录权限后重试");
            CheckStale();
        }
        finally
        {
            IsLoading = false;
        }
    }

    private async Task ExportAsync()
    {
        if (_chooseExportPath is null || IsExporting || IsLoading) return;
        IsExporting = true;
        try
        {
            var path = await _chooseExportPath();
            if (string.IsNullOrWhiteSpace(path)) return;

#if DEBUG
            var exported = _useDesignTimeData
                ? await Task.Run(() => BuildDesignTimeExport(path, _snapshot.Last7Days, _lifetimeToken), _lifetimeToken)
                : await Task.Run(() => BuildExport(path, _lifetimeToken), _lifetimeToken);
#else
            var exported = await Task.Run(() => BuildExport(path, _lifetimeToken), _lifetimeToken);
#endif
            StatusText = exported == 0 ? "没有可导出的流量记录" : $"已导出 {exported} 条本机流量记录";
        }
        catch (OperationCanceledException)
        {
            StatusText = "导出已取消";
        }
        catch (Exception ex)
        {
            ShowError("导出本机流量失败", $"{ex.GetType().Name}: {ex.Message}", "检查目标文件是否可写和磁盘空间后重试");
        }
        finally
        {
            IsExporting = false;
        }
    }

    private void SelectPeriod(TrafficPeriod period)
    {
        if (_selectedPeriod == period) return;
        _selectedPeriod = period;
        OnPropertyChanged(nameof(IsToday));
        OnPropertyChanged(nameof(IsYesterday));
        OnPropertyChanged(nameof(IsLast7Days));
        RebuildChart();
    }

    private void Apply(TrafficSnapshot snapshot)
    {
        _snapshot = snapshot;
        var (todayDown, todayUp) = Totals(snapshot.Today);
        var (weekDown, weekUp) = Totals(snapshot.Last7Days);
        TodayDownText = Traffic.SizeText(todayDown);
        TodayUpText = Traffic.SizeText(todayUp);
        WeekDownText = Traffic.SizeText(weekDown);
        WeekUpText = Traffic.SizeText(weekUp);
        HasData = snapshot.Today.Count > 0 || snapshot.Yesterday.Count > 0 || snapshot.Last7Days.Count > 0;

        AdapterShares.Clear();
        var adapters = snapshot.TodayAdapters;
        var todayDownTotal = adapters.Sum(adapter => adapter.downMb);
        foreach (var adapter in adapters.OrderByDescending(adapter => adapter.downMb).Take(2))
        {
            var share = todayDownTotal <= 0 ? 0 : adapter.downMb / todayDownTotal;
            AdapterShares.Add(new TrafficAdapterShare
            {
                Name = adapter.adapter,
                ShareText = $"{share:P0}",
                ShareWidth = 72 * share,
            });
        }
        OnPropertyChanged(nameof(HasAdapterShares));
        OnPropertyChanged(nameof(HasNoAdapterShares));
        RebuildChart();
    }

    private void RebuildChart()
    {
        var rows = _selectedPeriod switch
        {
            TrafficPeriod.Yesterday => _snapshot.Yesterday,
            TrafficPeriod.Last7Days => _snapshot.Last7Days,
            _ => _snapshot.Today,
        };
        var buckets = new double[24][];
        for (var hour = 0; hour < buckets.Length; hour++) buckets[hour] = new double[2];
        if (_selectedPeriod == TrafficPeriod.Today && _todayHourlyPoints.Count > 0)
        {
            foreach (var point in _todayHourlyPoints)
            {
                if (point.HourIndex < 0 || point.HourIndex >= buckets.Length) continue;
                buckets[point.HourIndex][0] = point.DownMb;
                buckets[point.HourIndex][1] = point.UpMb;
            }
        }
        else
        {
            foreach (var row in rows)
            {
                var hour = row.Time.Hour;
                buckets[hour][0] += row.DownKb / 1024.0;
                buckets[hour][1] += row.UpKb / 1024.0;
            }
        }

        var maximum = buckets.Max(bucket => Math.Max(bucket[0], bucket[1]));
        HourlyBars.Clear();
        for (var hour = 0; hour < buckets.Length; hour++)
        {
            var down = buckets[hour][0];
            var up = buckets[hour][1];
            HourlyBars.Add(new TrafficHourBar
            {
                HourLabel = $"{hour:00}",
                ShowHourLabel = hour % 3 == 0 || hour == 23,
                DownHeight = maximum <= 0 ? 0 : 132 * down / maximum,
                UpHeight = maximum <= 0 ? 0 : 132 * up / maximum,
                HasDown = down > 0,
                HasUp = up > 0,
                TooltipText = $"{hour:00}:00　下行 {Traffic.SizeText(down)}　上行 {Traffic.SizeText(up)}",
            });
        }
        OnPropertyChanged(nameof(HasChartData));
        OnPropertyChanged(nameof(HasNoChartData));
    }

    private TrafficSnapshot ReadSnapshot(CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
#if DEBUG
        if (_useDesignTimeData) return DesignTimeTrafficService.ReadSnapshot();
#endif
        var samples = Traffic.Sample();
        cancellationToken.ThrowIfCancellationRequested();
        Traffic.Append(samples);
        cancellationToken.ThrowIfCancellationRequested();
        return ReadSnapshot();
    }

    private static TrafficSnapshot ReadSnapshot()
    {
        var today = Traffic.ReadDay(DateTime.Today);
        var yesterday = Traffic.ReadDay(DateTime.Today.AddDays(-1));
        var week = Enumerable.Range(0, 7)
            .SelectMany(offset => Traffic.ReadDay(DateTime.Today.AddDays(-offset)))
            .OrderBy(row => row.Time)
            .ToArray();
        var adapters = Traffic.PerAdapter(DateTime.Today);
        return new TrafficSnapshot(today, yesterday, week, adapters);
    }

    private static (double DownMb, double UpMb) Totals(IEnumerable<Traffic.Row> rows)
        => (rows.Sum(row => row.DownKb) / 1024.0, rows.Sum(row => row.UpKb) / 1024.0);

    private static int BuildExport(string path, CancellationToken cancellationToken)
    {
        var builder = new StringBuilder();
        builder.AppendLine("时间,网卡,下行KB,上行KB");
        var count = 0;
        for (var day = DateTime.Today.AddDays(-29); day <= DateTime.Today; day = day.AddDays(1))
        {
            cancellationToken.ThrowIfCancellationRequested();
            foreach (var row in Traffic.ReadDay(day))
            {
                cancellationToken.ThrowIfCancellationRequested();
                AppendCsvRow(builder, row);
                count++;
            }
        }
        if (count > 0) File.WriteAllText(path, builder.ToString(), new UTF8Encoding(encoderShouldEmitUTF8Identifier: true));
        return count;
    }

#if DEBUG
    private static int BuildDesignTimeExport(string path, IEnumerable<Traffic.Row> rows, CancellationToken cancellationToken)
    {
        var builder = new StringBuilder();
        builder.AppendLine("时间,网卡,下行KB,上行KB");
        var count = 0;
        foreach (var row in rows)
        {
            cancellationToken.ThrowIfCancellationRequested();
            AppendCsvRow(builder, row);
            count++;
        }
        if (count > 0) File.WriteAllText(path, builder.ToString(), new UTF8Encoding(encoderShouldEmitUTF8Identifier: true));
        return count;
    }
#endif

    private static void AppendCsvRow(StringBuilder builder, Traffic.Row row)
    {
        builder.Append(Csv(row.Time.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture))).Append(',')
            .Append(Csv(row.Adapter)).Append(',')
            .Append(row.DownKb.ToString("F1", CultureInfo.InvariantCulture)).Append(',')
            .AppendLine(row.UpKb.ToString("F1", CultureInfo.InvariantCulture));
    }

    private static string Csv(string value)
    {
        var escaped = value.Replace("\"", "\"\"");
        return "\"" + escaped + "\"";
    }

    private void ShowError(string reason, string cause, string solution)
    {
        HasError = true;
        ErrorReason = string.IsNullOrWhiteSpace(reason) ? "流量操作失败" : reason;
        ErrorCause = string.IsNullOrWhiteSpace(cause) ? "未知原因" : cause;
        ErrorSolution = string.IsNullOrWhiteSpace(solution) ? "请重试" : solution;
        StatusText = "失败";
    }

    private sealed record TrafficSnapshot(
        IReadOnlyList<Traffic.Row> Today,
        IReadOnlyList<Traffic.Row> Yesterday,
        IReadOnlyList<Traffic.Row> Last7Days,
        IReadOnlyList<(string adapter, double downMb, double upMb)> TodayAdapters)
    {
        public static TrafficSnapshot Empty { get; } = new(Array.Empty<Traffic.Row>(), Array.Empty<Traffic.Row>(), Array.Empty<Traffic.Row>(), Array.Empty<(string, double, double)>());
    }

    private enum TrafficPeriod { Today, Yesterday, Last7Days }

#if DEBUG
    private static class DesignTimeTrafficService
    {
        private static readonly int[] Hours = { 1, 5, 9, 13, 17, 21 };
        private static readonly double[] DownKb = { 24 * 1024, 80 * 1024, 420 * 1024, 190 * 1024, 110 * 1024, 56 * 1024 };
        private static readonly double[] UpKb = { 4 * 1024, 12 * 1024, 42 * 1024, 28 * 1024, 18 * 1024, 9 * 1024 };

        public static TrafficSnapshot ReadSnapshot()
        {
            var today = ReadDay(DateTime.Today, 1);
            var yesterday = ReadDay(DateTime.Today.AddDays(-1), 0.78);
            var week = Enumerable.Range(0, 7)
                .SelectMany(offset => ReadDay(DateTime.Today.AddDays(-offset), Math.Max(0.28, 1 - offset * 0.1)))
                .OrderBy(row => row.Time)
                .ToArray();
            var adapters = new (string adapter, double downMb, double upMb)[]
            {
                ("示例网卡 A", 620, 75),
                ("示例网卡 B", 260, 38),
            };
            return new TrafficSnapshot(today, yesterday, week, adapters);
        }

        private static Traffic.Row[] ReadDay(DateTime day, double scale)
            => Enumerable.Range(0, Hours.Length)
                .Select(index => new Traffic.Row
                {
                    Time = day.Date.AddHours(Hours[index]),
                    Adapter = index % 2 == 0 ? "示例网卡 A" : "示例网卡 B",
                    DownKb = DownKb[index] * scale,
                    UpKb = UpKb[index] * scale,
                })
                .ToArray();
    }
#endif
}

public sealed class TrafficHourBar
{
    public string HourLabel { get; init; } = "";
    public string TooltipText { get; init; } = "";
    public double DownHeight { get; init; }
    public double UpHeight { get; init; }
    public bool HasDown { get; init; }
    public bool HasUp { get; init; }
    public bool ShowHourLabel { get; init; }
    public bool HasData => HasDown || HasUp;
}

public sealed class TrafficAdapterShare
{
    public string Name { get; init; } = "";
    public string ShareText { get; init; } = "";
    public double ShareWidth { get; init; }
}
