using System.Windows.Input;
using NetPanel.Models;
using NetPanel.Services;

namespace NetPanel.ViewModels;

public sealed class CampusViewModel : ViewModelBase
{
    private readonly ICampusService _service;
    private readonly CancellationToken _lifetime;
    private readonly Func<Task<bool>> _confirmLogout;
    private readonly Func<Task<bool>> _confirmLogin;
    private readonly Func<string, Func<CancellationToken, Task<(bool Ok, string Detail)>>, CancellationToken, Task<NetworkGateOutcome>> _runNetwork;
    private CancellationTokenSource? _pageCts;
    private CancellationTokenSource? _statusCts;
    private CancellationTokenSource? _operationCts;
    private bool _credentialsLoaded;
    private bool _hasStatusSnapshot;
    private bool _isLoading;
    private bool _isFirstLoad = true;
    private bool _isStale;
    private bool _hasError;
    private string _username = "";
    private string _password = "";
    private string _networkInterface = "";
    private int _providerIndex;
    private string _customUserType = "";
    private string _statusTitle = "正在读取校园网状态";
    private string _statusDetails = "";
    private string _statusUpdatedAt = "";
    private string _operationText = "";
    private string _errorReason = "";
    private string _errorCause = "";
    private string _errorSolution = "";

    public CampusViewModel(
        ICampusService service,
        CancellationToken lifetime,
        Func<Task<bool>> confirmLogout,
        Func<string, Func<CancellationToken, Task<(bool Ok, string Detail)>>, CancellationToken, Task<NetworkGateOutcome>> runNetwork,
        Func<Task<bool>>? confirmLogin = null)
    {
        _service = ResolveService(service ?? throw new ArgumentNullException(nameof(service)));
        _lifetime = lifetime;
        _confirmLogout = confirmLogout ?? throw new ArgumentNullException(nameof(confirmLogout));
        _confirmLogin = confirmLogin ?? (() => Task.FromResult(false));
        _runNetwork = runNetwork ?? throw new ArgumentNullException(nameof(runNetwork));

        LoginCommand = new AsyncCommand(LoginAsync, () => !IsLoading, label: "校园网登录");
        LogoutCommand = new AsyncCommand(LogoutAsync, () => !IsLoading, label: "校园网注销");
        RefreshStatusCommand = new AsyncCommand(RefreshStatusAsync, () => !IsLoading, label: "查询校园网状态");
    }

    private static ICampusService ResolveService(ICampusService service)
    {
#if DEBUG
        if (service is CampusService) return new DesignTimeCampusService();
#endif
        return service;
    }

    public IReadOnlyList<string> Providers { get; } =
        new[] { "中国联通", "中国移动", "中国电信", "校园网", "自定义" };

    public ICommand LoginCommand { get; }
    public ICommand LogoutCommand { get; }
    public ICommand RefreshStatusCommand { get; }

    /// <summary>Uses a local design-time service in Debug and the real campus service in Release.</summary>
    public CampusViewModel(CancellationToken lifetime, Func<Task<bool>> confirmLogout)
#if DEBUG
        : this(new DesignTimeCampusService(), lifetime, confirmLogout, NetworkGate.RunAsync)
#else
        : this(new CampusService(), lifetime, confirmLogout, NetworkGate.RunAsync)
#endif
    {
    }

    public bool IsLoading
    {
        get => _isLoading;
        private set
        {
            if (!SetProperty(ref _isLoading, value)) return;
            OnPropertyChanged(nameof(CanEdit));
            RaiseCommands();
        }
    }

    public bool CanEdit => !IsLoading;
    public bool IsFirstLoad { get => _isFirstLoad; private set => SetProperty(ref _isFirstLoad, value); }
    public bool IsStale { get => _isStale; private set => SetProperty(ref _isStale, value); }
    public bool HasError { get => _hasError; private set => SetProperty(ref _hasError, value); }
    public bool IsCustomProvider => ProviderIndex == 4;

    public string Username { get => _username; set => SetProperty(ref _username, value); }

