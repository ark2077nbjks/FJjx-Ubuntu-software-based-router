using System.Collections.ObjectModel;
using System.Windows.Input;
using NetPanel.Models;
using NetPanel.Services;

namespace NetPanel.ViewModels;

/// <summary>
/// 总览页 ViewModel。依赖 IOverviewService 与 IEventStreamService，不引用 WPF 控件。
/// 本期只做浅色；看门狗/内存优化的操作已移 系统 页（远端守护/本机资源），本页只放只读摘要 + 去处理入口（占位，待接线）。
/// 尚未有的数据（实时速率曲线、运行模式操作）需 Traffic/RouterCtl 或 05 号数据需求，本页先不接。
/// </summary>
public sealed class OverviewViewModel : ViewModelBase
{
    private readonly IOverviewService _service;
    private readonly IEventStreamService _eventStreamService;
    private readonly CancellationToken _lifetimeToken;

    private bool _isLoading;
    public bool IsLoading
    {
        get => _isLoading;
        private set
        {
            if (SetProperty(ref _isLoading, value)) OnPropertyChanged(nameof(IsIdle));
        }
    }
    public bool IsIdle => !IsLoading;

    private bool _hasError;
    public bool HasError { get => _hasError; private set => SetProperty(ref _hasError, value); }

    private string _errorReason = "";
    public string ErrorReason { get => _errorReason; private set => SetProperty(ref _errorReason, value); }

    private string _errorPossibleCause = "";
    public string ErrorPossibleCause { get => _errorPossibleCause; private set => SetProperty(ref _errorPossibleCause, value); }

    private string _errorSolution = "";
    public string ErrorSolution { get => _errorSolution; private set => SetProperty(ref _errorSolution, value); }

    private string _statusText = "尚未采集";
    public string StatusText { get => _statusText; private set => SetProperty(ref _statusText, value); }

    private bool _isOnline;
    public bool IsOnline { get => _isOnline; private set => SetProperty(ref _isOnline, value); }

    private bool _isInternetOk = true;
    /// <summary>外网是否已认证可上网（CampusOk）。总览「恢复上网」按钮据此外观：正常=次要，异常=危险。</summary>
    public bool IsInternetOk { get => _isInternetOk; private set => SetProperty(ref _isInternetOk, value); }

    private bool _isStale;
    /// <summary>上次采集失败但保留了旧数据时为 true，界面标注「数据可能已过期」。</summary>
    public bool IsStale { get => _isStale; private set => SetProperty(ref _isStale, value); }

    private string _lastRefreshText = "—";
    public string LastRefreshText { get => _lastRefreshText; private set => SetProperty(ref _lastRefreshText, value); }

    private string _modeText = "当前：—";
    /// <summary>软路由当前模式文案（router/hotspot/未知）。快照里没这个字段，由 MainWindow 采完后填充。</summary>
    public string ModeText { get => _modeText; set => SetProperty(ref _modeText, value); }

    public ObservableCollection<HealthItem> Health { get; } = new();
    public ObservableCollection<KpiItem> Kpis { get; } = new();
    public ObservableCollection<KeyValueItem> RemoteRows { get; } = new();
    public ObservableCollection<RouterEvent> RecentEvents { get; } = new();

    public ICommand RefreshCommand { get; }

    public OverviewViewModel(
        IOverviewService service,
        CancellationToken lifetimeToken = default,
        IEventStreamService? eventStreamService = null)
    {
        _service = service ?? throw new ArgumentNullException(nameof(service));
        _eventStreamService = eventStreamService ?? new EventStreamService(new LogService());
        _lifetimeToken = lifetimeToken;
        RefreshCommand = new AsyncCommand(RefreshAsync);
    }

#if DEBUG
    /// <summary>设计器/调试用：假服务，仅供预览；Release 不编译。</summary>
    public OverviewViewModel() : this(new DesignTimeOverviewService())
    {
    }
#endif

    /// <summary>采集一次。失败按三段式（原因 / 可能原因 / 怎么解决）写入错误提示，不抛裸异常；保留旧数据并标注过期。</summary>
    public async Task RefreshAsync()
    {
        IsLoading = true;
        HasError = false;
        try
        {
            // 传入页面/窗口生命周期令牌（M2 前端剩余）：窗口关闭等会取消正在进行的采集。
            using var linked = CancellationTokenSource.CreateLinkedTokenSource(_lifetimeToken);
            var result = await _service.CollectAsync(linked.Token);
            if (result.IsSuccess && result.Value is not null)
            {
                Apply(result.Value);
                await RefreshEventsAsync(linked.Token);
                IsStale = false;
                StatusText = "采集成功";
            }
            else
            {
                ShowError(result.Reason, result.PossibleCause, result.Solution);
            }
        }
        catch (OperationCanceledException)
        {
            StatusText = "采集已取消";
        }
        catch (Exception ex)
        {
            AppPaths.Log("总览采集异常：" + ex.GetType().Name + ": " + ex.Message);
            ShowError("状态采集异常", "采集过程中出现未预期的异常", "请重试；若持续出现，到「日志」页查看错误详情");
        }
        finally
        {
            IsLoading = false;
            LastRefreshText = DateTime.Now.ToString("HH:mm:ss");
        }
    }

