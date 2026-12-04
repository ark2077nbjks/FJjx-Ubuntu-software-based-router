using System.Collections.ObjectModel;
using System.Windows.Input;
using NetPanel.Services;

namespace NetPanel.ViewModels;

public sealed class WirelessClient
{
    public string Mac { get; init; } = "";
    public string Signal { get; init; } = "—";
    public string SignalWidth { get; init; } = "0";
    public string Downlink { get; init; } = "—";
    public string Uplink { get; init; } = "—";
    public string Idle { get; init; } = "—";
}

public sealed class WirelessViewModel : ViewModelBase
{
    private static readonly int[] Channels24 = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13 };
    private static readonly int[] Channels5 = { 36, 40, 44, 48, 149, 153, 157, 161, 165 };

    private readonly CancellationToken _lifetime;
    private readonly bool _useSampleData;
    private CancellationTokenSource? _refreshCts;
    private bool _isRefreshing;
    private bool _isSwitching;
    private bool _isPreviewing;
    private bool _isClientTab;
    private bool _selectionInitialized;
    private bool _hasLoaded;
    private bool _hasError;
    private string _errorReason = "";
    private string _errorCause = "";
    private string _errorSolution = "";
    private string _statusText = "尚未读取";
    private string _previewText = "";
    private string _band = "2.4G";
    private int _channel = 6;
    private string _currentBand = "—";
    private string _currentChannel = "—";
    private string _currentWidth = "—";
    private string _currentPower = "—";
    private string _currentSsid = "—";
    private string _currentInterface = "—";
    private DateTime _lastUpdated;

    #if DEBUG
    public WirelessViewModel() : this(default, true) { }
    public WirelessViewModel(bool useSampleData) : this(default, useSampleData) { }
    #endif

    public WirelessViewModel(CancellationToken lifetime = default) : this(lifetime, false) { }

#if DEBUG
    public WirelessViewModel(CancellationToken lifetime, bool useSampleData)
#else
    private WirelessViewModel(CancellationToken lifetime, bool useSampleData)
