using System.Collections.ObjectModel;
using System.Windows.Input;
using NetPanel.Models;
using NetPanel.Services;

namespace NetPanel.ViewModels;

/// <summary>设备动作种类（前端命令抽象）。B4 接口就绪前只用于占位提示，不推测 Service 签名。</summary>
public enum DeviceActionKind { Block, Unblock, Pin, Unpin, Limit, Wake, Rename }

/// <summary>一次设备动作请求：设备 + 动作 + 可选参数（IP / 限速值 / 新名字）。</summary>
public sealed record DeviceActionRequest(DeviceActionKind Kind, LanDevice Device, string? Arg = null);

/// <summary>
/// 设备页 ViewModel（F5）。通过 IDeviceService 扫描设备并读取静态租约，通过 B8 服务补充身份、派生状态、时间线与命令索引。
/// 拉黑/解除/固定IP/租约/唤醒/下行限速等动作，
/// 等 GPT代码 把对应接口落到 IDeviceService 后再接（不在 VM 里直接调 LanScan/RouterCtl）。
/// 不写死网段：默认网段接口 LoadDefaultScanCidrsAsync 未就绪前，由宿主传入 ScanCidr；空则走 Service 的失败三段式。
/// </summary>
public sealed class DeviceViewModel : ViewModelBase
{
    private readonly IDeviceService _service;
    private readonly IDeviceStateService _deviceStateService;
    private readonly IDeviceIdentityService _deviceIdentityService;
    private readonly IDeviceTimelineService _deviceTimelineService;
    private readonly ICommandIndexService _commandIndexService;
    private readonly Func<RemoteConfig> _config;
    private readonly CancellationToken _lifetime;
    private CancellationTokenSource? _scanCts;

    public DeviceViewModel(
        IDeviceService service,
        Func<RemoteConfig> configProvider,
        CancellationToken lifetimeToken = default,
        IDeviceStateService? deviceStateService = null,
        IDeviceIdentityService? deviceIdentityService = null,
        IDeviceTimelineService? deviceTimelineService = null,
        ICommandIndexService? commandIndexService = null)
    {
        _service = service ?? throw new ArgumentNullException(nameof(service));
        _deviceStateService = deviceStateService ?? new DeviceStateService();
        _deviceIdentityService = deviceIdentityService ?? new DeviceIdentityService();
        _deviceTimelineService = deviceTimelineService ?? new DeviceTimelineService();
        _commandIndexService = commandIndexService ?? new CommandIndexService();
        _config = configProvider ?? throw new ArgumentNullException(nameof(configProvider));
        _lifetime = lifetimeToken;

        ScanCommand = new AsyncCommand(ScanAsync, () => !IsScanning, label: "扫描设备");
        StopScanCommand = new AsyncCommand(async () => { _scanCts?.Cancel(); await Task.CompletedTask; }, () => IsScanning);
        LoadPinsCommand = new AsyncCommand(LoadPinsAsync, () => !IsScanning);
    }

    private string _scanCidr = "";
    public string ScanCidr
    {
        get => _scanCidr;
        set
        {
            if (!SetProperty(ref _scanCidr, value)) return;
            if (_hasError && _errorReason == "未检测到本机网段" && !string.IsNullOrWhiteSpace(value))
            {
                HasError = false;
                StatusText = "扫描：未扫描";
                OnPropertyChanged(nameof(IsEmpty));
            }
        }
    }

    private bool _isScanning;
    public bool IsScanning
    {
        get => _isScanning;
        private set
        {
            if (SetProperty(ref _isScanning, value))
            {
                OnPropertyChanged(nameof(IsIdle));
                OnPropertyChanged(nameof(IsEmpty));
                (StopScanCommand as AsyncCommand)?.RaiseCanExecuteChanged();
                (ScanCommand as AsyncCommand)?.RaiseCanExecuteChanged();
            }
        }
    }
    public bool IsIdle => !IsScanning;
    public bool IsEmpty => !IsScanning && !HasError && Devices.Count == 0;
    public int DeviceCount => Devices.Count;
    public int OnlineCount => Devices.Count(d => d.State == "在线");
    public int PinCount => Pins.Count;

    private string _statusText = "扫描：未扫描";
    public string StatusText { get => _statusText; private set => SetProperty(ref _statusText, value); }