    private async Task RefreshEventsAsync(CancellationToken cancellationToken)
    {
        var result = await _eventStreamService.ReadAsync(
            lastSeen: null,
            cancellationToken: cancellationToken);
        if (!result.IsSuccess || result.Value is null) return;

        RecentEvents.Clear();
        foreach (var item in result.Value) RecentEvents.Add(item);
    }

    private void ShowError(string reason, string possibleCause, string solution)
    {
        HasError = true;
        // 不清空旧数据：保留上一次结果，并标为已过期，避免「旧数据当成当前」。
        IsStale = Kpis.Count > 0;
        ErrorReason = string.IsNullOrWhiteSpace(reason) ? "采集失败" : reason;
        ErrorPossibleCause = string.IsNullOrWhiteSpace(possibleCause) ? "未知" : possibleCause;
        ErrorSolution = string.IsNullOrWhiteSpace(solution) ? "请重试" : solution;
        StatusText = "采集失败";
    }

    private void Apply(Snapshot s)
    {
        IsOnline = s.MiniOnline;
        IsInternetOk = s.CampusOk;

        Health.Clear();
        Health.Add(new HealthItem
        {
            Title = "外网",
            Detail = s.CampusOk ? "已认证" : "未认证 / 掉线",
            Kind = s.CampusOk ? HealthKind.Ok : HealthKind.Danger,
        });
        Health.Add(new HealthItem
        {
            Title = "软路由",
            Detail = s.MiniOnline ? "在线" : "未连接",
            Kind = s.MiniOnline ? HealthKind.Ok : HealthKind.Danger,
        });
        Health.Add(new HealthItem
        {
            Title = "存储",
            Detail = OrDash(s.MiniDisk),
            Kind = string.IsNullOrWhiteSpace(s.MiniDisk) ? HealthKind.Idle : HealthKind.Ok,
        });
        Health.Add(new HealthItem
        {
            Title = "负载",
            Detail = OrDash(s.MiniLoad),
            Kind = string.IsNullOrWhiteSpace(s.MiniLoad) ? HealthKind.Idle : HealthKind.Ok,
        });

        Kpis.Clear();
        Kpis.Add(new KpiItem { Label = "实时速率", Value = "—", Hint = "接入流量数据后显示" });
        Kpis.Add(new KpiItem { Label = "在线设备", Value = OrDash(s.MiniClients), Hint = "接入软路由的客户端" });
        Kpis.Add(new KpiItem { Label = "网关延迟", Value = OrDash(s.MiniRtt), Hint = "到网关 RTT" });
        Kpis.Add(new KpiItem { Label = "远端内存", Value = OrDash(s.MiniMemText), Hint = "软路由内存占用" });

        RemoteRows.Clear();
        RemoteRows.Add(new KeyValueItem { Label = "网关地址", Value = OrDash(s.MiniGw) });
        RemoteRows.Add(new KeyValueItem { Label = "在线状态", Value = s.MiniOnline ? "在线" : "未连接" });
        RemoteRows.Add(new KeyValueItem { Label = "运行时长", Value = OrDash(s.MiniUptime) });
        RemoteRows.Add(new KeyValueItem { Label = "客户端", Value = OrDash(s.MiniClients) });
        RemoteRows.Add(new KeyValueItem { Label = "连接数", Value = OrDash(s.MiniConn) });
        RemoteRows.Add(new KeyValueItem { Label = "负载", Value = OrDash(s.MiniLoad) });
        RemoteRows.Add(new KeyValueItem { Label = "内存", Value = OrDash(s.MiniMemText) });
        RemoteRows.Add(new KeyValueItem { Label = "温度", Value = OrDash(s.MiniTemp) });
        RemoteRows.Add(new KeyValueItem { Label = "磁盘", Value = OrDash(s.MiniDisk) });
    }

    private static string OrDash(string? value) => string.IsNullOrWhiteSpace(value) ? "—" : value!;
}
