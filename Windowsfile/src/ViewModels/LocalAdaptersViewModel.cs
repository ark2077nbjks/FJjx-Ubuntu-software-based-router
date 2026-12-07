using System.Collections.ObjectModel;
using System.Net;
using System.Net.Sockets;
using System.Windows.Input;
using NetPanel.Models;
using NetPanel.Services;

namespace NetPanel.ViewModels;

public sealed class LocalAdaptersViewModel : ViewModelBase
{
    private readonly ILocalAdapterService _service;
    private readonly CancellationToken _lifetime;
    private readonly Func<LocalAdapterInfo, bool, CancellationToken, Task<bool>> _confirm;
    private readonly Func<string, Func<CancellationToken, Task<(bool Ok, string Detail)>>, CancellationToken, Task<NetworkGateOutcome>> _runNetwork;
    private CancellationTokenSource? _refreshCts;
    private bool _isRefreshing;
    private bool _isToggling;
    private bool _hasError;
    private bool _hasLoaded;
    private bool _showSystemAdapters;
    private string _statusText = "尚未读取";
    private string _errorReason = "";
    private string _errorCause = "";
    private string _errorSolution = "";

    public LocalAdaptersViewModel(
        ILocalAdapterService service,
        CancellationToken lifetime,
        Func<LocalAdapterInfo, bool, CancellationToken, Task<bool>> confirm,
        Func<string, Func<CancellationToken, Task<(bool Ok, string Detail)>>, CancellationToken, Task<NetworkGateOutcome>> runNetwork)
    {
        _service = service ?? throw new ArgumentNullException(nameof(service));
        _lifetime = lifetime;
        _confirm = confirm ?? throw new ArgumentNullException(nameof(confirm));
        _runNetwork = runNetwork ?? throw new ArgumentNullException(nameof(runNetwork));
        RefreshCommand = new AsyncCommand(RefreshAsync, () => !IsBusy);
    }

    public ObservableCollection<LocalAdapterInfo> Adapters { get; } = new();
    public ObservableCollection<LocalAdapterInfo> VisibleAdapters { get; } = new();
    public ICommand RefreshCommand { get; }

    public bool ShowSystemAdapters
    {
        get => _showSystemAdapters;
        set
        {
            if (SetProperty(ref _showSystemAdapters, value)) UpdateVisibleAdapters();
        }
    }

    public int SystemAdapterCount => Adapters.Count(IsSystemAdapter);
    public bool HasSystemAdapters => SystemAdapterCount > 0;
    public string SystemAdaptersText => $"{(ShowSystemAdapters ? "已显示" : "已隐藏")} {SystemAdapterCount} 块";

    public bool IsRefreshing
    {
        get => _isRefreshing;
        private set
        {
            if (SetProperty(ref _isRefreshing, value))
            {
                OnPropertyChanged(nameof(IsBusy));
                OnPropertyChanged(nameof(CanToggle));
                OnPropertyChanged(nameof(IsEmpty));
                OnPropertyChanged(nameof(IsInitialLoading));
                (RefreshCommand as AsyncCommand)?.RaiseCanExecuteChanged();
            }
        }
    }

    public bool IsToggling
    {
        get => _isToggling;
        private set
        {
            if (SetProperty(ref _isToggling, value))
            {
                OnPropertyChanged(nameof(IsBusy));
                OnPropertyChanged(nameof(CanToggle));
                (RefreshCommand as AsyncCommand)?.RaiseCanExecuteChanged();
            }
        }
    }

    public bool IsBusy => IsRefreshing || IsToggling;
    public bool CanToggle => !IsBusy;
    public bool HasError
    {
        get => _hasError;
        private set
        {
            if (SetProperty(ref _hasError, value)) OnPropertyChanged(nameof(IsEmpty));
        }
    }
    public bool HasAdapters => Adapters.Count > 0;
    public bool IsEmpty => _hasLoaded && !IsRefreshing && Adapters.Count == 0;
    public bool IsInitialLoading => IsRefreshing && Adapters.Count == 0;
    public string StatusText { get => _statusText; private set => SetProperty(ref _statusText, value); }
    public string ErrorReason { get => _errorReason; private set => SetProperty(ref _errorReason, value); }
    public string ErrorCause { get => _errorCause; private set => SetProperty(ref _errorCause, value); }
    public string ErrorSolution { get => _errorSolution; private set => SetProperty(ref _errorSolution, value); }

    public void CancelRefresh() => _refreshCts?.Cancel();

    public async Task RefreshAsync()
    {
        if (IsBusy) return;
        await RefreshCoreAsync();
    }