    private string _pinsStatusText = "";
    public string PinsStatusText { get => _pinsStatusText; private set => SetProperty(ref _pinsStatusText, value); }

    private bool _hasError;
    public bool HasError { get => _hasError; private set => SetProperty(ref _hasError, value); }
    private string _errorReason = "", _errorPossibleCause = "", _errorSolution = "";
    public string ErrorReason { get => _errorReason; private set => SetProperty(ref _errorReason, value); }
    public string ErrorPossibleCause { get => _errorPossibleCause; private set => SetProperty(ref _errorPossibleCause, value); }
    public string ErrorSolution { get => _errorSolution; private set => SetProperty(ref _errorSolution, value); }

    private bool _isStale;
    public bool IsStale { get => _isStale; private set => SetProperty(ref _isStale, value); }

    public ObservableCollection<LanDevice> Devices { get; } = new();
    public ObservableCollection<KeyValueItem> Pins { get; } = new();
    public ObservableCollection<DerivedDeviceStatus> DeviceStates { get; } = new();
    public ObservableCollection<DeviceTimelineEvent> TimelineEvents { get; } = new();
    public ObservableCollection<CommandIndexItem> CommandIndexItems { get; } = new();

    public ICommand ScanCommand { get; }
    public ICommand StopScanCommand { get; }
    public ICommand LoadPinsCommand { get; }

    public void CancelScan() => _scanCts?.Cancel();

    public async Task RefreshAsync()
    {
        await ScanAsync();
        await LoadPinsAsync();
    }

    /// <summary>B4（设备动作接口）是否就绪。接口落地前为 false，View 据此禁用动作按钮。</summary>
    public bool ActionsReady => false;

    /// <summary>动作区占位说明（B4 未就绪时给 View 显示）。</summary>
    public string ActionsHint =>
        "当前仅可查看设备信息；设备操作将在后续版本提供。";

    public void SetDetectedScanCidr(string? cidr)
    {
        ScanCidr = cidr ?? "";
        if (string.IsNullOrWhiteSpace(ScanCidr))
        {
            StatusText = "扫描：未扫描";
            ShowError("未检测到本机网段", "当前网卡没有可用的 IPv4 网段", "连接到网络后重试，或手动输入本机网段");
        }
    }

    public async Task LoadTimelineAsync(
        string mac,
        DateTime? since = null,
        CancellationToken cancellationToken = default)
    {
        using var linked = CancellationTokenSource.CreateLinkedTokenSource(_lifetime, cancellationToken);
        var result = await _deviceTimelineService.ReadAsync(mac, since, linked.Token);
        if (!result.IsSuccess || result.Value is null) return;

        TimelineEvents.Clear();
        foreach (var item in result.Value) TimelineEvents.Add(item);
    }

    /// <summary>
    /// 设备动作统一入口（占位骨架）。B4 就绪后在此映射到 IDeviceService，
    /// ViewModel 不直接引用 LanScan / RouterCtl，也不猜 B4 的具体方法签名。
    /// </summary>
    public Task<Result<string>> ExecuteActionAsync(DeviceActionRequest request, CancellationToken cancellationToken = default)
    {
        if (request is null) throw new ArgumentNullException(nameof(request));
        cancellationToken.ThrowIfCancellationRequested();
        return Task.FromResult(Result<string>.Failure(
            $"设备动作「{request.Kind}」接口未就绪",
            "后端 B4（设备动作 Service 接口）尚未提供",
            "等 B4 落地后在此接线；当前请先在软路由侧手动操作"));
    }

