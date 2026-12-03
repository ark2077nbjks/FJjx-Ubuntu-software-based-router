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
/// 设备页 ViewModel（F5）。第一期只用现有 IDeviceService（ScanAsync / LoadPinsAsync）：
/// 扫描 + 列表 + 静态租约展示。拉黑/解除/固定IP/租约/唤醒/下行限速等动作，
/// 等 GPT代码 把对应接口落到 IDeviceService 后再接（不在 VM 里直接调 LanScan/RouterCtl）。
/// 不写死网段：默认网段接口 LoadDefaultScanCidrsAsync 未就绪前，由宿主传入 ScanCidr；空则走 Service 的失败三段式。
/// </summary>
public sealed class DeviceViewModel : ViewModelBase
{
    private readonly IDeviceService _service;
    private readonly Func<RemoteConfig> _config;
    private readonly CancellationToken _lifetime;
    private CancellationTokenSource? _scanCts;

    public DeviceViewModel(IDeviceService service, Func<RemoteConfig> configProvider, CancellationToken lifetimeToken = default)
    {
        _service = service ?? throw new ArgumentNullException(nameof(service));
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
                StatusText = "待扫描";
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

    private string _statusText = "尚未扫描";
    public string StatusText { get => _statusText; private set => SetProperty(ref _statusText, value); }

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
        "设备动作（拉黑/解除、固定 IP、限速、唤醒、改名）等后端 B4 接口；当前版本设备页只读。";

    public void SetDetectedScanCidr(string? cidr)
    {
        ScanCidr = cidr ?? "";
        if (string.IsNullOrWhiteSpace(ScanCidr))
            ShowError("未检测到本机网段", "当前网卡没有可用的 IPv4 网段", "连接到网络后重试，或手动输入本机网段");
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
                Devices.Clear();
                foreach (var d in result.Value.Devices) Devices.Add(d);
                IsStale = false;
                OnPropertyChanged(nameof(DeviceCount));
                OnPropertyChanged(nameof(OnlineCount));
                OnPropertyChanged(nameof(IsEmpty));
                StatusText = $"已发现 {Devices.Count} 台";
                if (result.Value.NetworkMismatch)
                    StatusText += "（网段与本机网卡不一致，见提示）";
            }
            else
            {
                ShowError(result.Reason, result.PossibleCause, result.Solution);
            }
        }
        catch (OperationCanceledException) { StatusText = "扫描已停止"; }
        catch (Exception ex)
        {
            AppPaths.Log("[设备] 扫描异常: " + ex.GetType().Name + ": " + ex.Message);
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
            }
            else
            {
                ShowError(result.Reason, result.PossibleCause, result.Solution);
            }
        }
        catch (OperationCanceledException) { }
        catch (Exception ex)
        {
            AppPaths.Log("[设备] 固定租约读取异常: " + ex.GetType().Name + ": " + ex.Message);
            ShowError("读取固定租约异常", "读取过程中出现未预期错误", "请重试");
        }
    }

    private void ShowError(string reason, string possibleCause, string solution)
    {
        HasError = true;
        IsStale = Devices.Count > 0;
        ErrorReason = string.IsNullOrWhiteSpace(reason) ? "操作失败" : reason;
        ErrorPossibleCause = string.IsNullOrWhiteSpace(possibleCause) ? "未知" : possibleCause;
        ErrorSolution = string.IsNullOrWhiteSpace(solution) ? "请重试" : solution;
        StatusText = "失败";
        OnPropertyChanged(nameof(IsEmpty));
    }
}