    public async Task ToggleAdapterAsync(LocalAdapterInfo adapter, bool enable)
    {
        if (adapter is null) throw new ArgumentNullException(nameof(adapter));
        if (IsBusy || (enable ? !adapter.CanEnable : !adapter.CanDisable)) return;

        IsToggling = true;
        HasError = false;
        try
        {
            if (!await _confirm(adapter, enable, _lifetime))
            {
                StatusText = $"已取消{(enable ? "启用" : "禁用")} {adapter.Name}";
                return;
            }

            var action = enable ? "启用" : "禁用";
            var serviceResult = (Result<string>?)null;
            var outcome = await _runNetwork($"{action}网卡 {adapter.Name}", async cancellationToken =>
            {
                serviceResult = await _service.SetEnabledAsync(adapter.Name, enable, cancellationToken);
                return (
                    serviceResult.IsSuccess,
                    serviceResult.IsSuccess ? serviceResult.Value ?? "操作完成" : serviceResult.DiagnosticText);
            }, _lifetime);

            if (!outcome.Ran)
            {
                ShowError("网卡操作未执行", outcome.Detail, "等待当前网络操作完成后重试");
                return;
            }
            if (!outcome.Ok)
            {
                ShowError(
                    serviceResult?.Reason ?? "网卡操作失败",
                    serviceResult?.PossibleCause ?? outcome.Detail,
                    serviceResult?.Solution ?? "请检查权限、设备状态和系统日志后重试");
                return;
            }

            await RefreshCoreAsync();
            if (!HasError) StatusText = $"已{action} {adapter.Name}";
        }
        catch (OperationCanceledException)
        {
            StatusText = "网卡操作已取消";
        }
        catch (Exception ex)
        {
            ShowError("网卡操作异常", $"{ex.GetType().Name}: {ex.Message}", "请检查权限和设备状态后重试");
        }
        finally
        {
            IsToggling = false;
        }
    }

    private async Task RefreshCoreAsync()
    {
        IsRefreshing = true;
        HasError = false;
        _refreshCts?.Dispose();
        _refreshCts = CancellationTokenSource.CreateLinkedTokenSource(_lifetime);
        StatusText = Adapters.Count > 0 ? "更新中…" : "读取中…";
        try
        {
            var result = await _service.CollectAsync(_refreshCts.Token);
            if (!result.IsSuccess || result.Value is null)
            {
                _hasLoaded = true;
                OnPropertyChanged(nameof(IsEmpty));
                ShowError(result.Reason, result.PossibleCause, result.Solution);
                return;
            }

            Adapters.Clear();
            foreach (var adapter in result.Value) Adapters.Add(adapter);
            UpdateVisibleAdapters();
            _hasLoaded = true;
            OnPropertyChanged(nameof(HasAdapters));
            OnPropertyChanged(nameof(IsEmpty));
            OnPropertyChanged(nameof(IsInitialLoading));
            StatusText = Adapters.Count == 0 ? "未发现本机网卡" : $"已发现 {Adapters.Count} 块网卡";
        }
        catch (OperationCanceledException)
        {
            _hasLoaded = true;
            OnPropertyChanged(nameof(IsEmpty));
            StatusText = "读取已取消";
        }
        catch (Exception ex)
        {
            _hasLoaded = true;
            OnPropertyChanged(nameof(IsEmpty));
            ShowError("读取本机网卡失败", $"{ex.GetType().Name}: {ex.Message}", "检查系统权限后重试");
        }
        finally
        {
            IsRefreshing = false;
            _refreshCts?.Dispose();
            _refreshCts = null;
        }
    }

    private void UpdateVisibleAdapters()
    {
        VisibleAdapters.Clear();
        foreach (var adapter in Adapters
            .Where(adapter => ShowSystemAdapters || !IsSystemAdapter(adapter))
            .OrderBy(adapter => adapter.Kind == "物理" ? 0 : 1))
            VisibleAdapters.Add(adapter);

        OnPropertyChanged(nameof(SystemAdapterCount));
        OnPropertyChanged(nameof(HasSystemAdapters));
        OnPropertyChanged(nameof(SystemAdaptersText));
    }

    private static bool IsSystemAdapter(LocalAdapterInfo adapter)
    {
        var isWifiDirect = adapter.Name.Contains("Microsoft Wi-Fi Direct Virtual Adapter", StringComparison.OrdinalIgnoreCase) ||
            adapter.Description.Contains("Microsoft Wi-Fi Direct Virtual Adapter", StringComparison.OrdinalIgnoreCase);
        if (isWifiDirect) return true;

        if (!adapter.Name.Contains("本地连接*", StringComparison.OrdinalIgnoreCase)) return false;

        var hasIpv4 = adapter.Ip.Split(new[] { ',', ';', ' ', '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries)
            .Any(value => IPAddress.TryParse(value, out var address) &&
                address.AddressFamily == AddressFamily.InterNetwork && !address.Equals(IPAddress.Any));
        return !adapter.IsConnected || !hasIpv4;
    }

    private void ShowError(string reason, string cause, string solution)
    {
        HasError = true;
        ErrorReason = string.IsNullOrWhiteSpace(reason) ? "网卡操作失败" : reason;
        ErrorCause = string.IsNullOrWhiteSpace(cause) ? "未知原因" : cause;
        ErrorSolution = string.IsNullOrWhiteSpace(solution) ? "请重试" : solution;
        StatusText = "失败";
    }
}