    // PasswordBox updates this value in memory. It is only persisted through CampusLogin's DPAPI-backed method.
    public string Password { get => _password; set => _password = value; }

    public int ProviderIndex
    {
        get => _providerIndex;
        set
        {
            if (!SetProperty(ref _providerIndex, value)) return;
            OnPropertyChanged(nameof(IsCustomProvider));
        }
    }

    public string CustomUserType { get => _customUserType; set => SetProperty(ref _customUserType, value); }
    public string StatusTitle { get => _statusTitle; private set => SetProperty(ref _statusTitle, value); }
    public string StatusDetails { get => _statusDetails; private set => SetProperty(ref _statusDetails, value); }
    public string StatusUpdatedAt { get => _statusUpdatedAt; private set => SetProperty(ref _statusUpdatedAt, value); }
    public string OperationText { get => _operationText; private set => SetProperty(ref _operationText, value); }
    public string ErrorReason { get => _errorReason; private set => SetProperty(ref _errorReason, value); }
    public string ErrorCause { get => _errorCause; private set => SetProperty(ref _errorCause, value); }
    public string ErrorSolution { get => _errorSolution; private set => SetProperty(ref _errorSolution, value); }

    public async Task InitializeAsync()
    {
        if (IsLoading) return;

        _pageCts?.Dispose();
        _pageCts = CancellationTokenSource.CreateLinkedTokenSource(_lifetime);

        if (!_credentialsLoaded)
        {
            IsLoading = true;
            try
            {
                var result = await _service.ReadCredentialsAsync(_pageCts.Token);
                if (!result.IsSuccess || result.Value is null)
                {
                    ShowServiceError("读取校园网账号失败", result.DiagnosticText, "重新填写账号和密码后重试。");
                    _credentialsLoaded = true;
                    return;
                }

                var credentials = result.Value;
                Username = credentials.Username;
                Password = credentials.Password;
                _networkInterface = credentials.Interface;
                var userType = credentials.UserType;
                ProviderIndex = userType switch
                {
                    "unicom" => 0,
                    "cmcc" => 1,
                    "telecom" => 2,
                    "" => 3,
                    _ => 4,
                };
                if (ProviderIndex == 4) CustomUserType = userType;
                _credentialsLoaded = true;
            }
            catch (OperationCanceledException) { return; }
            catch (Exception ex)
            {
                ShowError("读取校园网账号失败", ex.GetType().Name, "检查本机账号数据后重试，或重新填写账号和密码。");
                _credentialsLoaded = true;
            }
            finally { IsLoading = false; }
        }

        await RefreshStatusAsync();
    }

    public async Task RefreshStatusAsync()
    {
        if (IsLoading) return;

        IsLoading = true;
        IsStale = _hasStatusSnapshot;
        OperationText = "正在查询状态…";
        _statusCts?.Dispose();
        _statusCts = CancellationTokenSource.CreateLinkedTokenSource(_pageCts?.Token ?? _lifetime);
        try { await ReadStatusAsync(_statusCts.Token); }
        finally
        {
            if (OperationText == "正在查询状态…")
                OperationText = HasError ? "查询遇到问题" : "状态已更新";
            IsLoading = false;
            _statusCts.Dispose();
            _statusCts = null;
        }
    }

    public void CancelPendingWork()
    {
        _pageCts?.Cancel();
        _statusCts?.Cancel();
        _operationCts?.Cancel();
    }