#endif
    {
        _lifetime = lifetime;
        _useSampleData = useSampleData;
        RefreshCommand = new AsyncCommand(RefreshAsync, () => !IsBusy);
        PreviewCommand = new AsyncCommand(PreviewAsync, () => !IsBusy);
        if (_useSampleData) LoadSampleData();
    }

    public ObservableCollection<WirelessClient> Clients { get; } = new();
    public IReadOnlyList<string> Bands { get; } = new[] { "2.4G", "5G" };
    public IReadOnlyList<int> Channels => _band == "5G" ? Channels5 : Channels24;

    public ICommand RefreshCommand { get; }
    public ICommand PreviewCommand { get; }

    public Func<string, Task<bool>>? ConfirmSwitchAsync { get; set; }

    public bool IsRefreshing
    {
        get => _isRefreshing;
        private set
        {
            if (SetProperty(ref _isRefreshing, value))
            {
                OnPropertyChanged(nameof(IsBusy));
                OnPropertyChanged(nameof(IsInitialLoading));
                RaiseCommands();
            }
        }
    }

    public bool IsSwitching
    {
        get => _isSwitching;
        private set
        {
            if (SetProperty(ref _isSwitching, value))
            {
                OnPropertyChanged(nameof(IsBusy));
                RaiseCommands();
            }
        }
    }

    public bool IsPreviewing
    {
        get => _isPreviewing;
        private set
        {
            if (SetProperty(ref _isPreviewing, value))
            {
                OnPropertyChanged(nameof(IsBusy));
                RaiseCommands();
            }
        }
    }

    public bool IsBusy => IsRefreshing || IsSwitching || IsPreviewing;
    public bool IsInitialLoading => IsRefreshing && !_hasLoaded;
    public bool IsEmpty => _hasLoaded && !IsRefreshing && !HasError && Clients.Count == 0;

    public bool IsClientTab
    {
        get => _isClientTab;
        private set => SetProperty(ref _isClientTab, value);
    }

    public void SelectTab(string tab)
    {
        IsClientTab = tab == "clients";
    }

    public bool HasError
    {
        get => _hasError;
        private set
        {
            if (SetProperty(ref _hasError, value))
                OnPropertyChanged(nameof(IsEmpty));
        }
    }

    public string ErrorReason { get => _errorReason; private set => SetProperty(ref _errorReason, value); }
    public string ErrorCause { get => _errorCause; private set => SetProperty(ref _errorCause, value); }
    public string ErrorSolution { get => _errorSolution; private set => SetProperty(ref _errorSolution, value); }
    public string StatusText { get => _statusText; private set => SetProperty(ref _statusText, value); }
    public string PreviewText { get => _previewText; private set => SetProperty(ref _previewText, value); }

    public string SelectedBand
    {
        get => _band;
        set
        {
            if (!SetProperty(ref _band, value)) return;
            var next = value == "5G" ? 36 : 6;
            SelectedChannel = Channels.Contains(_channel) ? _channel : next;
            OnPropertyChanged(nameof(Channels));
            OnPropertyChanged(nameof(SelectedTarget));
        }
    }

    public int SelectedChannel
    {
        get => _channel;
        set
        {
            if (SetProperty(ref _channel, value))
                OnPropertyChanged(nameof(SelectedTarget));
        }
    }

    public string CurrentBand { get => _currentBand; private set => SetProperty(ref _currentBand, value); }
    public string CurrentChannel { get => _currentChannel; private set => SetProperty(ref _currentChannel, value); }
    public string CurrentWidth { get => _currentWidth; private set => SetProperty(ref _currentWidth, value); }
    public string CurrentPower { get => _currentPower; private set => SetProperty(ref _currentPower, value); }
    public string CurrentSsid { get => _currentSsid; private set => SetProperty(ref _currentSsid, value); }
    public string CurrentInterface { get => _currentInterface; private set => SetProperty(ref _currentInterface, value); }
    public string CurrentClientCount => Clients.Count.ToString();
    public string UpdatedText => _lastUpdated == default ? "未更新" : $"更新于 {_lastUpdated:HH:mm:ss}";
    public string FooterText => $"{CurrentInterface} · {UpdatedText}";
    public string SelectedTarget => $"{SelectedBand} / 信道 {SelectedChannel}";

    public async Task RefreshAsync()
    {
        if (IsBusy) return;
        if (_useSampleData)
        {
            LoadSampleData();
            return;
        }
        IsRefreshing = true;
        HasError = false;
        PreviewText = "";
        _refreshCts?.Cancel();
        _refreshCts?.Dispose();
        _refreshCts = CancellationTokenSource.CreateLinkedTokenSource(_lifetime);
        try
        {
            var ap = await Task.Run(() => ApGather.ReadAsync(), _refreshCts.Token);
            _refreshCts.Token.ThrowIfCancellationRequested();
            Apply(ap);
        }
        catch (OperationCanceledException)
        {
            StatusText = "读取已取消";
        }
        catch (Exception ex)
        {
            AppPaths.Log("[无线] 刷新异常：" + ex.GetType().Name);
            ShowError("读取无线状态失败", "远端 AP 查询没有完成", "检查连接页配置和软路由状态后重试");
        }
        finally
        {
            IsRefreshing = false;
            _refreshCts?.Dispose();
            _refreshCts = null;
        }
    }

    public async Task PreviewAsync()
    {
        if (IsBusy) return;
        if (_useSampleData)
        {
            PreviewText = "Debug 示例数据：无线 Service 未调用。";
            StatusText = "Debug 预览";
            return;
        }
        IsPreviewing = true;
        HasError = false;
        try
        {
            var cfg = RemoteConfig.Load();
            if (!cfg.IsConfigured)
            {
                ShowError("预演无法执行", "连接页还没有远端地址和用户名", "先到连接页保存软路由地址后重试");
                return;
            }

            var installed = await Task.Run(() => RouterCtl.IsInstalledAsync(cfg), _lifetime);
            var ap = await Task.Run(() => ApGather.ReadAsync(), _lifetime);
            PreviewText = installed && ap.Ok
                ? $"状态检查完成：远端助手可用，AP 正在 {ap.BandText} / 信道 {ap.ChText.Split('（')[0]} 运行；Service 未提供可用信道检查"
                : installed
                    ? "预演未通过：远端助手可用，但 AP 当前没有运行"
                    : "预演未通过：远端没有安装无线变更助手";
            StatusText = "预演完成";
        }
        catch (OperationCanceledException)
        {
            StatusText = "预演已取消";
        }
        catch (Exception ex)
        {
            AppPaths.Log("[无线] 预演异常：" + ex.GetType().Name);
            ShowError("预演失败", "读取远端助手或 AP 状态时发生异常", "检查连接页配置后重试");
        }
        finally
        {
            IsPreviewing = false;
        }
    }

    public async Task SwitchAsync()
    {
        if (IsBusy) return;
        if (_useSampleData)
        {
            StatusText = "Debug 示例数据仅用于界面预览";
            return;
        }
        var target = SelectedTarget;
        if (ConfirmSwitchAsync is not null && !await ConfirmSwitchAsync(target))
        {
            StatusText = "已取消切换";
            return;
        }

        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured)
        {
            ShowError("切换无法执行", "连接页还没有远端地址和用户名", "先到连接页保存软路由地址后重试");
            return;
        }

        IsSwitching = true;
        HasError = false;
        try
        {
            if (!await Task.Run(() => RouterCtl.IsInstalledAsync(cfg), _lifetime))
            {
                ShowError("切换无法执行", "远端没有安装无线变更助手", "先在连接页打开终端安装遥控助手，再重试");
                return;
            }

            var outcome = await NetworkGate.RunAsync("切换无线频段", async _ =>
            {
                var result = SelectedBand == "5G"
                    ? await RouterCtl.Set5GAsync(cfg, SelectedChannel, message => StatusText = message)
                    : await RouterCtl.Set2GAsync(cfg, SelectedChannel, message => StatusText = message);
                return result;
            }, _lifetime);

            if (!outcome.Ran)
            {
                ShowError("无线切换未执行", outcome.Detail, "等待当前网络操作完成后重试");
                return;
            }

            if (!outcome.Ok)
            {
                ShowError("无线切换失败", outcome.Detail, "等待 AP 恢复后刷新状态；仍失败时检查远端日志");
                return;
            }

            StatusText = "切换完成，正在回读 AP 状态";
            await Task.Delay(TimeSpan.FromSeconds(2), _lifetime);
            IsSwitching = false;
            await RefreshAsync();
        }
        catch (OperationCanceledException)
        {
            StatusText = "切换已取消";
        }
        catch (Exception ex)
        {
            AppPaths.Log("[无线] 切换异常：" + ex.GetType().Name);
            ShowError("无线切换异常", "远端切换过程没有正常返回", "等待 AP 恢复后刷新状态；仍失败时检查远端日志");
        }
        finally
        {
            IsSwitching = false;
        }
    }

    public void Cancel()
    {
        _refreshCts?.Cancel();
        if (IsSwitching) StatusText = "页面已离开，等待远端操作完成";
    }

    private void Apply(ApInfo ap)
    {
        _hasLoaded = true;
        if (ap.Ok && !_selectionInitialized)
        {
            _selectionInitialized = true;
            SelectedBand = ap.Band == "5G" ? "5G" : "2.4G";
            if (int.TryParse(ap.Ch, out var channel) && Channels.Contains(channel))
                SelectedChannel = channel;
        }
        CurrentBand = ap.BandText;
        CurrentChannel = ap.ChText;
        CurrentWidth = ap.WidthText;
        CurrentPower = ap.PowerText;
        CurrentSsid = ap.SsidText;
        CurrentInterface = string.IsNullOrWhiteSpace(ap.Iface) ? "—" : ap.Iface;

        Clients.Clear();
        foreach (var sta in ap.Stas)
        {
            var signal = sta.Signal.Length == 0 ? "—" : sta.Signal;
            var number = int.TryParse(sta.Signal.Replace(" dBm", ""), out var dbm) ? dbm : -100;
            var width = Math.Clamp((number + 90) * 100 / 50, 0, 100).ToString();
            Clients.Add(new WirelessClient
            {
                Mac = string.IsNullOrWhiteSpace(sta.Mac) ? "未知设备" : sta.Mac,
                Signal = signal,
                SignalWidth = width,
                Downlink = string.IsNullOrWhiteSpace(sta.Rx) ? "—" : sta.Rx + " Mbit/s",
                Uplink = string.IsNullOrWhiteSpace(sta.Tx) ? "—" : sta.Tx + " Mbit/s",
                Idle = string.IsNullOrWhiteSpace(sta.Inactive) ? "—" : FormatIdle(sta.Inactive),
            });
        }

        _lastUpdated = DateTime.Now;
        OnPropertyChanged(nameof(CurrentClientCount));
        OnPropertyChanged(nameof(UpdatedText));
        OnPropertyChanged(nameof(FooterText));
        OnPropertyChanged(nameof(IsEmpty));

        if (!ap.Ok)
        {
            ShowError("AP 未运行", string.IsNullOrWhiteSpace(ap.Err) ? "远端没有返回 AP 状态" : ap.Err, "检查连接页和远端网卡模式后重试");
            return;
        }

        HasError = false;
        StatusText = "读取成功";
    }

    private void LoadSampleData()
    {
        var sample = new ApInfo
        {
            Ok = true,
            Iface = "示例 AP",
            IfType = "AP",
            Freq = "2437",
            Ch = "6",
            Width = "20",
            Power = "18",
            Ssid = "示例无线网络",
            StaCount = 2,
            Stas =
            {
                new ApSta { Mac = "02:00:00:00:00:01", Signal = "-56 dBm", Tx = "72.2", Rx = "86.7", Inactive = "3000" },
                new ApSta { Mac = "02:00:00:00:00:02", Signal = "-78 dBm", Tx = "6.0", Rx = "6.5", Inactive = "90000" },
            },
        };
        Apply(sample);
        _hasLoaded = true;
        OnPropertyChanged(nameof(IsInitialLoading));
        StatusText = "Debug 示例数据";
        _lastUpdated = DateTime.Now;
        OnPropertyChanged(nameof(UpdatedText));
        OnPropertyChanged(nameof(FooterText));
    }

    private static string FormatIdle(string raw)
    {
        if (!int.TryParse(raw, out var milliseconds)) return raw;
        return milliseconds < 1000 ? $"{milliseconds} ms" : $"{milliseconds / 1000}s";
    }

    private void ShowError(string reason, string cause, string solution)
    {
        HasError = true;
        ErrorReason = string.IsNullOrWhiteSpace(reason) ? "无线操作失败" : reason;
        ErrorCause = string.IsNullOrWhiteSpace(cause) ? "未知原因" : cause;
        ErrorSolution = string.IsNullOrWhiteSpace(solution) ? "请重试" : solution;
        StatusText = "失败";
    }

    private void RaiseCommands()
    {
        (RefreshCommand as AsyncCommand)?.RaiseCanExecuteChanged();
        (PreviewCommand as AsyncCommand)?.RaiseCanExecuteChanged();
    }
}
