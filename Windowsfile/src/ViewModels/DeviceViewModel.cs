using System.Collections.ObjectModel;
using System.Windows.Input;
using NetPanel.Models;
using NetPanel.Services;

namespace NetPanel.ViewModels;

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
    public string ScanCidr { get => _scanCidr; set => SetProperty(ref _scanCidr, value); }

    private bool _isScanning;
    public bool IsScanning
    {
        get => _isScanning;
        private set
        {
            if (SetProperty(ref _isScanning, value))
            {
                OnPropertyChanged(nameof(IsIdle));
                (StopScanCommand as AsyncCommand)?.RaiseCanExecuteChanged();
                (ScanCommand as AsyncCommand)?.RaiseCanExecuteChanged();
            }
        }
    }
    public bool IsIdle => !IsScanning;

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

    private async Task ScanAsync()
    {
        if (IsScanning) return;
        IsScanning = true;
        HasError = false;
        StatusText = "扫描中…";
        _scanCts = CancellationTokenSource.CreateLinkedTokenSource(_lifetime);
        try
        {
            var result = await _service.ScanAsync(ScanCidr, _config(), deep: false,
                progress: msg => StatusText = msg, cancellationToken: _scanCts.Token);
            if (result.IsSuccess && result.Value is not null)
            {
                Devices.Clear();
                foreach (var d in result.Value.Devices) Devices.Add(d);
                IsStale = false;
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
            var result = await _service.LoadPinsAsync(_config(), _lifetime);
            if (result.IsSuccess && result.Value is not null)
            {
                Pins.Clear();
                foreach (var kv in result.Value) Pins.Add(new KeyValueItem { Label = kv.Key, Value = kv.Value });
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
    }
}