    private async Task LoginAsync()
    {
        var username = (Username ?? "").Trim();
        var password = Password ?? "";
        if (username.Length == 0)
        {
            ShowError("登录未开始", "账号尚未填写。", "填写校园网账号后重试。");
            return;
        }
        if (password.Length == 0)
        {
            ShowError("登录未开始", "密码尚未填写。", "填写密码后重试。");
            return;
        }
        if (!await _confirmLogin())
        {
            OperationText = "登录已取消";
            return;
        }

        IsLoading = true;
        IsStale = _hasStatusSnapshot;
        OperationText = "正在登录…";
        _operationCts?.Dispose();
        _operationCts = CancellationTokenSource.CreateLinkedTokenSource(_pageCts?.Token ?? _lifetime);
        try
        {
            var provider = GetUserType();
            var outcome = await _runNetwork("校园网登录", async cancellationToken =>
            {
                var result = await _service.LoginAsync(
                    username,
                    password,
                    _networkInterface,
                    provider,
                    cancellationToken);
                return (result.IsSuccess, result.Value ?? result.DiagnosticText);
            }, _operationCts.Token);

            if (!outcome.Ran || !outcome.Ok)
            {
                OperationText = "登录未完成";
                ShowServiceError("校园网登录失败", HidePassword(outcome.Detail), "检查账号、运营商和校园网连接后重试。");
                return;
            }

            OperationText = "登录完成";
            ClearError();
            await ReadStatusAsync(_operationCts.Token);
        }
        catch (Exception ex)
        {
            OperationText = "登录未完成";
            ShowError("校园网登录失败", ex.GetType().Name, "检查校园网连接后重试。");
        }
        finally
        {
            IsLoading = false;
            _operationCts.Dispose();
            _operationCts = null;
        }
    }

    private async Task LogoutAsync()
    {
        try
        {
            if (!await _confirmLogout()) return;
        }
        catch (Exception ex)
        {
            ShowError("注销未开始", ex.GetType().Name, "关闭确认窗口后重试。");
            return;
        }

        IsLoading = true;
        IsStale = _hasStatusSnapshot;
        OperationText = "正在注销…";
        _operationCts?.Dispose();
        _operationCts = CancellationTokenSource.CreateLinkedTokenSource(_pageCts?.Token ?? _lifetime);
        try
        {
            var username = Username.Trim();
            var outcome = await _runNetwork("校园网注销", async cancellationToken =>
            {
                var result = await _service.LogoutAsync(username, cancellationToken);
                return (result.IsSuccess, result.Value ?? result.DiagnosticText);
            }, _operationCts.Token);

            if (!outcome.Ran || !outcome.Ok)
            {
                OperationText = "注销未完成";
                ShowServiceError("校园网注销失败", outcome.Detail, "检查校园网连接后重试。");
                return;
            }

            OperationText = "注销完成";
            ClearError();
            await ReadStatusAsync(_operationCts.Token);
        }
        catch (Exception ex)
        {
            OperationText = "注销未完成";
            ShowError("校园网注销失败", ex.GetType().Name, "检查校园网连接后重试。");
        }
        finally
        {
            IsLoading = false;
            _operationCts.Dispose();
            _operationCts = null;
        }
    }

    private async Task ReadStatusAsync(CancellationToken cancellationToken)
    {
        try
        {
            var result = await _service.QueryStatusAsync(cancellationToken);
            if (!result.IsSuccess || result.Value is null)
            {
                ApplyStatus($"发生了什么：{result.Reason}\n可能原因：{result.PossibleCause}\n怎么解决：{result.Solution}");
                return;
            }
            ApplyStatus(HidePassword(result.Value));
        }
        catch (OperationCanceledException)
        {
            IsFirstLoad = false;
            if (OperationText == "正在查询状态…") OperationText = "查询已取消";
        }
        catch (Exception ex)
        {
            IsFirstLoad = false;
            IsStale = _hasStatusSnapshot;
            if (!_hasStatusSnapshot) StatusTitle = "状态不可用";
            ShowError("查询校园网状态失败", ex.GetType().Name, "检查软路由连接后重试。");
            if (OperationText == "正在查询状态…") OperationText = "查询遇到问题";
        }
    }