    private async Task ScanAsync()
    {
        if (IsScanning) return;
        IsScanning = true;
        HasError = false;
        StatusText = "扫描中…";
        _scanCts = CancellationTokenSource.CreateLinkedTokenSource(_lifetime);
        try
        {
            var cancellationToken = _scanCts.Token;
            var config = await Task.Run(_config, cancellationToken);
            var uiContext = SynchronizationContext.Current;
            var result = await Task.Run(
                () => _service.ScanAsync(ScanCidr, config, deep: false,
                    progress: msg =>
                    {
                        if (uiContext is null) StatusText = msg;
                        else uiContext.Post(_ => StatusText = msg, null);
                    }, cancellationToken),
                cancellationToken);
            if (result.IsSuccess && result.Value is not null)
            {
                var devices = result.Value.Devices;
                foreach (var device in devices)
                {
                    var identity = await _deviceIdentityService.ResolveAsync(
                        device.Mac,
                        device.Name,
                        device.Conn,
                        device.Ip,
                        manualType: null,
                        cancellationToken: cancellationToken);
                    if (!identity.IsSuccess || identity.Value is null) continue;
                    device.Vendor = identity.Value.Vendor;
                    device.TypeLabel = identity.Value.Type;
                }

                var stateResult = await _deviceStateService.DeriveAsync(
                    devices.Select(device => new DeviceStateInput(
                        device.Mac,
                        device.State == "在线",
                        device.Blocked,
                        device.Source == "本机",
                        ZeroTrafficSince: null)).ToArray(),
                    cancellationToken);
                if (stateResult.IsSuccess && stateResult.Value is not null)
                {
                    DeviceStates.Clear();
                    foreach (var state in stateResult.Value) DeviceStates.Add(state);
                }

                var commandIndex = await _commandIndexService.ReadAsync(
                    devices.Select(device => new CommandDevice(
                        device.Mac,
                        device.Name,
                        string.IsNullOrWhiteSpace(device.Ip) ? device.Conn : device.Ip)).ToArray(),
                    cancellationToken);
                if (commandIndex.IsSuccess && commandIndex.Value is not null)
                {
                    CommandIndexItems.Clear();
                    foreach (var item in commandIndex.Value) CommandIndexItems.Add(item);
                }

                Devices.Clear();
                foreach (var d in devices) Devices.Add(d);
                IsStale = false;
                OnPropertyChanged(nameof(DeviceCount));
                OnPropertyChanged(nameof(OnlineCount));
                OnPropertyChanged(nameof(IsEmpty));
                StatusText = "扫描：成功";
                if (result.Value.NetworkMismatch)
                    StatusText += "（网段与本机网卡不一致，见提示）";
            }
            else
            {
                StatusText = "扫描：失败";
                ShowError(result.Reason, result.PossibleCause, result.Solution);
            }
        }
        catch (OperationCanceledException) { StatusText = "扫描：未扫描"; }
        catch (Exception ex)
        {
            AppPaths.Log("[设备] 扫描异常: " + ex.GetType().Name + ": " + ex.Message);
            StatusText = "扫描：失败";
            ShowError("设备扫描异常", "扫描过程中出现未预期错误", "请重试；若持续出现，到「日志」页查看错误详情");
        }
        finally
        {
            IsScanning = false;
            _scanCts?.Dispose();
            _scanCts = null;
        }
    }

    private async Task LoadPinsAsync()
    {
        PinsStatusText = "正在读取固定租约…";
        try
        {
            var cancellationToken = _lifetime;
            var config = await Task.Run(_config, cancellationToken);
            var result = await Task.Run(
                () => _service.LoadPinsAsync(config, cancellationToken),
                cancellationToken);
            if (result.IsSuccess && result.Value is not null)
            {
                Pins.Clear();
                foreach (var kv in result.Value) Pins.Add(new KeyValueItem { Label = kv.Key, Value = kv.Value });
                OnPropertyChanged(nameof(PinCount));
                PinsStatusText = "";
            }
            else
            {
                PinsStatusText = "读取固定租约失败";
                ShowError(result.Reason, result.PossibleCause, result.Solution, markStale: false);
            }
        }
        catch (OperationCanceledException) { PinsStatusText = ""; }
        catch (Exception ex)
        {
            AppPaths.Log("[设备] 固定租约读取异常: " + ex.GetType().Name + ": " + ex.Message);
            PinsStatusText = "读取固定租约失败";
            ShowError("读取固定租约失败", "读取过程中出现未预期错误", "请重试", markStale: false);
        }
    }

    private void ShowError(string reason, string possibleCause, string solution, bool markStale = true)
    {
        HasError = true;
        if (markStale) IsStale = Devices.Count > 0;
        ErrorReason = string.IsNullOrWhiteSpace(reason) ? "操作失败" : reason;
        ErrorPossibleCause = string.IsNullOrWhiteSpace(possibleCause) ? "未知" : possibleCause;
        ErrorSolution = string.IsNullOrWhiteSpace(solution) ? "请重试" : solution;
        OnPropertyChanged(nameof(IsEmpty));
    }
}
