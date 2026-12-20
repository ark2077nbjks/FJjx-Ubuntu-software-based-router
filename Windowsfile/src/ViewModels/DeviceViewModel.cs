using System.Collections.ObjectModel;
using NetPanel.Models;
using NetPanel.Services;

namespace NetPanel.ViewModels;

public enum DeviceActionKind { Block, Unblock, Pin, Unpin, Limit, Wake, Rename, UnblockAll }
public sealed record DeviceActionRequest(DeviceActionKind Kind, LanDevice? Device, string? Arg = null);

/// <summary>扫描、固定租约读取与设备管理。修改设备前由视图确认，再通过全局网络锁执行。</summary>
public sealed class DeviceViewModel : ViewModelBase
{
    private readonly IDeviceService _service;
    private readonly IDeviceCsvService _csvService;
    private readonly Func<string, Func<CancellationToken, Task<(bool Ok, string Detail)>>, CancellationToken, Task<NetworkGateOutcome>> _runNetwork;
    public Func<string, string, bool>? ConfirmAction { get; set; }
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
        ICommandIndexService? commandIndexService = null,
        IDeviceCsvService? csvService = null,
        Func<string, Func<CancellationToken, Task<(bool Ok, string Detail)>>, CancellationToken, Task<NetworkGateOutcome>>? runNetwork = null)
    {
        _service = service ?? throw new ArgumentNullException(nameof(service));
        _csvService = csvService ?? new DeviceCsvService();
        _runNetwork = runNetwork ?? NetworkGate.RunAsync;
        _deviceStateService = deviceStateService ?? new DeviceStateService();
        _deviceIdentityService = deviceIdentityService ?? new DeviceIdentityService();
        _deviceTimelineService = deviceTimelineService ?? new DeviceTimelineService();
        _commandIndexService = commandIndexService ?? new CommandIndexService();
        _config = configProvider ?? throw new ArgumentNullException(nameof(configProvider));
        _lifetime = lifetimeToken;

        ScanCommand = new AsyncCommand(ScanAsync, () => IsIdle, label: "扫描设备");
        StopScanCommand = new AsyncCommand(async () => { _scanCts?.Cancel(); await Task.CompletedTask; }, () => IsScanning);
        LoadPinsCommand = new AsyncCommand(LoadPinsAsync, () => IsIdle);
        DeviceActionCommand = new AsyncCommand(parameter =>
        {
            var row = (LanDevice)parameter!;
            return ExecuteActionAsync(new(row.Blocked ? DeviceActionKind.Unblock : DeviceActionKind.Block, row));
        }, parameter => parameter is LanDevice row && CanActOn(row));
        UnblockAllCommand = new AsyncCommand(() => ExecuteActionAsync(new(DeviceActionKind.UnblockAll, null)), () => IsIdle);
        ExportCsvCommand = new AsyncCommand(ExportCsvAsync, () => IsIdle && Devices.Count > 0);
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
                NotifyCommands();
            }
        }
    }

    private bool _working;
    private bool Working
    {
        get => _working;
        set { if (SetProperty(ref _working, value)) NotifyCommands(); }
    }
    public bool IsIdle => !IsScanning && !Working && !_lifetime.IsCancellationRequested;
    private void NotifyCommands()
    {
        OnPropertyChanged(nameof(IsIdle));
        OnPropertyChanged(nameof(IsEmpty));
        ScanCommand.RaiseCanExecuteChanged();
        StopScanCommand.RaiseCanExecuteChanged();
        LoadPinsCommand.RaiseCanExecuteChanged();
        DeviceActionCommand.RaiseCanExecuteChanged();
        UnblockAllCommand.RaiseCanExecuteChanged();
        ExportCsvCommand.RaiseCanExecuteChanged();
    }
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

    public AsyncCommand ScanCommand { get; }
    public AsyncCommand StopScanCommand { get; }
    public AsyncCommand LoadPinsCommand { get; }

    public AsyncCommand DeviceActionCommand { get; }
    public AsyncCommand UnblockAllCommand { get; }
    public AsyncCommand ExportCsvCommand { get; }

    public void CancelScan() => _scanCts?.Cancel();

    public async Task RefreshAsync()
    {
        if (!IsIdle) return;
        await ScanAsync();
        if (IsIdle) await LoadPinsAsync();
    }

    private const string DefaultActionsHint = "按 MAC 管理设备，拉黑后设备将无法上网。";
    private string _actionsHint = DefaultActionsHint;
    public string ActionsHint { get => _actionsHint; private set => SetProperty(ref _actionsHint, value); }
    private bool _exportError;
    private string? _blockListWarning;
    public string? BlockListWarning { get => _blockListWarning; private set => SetProperty(ref _blockListWarning, value); }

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

    private bool CanActOn(LanDevice row) => IsIdle && !IsStale && BlockListWarning is null
        && Devices.Contains(row) && row.Conn != "本机" && row.Rtt != "本机"
        && !row.Conn.StartsWith("网关", StringComparison.Ordinal)
        && DeviceAddressRules.TryNormalizeMac(row.Mac, out _);

    public async Task<Result<string>> ExecuteActionAsync(DeviceActionRequest request, CancellationToken cancellationToken = default)
    {
        using var linked = CancellationTokenSource.CreateLinkedTokenSource(_lifetime, cancellationToken);
        var ct = linked.Token;
        ct.ThrowIfCancellationRequested();
        var all = request.Kind == DeviceActionKind.UnblockAll;
        var row = request.Device;
        var mac = "";
        if (!IsIdle || (!all && (row is null || !CanActOn(row)
            || request.Kind != (row.Blocked ? DeviceActionKind.Unblock : DeviceActionKind.Block)
            || !DeviceAddressRules.TryNormalizeMac(row.Mac, out mac))))
            return Result<string>.Failure("未执行设备操作", "设备或操作状态不可用", "刷新设备列表后重试");

        var block = request.Kind == DeviceActionKind.Block;
        var title = all ? "全部解除" : block ? "拉黑设备" : "解除拉黑";
        var impact = all ? "将解除软路由上全部设备的拉黑，包括未显示的离线设备。"
            : $"设备：{row!.Ip}（MAC：{mac}）\n" + (block ? "拉黑后该设备将无法上网。" : "将允许该设备重新访问网络。");
        Working = true;
        try
        {
            if (ConfirmAction?.Invoke(title, impact) != true)
                return Result<string>.Failure("已取消", "未确认操作", "未更改设备");
            ct.ThrowIfCancellationRequested();
            ActionsHint = $"正在执行：{title}…";
            Result<string>? result = null;
            var outcome = await _runNetwork(title, async token =>
            {
                result = await Task.Run(() =>
                {
                    var config = _config();
                    token.ThrowIfCancellationRequested();
                    return all ? _service.UnblockAllAsync(config, token)
                        : block ? _service.BlockAsync(mac, config, token) : _service.UnblockAsync(mac, config, token);
                }, token);
                return (result.IsSuccess, result.IsSuccess ? title + "成功" : result.DiagnosticText);
            }, ct);
            if (!outcome.Ok || result is null)
            {
                var failure = result ?? Result<string>.Failure(title + "未完成", outcome.Detail, "请检查设备状态后重试");
                ActionsHint = failure.Reason;
                ShowError(failure.Reason, failure.PossibleCause, failure.Solution, markStale: outcome.Ran);
                return failure;
            }

            IsStale = Devices.Count > 0;
            ActionsHint = title + "成功，正在刷新设备列表…";
            var refreshed = await ScanAsync();
            ActionsHint = title + (!refreshed || BlockListWarning is not null ? "成功，请重新扫描以核实状态。" : "成功，设备列表已刷新。");
            return result;
        }
        finally { Working = false; }
    }

    public async Task ExportCsvAsync()
    {
        if (!IsIdle || Devices.Count == 0) return;
        Working = true;
        ActionsHint = "正在导出设备列表…";
        try
        {
            var rows = Devices.ToArray();
            var result = await Task.Run(() => _csvService.ExportAsync(rows, _lifetime), _lifetime);
            ActionsHint = result.IsSuccess ? "已导出：" + result.Value : "设备列表导出失败";
            if (!result.IsSuccess)
            {
                ShowError(result.Reason, result.PossibleCause, result.Solution, markStale: false);
                _exportError = true;
            }
            else if (_exportError) HasError = false;
        }
        catch (OperationCanceledException) { ActionsHint = "已取消导出"; }
        finally { Working = false; }
    }

    private async Task<bool> ScanAsync()
    {
        if (IsScanning) return false;
        IsScanning = true;
        if (!Working) ActionsHint = DefaultActionsHint;
        HasError = false;
        StatusText = "扫描中…";
        _scanCts = CancellationTokenSource.CreateLinkedTokenSource(_lifetime);
        try
        {
            var cancellationToken = _scanCts.Token;
            var config = await Task.Run(_config, cancellationToken);
            var uiContext = SynchronizationContext.Current;
            var cidr = ScanCidr;
            var result = await Task.Run(
                () => _service.ScanAsync(cidr, config, deep: false,
                    progress: msg =>
                    {
                        if (uiContext is null) StatusText = msg;
                        else uiContext.Post(_ =>
                        {
                            if (_scanCts?.Token == cancellationToken) StatusText = msg;
                        }, null);
                    }, cancellationToken),
                cancellationToken);
            if (result.IsSuccess && result.Value is not null)
            {
                cancellationToken.ThrowIfCancellationRequested();
                var devices = result.Value.Devices;
                foreach (var device in devices)
                {
                    device.BlockStateKnown = result.Value.BlockListWarning is null;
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
                        device.Conn == "本机" || device.Rtt == "本机",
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

                cancellationToken.ThrowIfCancellationRequested();
                Devices.Clear();
                foreach (var d in devices) Devices.Add(d);
                IsStale = false;
                BlockListWarning = result.Value.BlockListWarning;
                OnPropertyChanged(nameof(DeviceCount));
                OnPropertyChanged(nameof(OnlineCount));
                OnPropertyChanged(nameof(IsEmpty));
                StatusText = "扫描：成功";
                if (result.Value.NetworkMismatch)
                    StatusText += "（网段与本机网卡不一致，见提示）";
                return true;
            }
            else
            {
                StatusText = "扫描：失败";
                ShowError(result.Reason, result.PossibleCause, result.Solution);
            }
        }
        catch (OperationCanceledException) { StatusText = "扫描：已取消"; }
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
        return false;
    }

    private async Task LoadPinsAsync()
    {
        if (!IsIdle) return;
        Working = true;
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
        finally { Working = false; }
    }

    private void ShowError(string reason, string possibleCause, string solution, bool markStale = true)
    {
        _exportError = false;
        HasError = true;
        if (markStale) IsStale = Devices.Count > 0;
        ErrorReason = string.IsNullOrWhiteSpace(reason) ? "操作失败" : reason;
        ErrorPossibleCause = string.IsNullOrWhiteSpace(possibleCause) ? "未知" : possibleCause;
        ErrorSolution = string.IsNullOrWhiteSpace(solution) ? "请重试" : solution;
        OnPropertyChanged(nameof(IsEmpty));
    }
}