    private void ApplyStatus(string status)
    {
        IsFirstLoad = false;
        if (TryReadError(status, out var reason, out var cause, out var solution))
        {
            SetError(reason, cause, solution);
            var needsAuthentication = status.Contains("门户响应", StringComparison.Ordinal)
                || status.Contains("门户重定向", StringComparison.Ordinal);
            if (needsAuthentication)
            {
                StatusTitle = "待认证";
                StatusDetails = reason;
                StatusUpdatedAt = DateTime.Now.ToString("HH:mm:ss");
                _hasStatusSnapshot = true;
                IsStale = false;
            }
            else
            {
                if (!_hasStatusSnapshot)
                {
                    StatusTitle = "状态不可用";
                    StatusDetails = reason;
                }
                IsStale = _hasStatusSnapshot;
            }
            return;
        }

        StatusTitle = "已联网";
        StatusDetails = status;
        StatusUpdatedAt = DateTime.Now.ToString("HH:mm:ss");
        _hasStatusSnapshot = true;
        IsStale = false;
        ClearError();
    }

    private string GetUserType() => ProviderIndex switch
    {
        0 => "unicom",
        1 => "cmcc",
        2 => "telecom",
        3 => "",
        _ => (CustomUserType ?? "").Trim().ToLowerInvariant(),
    };

    private string HidePassword(string value) => string.IsNullOrEmpty(Password)
        ? value
        : value.Replace(Password, "[已隐藏]", StringComparison.Ordinal);

    private void ShowServiceError(string title, string detail, string solution)
    {
        detail = HidePassword(detail);
        if (TryReadError(detail, out var reason, out var cause, out var nextStep))
            SetError(reason, cause, nextStep);
        else
            ShowError(title, detail, solution);
    }

    private void ShowError(string reason, string cause, string solution)
    {
        HasError = true;
        ErrorReason = "发生了什么：" + reason;
        ErrorCause = "可能原因：" + HidePassword(cause);
        ErrorSolution = "怎么解决：" + HidePassword(solution);
    }

    private void SetError(string reason, string cause, string solution)
    {
        HasError = true;
        ErrorReason = "发生了什么：" + HidePassword(reason);
        ErrorCause = "可能原因：" + HidePassword(cause);
        ErrorSolution = "怎么解决：" + HidePassword(solution);
    }

    private void ClearError()
    {
        HasError = false;
        ErrorReason = "";
        ErrorCause = "";
        ErrorSolution = "";
    }

    private static bool TryReadError(string value, out string reason, out string cause, out string solution)
    {
        reason = ReadPart(value, "发生了什么：");
        cause = ReadPart(value, "可能原因：");
        solution = ReadPart(value, "怎么解决：");
        return reason.Length > 0 && cause.Length > 0 && solution.Length > 0;
    }

    private static string ReadPart(string value, string label)
    {
        var start = value.IndexOf(label, StringComparison.Ordinal);
        if (start < 0) return "";
        start += label.Length;
        var end = value.IndexOf('\n', start);
        return value[start..(end < 0 ? value.Length : end)].Trim();
    }

    private void RaiseCommands()
    {
        (LoginCommand as AsyncCommand)?.RaiseCanExecuteChanged();
        (LogoutCommand as AsyncCommand)?.RaiseCanExecuteChanged();
        (RefreshStatusCommand as AsyncCommand)?.RaiseCanExecuteChanged();
    }
}

#if DEBUG
/// <summary>Provides stable preview values without reading credentials or contacting the campus network.</summary>
internal sealed class DesignTimeCampusService : ICampusService
{
    public Task<Result<CampusCredentials>> ReadCredentialsAsync(CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        return Task.FromResult(Result<CampusCredentials>.Success(
            new CampusCredentials("演示账号", "", "", "unicom")));
    }

    public Task<Result<string>> LoginAsync(
        string username,
        string password,
        string networkInterface,
        string userType,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        return Task.FromResult(Result<string>.Success("登录成功（Debug 示例，不发送网络请求）"));
    }

    public Task<Result<string>> LogoutAsync(string username, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        return Task.FromResult(Result<string>.Success("已注销（Debug 示例，不发送网络请求）"));
    }

    public Task<Result<string>> QueryStatusAsync(CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        return Task.FromResult(Result<string>.Success("校园网已认证，网络连接正常（Debug 示例状态）"));
    }
}
#endif
