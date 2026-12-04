using NetPanel.Models;

namespace NetPanel.ViewModels;

/// <summary>
/// 首次设置存储入口。生产实现负责把设置保存到本机 data 目录，并保护校园网密码。
/// </summary>
public interface IFirstRunSettingsStore
{
    Task<Result<bool>> SaveAsync(FirstRunCredentials credentials, CancellationToken cancellationToken);
}

/// <summary>首次设置表单内容。校园网密码只用于交给本机保存服务，不用于显示或日志。</summary>
public sealed class FirstRunCredentials
{
    public FirstRunCredentials(
        string routerAddress,
        string routerUsername,
        string campusUsername,
        string campusPassword)
    {
        RouterAddress = routerAddress;
        RouterUsername = routerUsername;
        CampusUsername = campusUsername;
        CampusPassword = campusPassword;
    }

    public string RouterAddress { get; }
    public string RouterUsername { get; }
    public string CampusUsername { get; }
    public string CampusPassword { get; }
}

public enum FirstRunWizardState
{
    RouterDetails,
    CampusCredentials,
    Saving,
    Completed,
}

public sealed class FirstRunViewModel : ViewModelBase
{
    private readonly IFirstRunSettingsStore _settingsStore;
    private CancellationTokenSource? _saveCancellation;
    private string _routerAddress = string.Empty;
    private string _routerUsername = string.Empty;
    private string _campusUsername = string.Empty;
    private string _campusPassword = string.Empty;
    private string _routerAddressError = string.Empty;
    private string _routerUsernameError = string.Empty;
    private string _campusUsernameError = string.Empty;
    private string _campusPasswordError = string.Empty;
    private string _errorReason = string.Empty;
    private string _errorCause = string.Empty;
    private string _errorSolution = string.Empty;
    private bool _hasError;
    private FirstRunWizardState _state = FirstRunWizardState.RouterDetails;

    public FirstRunViewModel(IFirstRunSettingsStore settingsStore)
    {
        _settingsStore = settingsStore ?? throw new ArgumentNullException(nameof(settingsStore));
        NextCommand = new AsyncCommand(AdvanceAsync, () => State == FirstRunWizardState.RouterDetails);
        BackCommand = new AsyncCommand(GoBackAsync, () => State == FirstRunWizardState.CampusCredentials);
        SaveCommand = new AsyncCommand(SaveAsync, () => State == FirstRunWizardState.CampusCredentials);
    }

#if DEBUG
    public FirstRunViewModel() : this(new DesignTimeSettingsStore())
    {
        IsDesignTimePreview = true;
        RouterAddress = "router.example";
        RouterUsername = "sample-admin";
        CampusUsername = "sample-student";
        _campusPassword = "preview-only";
    }

    public bool IsDesignTimePreview { get; }
    internal string DesignTimePassword => IsDesignTimePreview ? _campusPassword : string.Empty;
#endif

    public AsyncCommand NextCommand { get; }
    public AsyncCommand BackCommand { get; }
    public AsyncCommand SaveCommand { get; }
    public event EventHandler? PasswordResetRequested;

    public FirstRunWizardState State
    {
        get => _state;
        private set
        {
            if (!SetProperty(ref _state, value)) return;
            OnPropertyChanged(nameof(IsRouterStep));
            OnPropertyChanged(nameof(IsCampusStep));
            OnPropertyChanged(nameof(IsSaving));
            OnPropertyChanged(nameof(IsCompleted));
            OnPropertyChanged(nameof(CanEditFields));
            OnPropertyChanged(nameof(Heading));
            OnPropertyChanged(nameof(Description));
            OnPropertyChanged(nameof(ProgressText));
            NextCommand.RaiseCanExecuteChanged();
            BackCommand.RaiseCanExecuteChanged();
            SaveCommand.RaiseCanExecuteChanged();
        }
    }

    public string RouterAddress
    {
        get => _routerAddress;
        set
        {
            if (SetProperty(ref _routerAddress, value))
                ClearError();
        }
    }

    public string RouterUsername
    {
        get => _routerUsername;
        set
        {
            if (SetProperty(ref _routerUsername, value))
                ClearError();
        }
    }

    public string CampusUsername
    {
        get => _campusUsername;
        set
        {
            if (SetProperty(ref _campusUsername, value))
                ClearError();
        }
    }

    public bool IsRouterStep => State == FirstRunWizardState.RouterDetails;
    public bool IsCampusStep => State == FirstRunWizardState.CampusCredentials;
    public bool IsSaving => State == FirstRunWizardState.Saving;
    public bool IsCompleted => State == FirstRunWizardState.Completed;
    public bool CanEditFields => State is FirstRunWizardState.RouterDetails or FirstRunWizardState.CampusCredentials;

    public string Heading => State switch
    {
        FirstRunWizardState.RouterDetails => "连接软路由",
        FirstRunWizardState.CampusCredentials => "校园网账号",
        FirstRunWizardState.Saving => "正在保存设置",
        _ => "首次设置已保存",
    };

    public string Description => State switch
    {
        FirstRunWizardState.RouterDetails => "填写软路由地址和登录名。此步骤只保存信息，不会连接设备。",
        FirstRunWizardState.CampusCredentials => "填写校园网用户名和密码，完成后保存到本机。",
        FirstRunWizardState.Saving => "正在把设置保存到本机 data 文件夹。",
        _ => "设置已保存。此向导不会连接软路由或自动登录校园网。",
    };

    public string ProgressText => State switch
    {
        FirstRunWizardState.RouterDetails => "第 1 步 / 共 3 步",
        FirstRunWizardState.CampusCredentials => "第 2 步 / 共 3 步",
        FirstRunWizardState.Saving => "正在保存",
        _ => "已完成",
    };

    public string RouterAddressError
    {
        get => _routerAddressError;
        private set
        {
            if (SetProperty(ref _routerAddressError, value))
                OnPropertyChanged(nameof(HasRouterAddressError));
        }
    }

    public string RouterUsernameError
    {
        get => _routerUsernameError;
        private set
        {
            if (SetProperty(ref _routerUsernameError, value))
                OnPropertyChanged(nameof(HasRouterUsernameError));
        }
    }

    public string CampusUsernameError
    {
        get => _campusUsernameError;
        private set
        {
            if (SetProperty(ref _campusUsernameError, value))
                OnPropertyChanged(nameof(HasCampusUsernameError));
        }
    }

    public string CampusPasswordError
    {
        get => _campusPasswordError;
        private set
        {
            if (SetProperty(ref _campusPasswordError, value))
                OnPropertyChanged(nameof(HasCampusPasswordError));
        }
    }

    public bool HasRouterAddressError => RouterAddressError.Length > 0;
    public bool HasRouterUsernameError => RouterUsernameError.Length > 0;
    public bool HasCampusUsernameError => CampusUsernameError.Length > 0;
    public bool HasCampusPasswordError => CampusPasswordError.Length > 0;

    public bool HasError
    {
        get => _hasError;
        private set => SetProperty(ref _hasError, value);
    }

    public string ErrorReason
    {
        get => _errorReason;
        private set => SetProperty(ref _errorReason, value);
    }

    public string ErrorCause
    {
        get => _errorCause;
        private set => SetProperty(ref _errorCause, value);
    }

    public string ErrorSolution
    {
        get => _errorSolution;
        private set => SetProperty(ref _errorSolution, value);
    }

    public void SetCampusPassword(string password)
    {
        if (_campusPassword == password) return;
        _campusPassword = password;
        ClearError();
    }

    public void CancelPendingWork() => _saveCancellation?.Cancel();

    private Task AdvanceAsync()
    {
        ClearError();
        if (string.IsNullOrWhiteSpace(RouterAddress))
            RouterAddressError = "请填写软路由地址。";
        if (string.IsNullOrWhiteSpace(RouterUsername))
            RouterUsernameError = "请填写软路由登录名。";

        if (HasRouterAddressError || HasRouterUsernameError)
        {
            ShowRequiredFieldsError();
            return Task.CompletedTask;
        }

        State = FirstRunWizardState.CampusCredentials;
        return Task.CompletedTask;
    }

    private Task GoBackAsync()
    {
        ClearError();
        State = FirstRunWizardState.RouterDetails;
        return Task.CompletedTask;
    }

    private async Task SaveAsync()
    {
        ClearError();
        if (string.IsNullOrWhiteSpace(RouterAddress) || string.IsNullOrWhiteSpace(RouterUsername))
        {
            State = FirstRunWizardState.RouterDetails;
            if (string.IsNullOrWhiteSpace(RouterAddress))
                RouterAddressError = "请填写软路由地址。";
            if (string.IsNullOrWhiteSpace(RouterUsername))
                RouterUsernameError = "请填写软路由登录名。";
            ShowRequiredFieldsError();
            return;
        }

        if (string.IsNullOrWhiteSpace(CampusUsername) || string.IsNullOrEmpty(_campusPassword))
        {
            if (string.IsNullOrWhiteSpace(CampusUsername))
                CampusUsernameError = "请填写校园网用户名。";
            if (string.IsNullOrEmpty(_campusPassword))
                CampusPasswordError = "请填写校园网密码。";
            ShowRequiredFieldsError();
            return;
        }

        var credentials = new FirstRunCredentials(
            RouterAddress.Trim(),
            RouterUsername.Trim(),
            CampusUsername.Trim(),
            _campusPassword);
        var cancellation = new CancellationTokenSource();
        _saveCancellation = cancellation;
        State = FirstRunWizardState.Saving;

        try
        {
            var result = await _settingsStore.SaveAsync(credentials, cancellation.Token);
            if (!result.IsSuccess || result.Value is not true)
            {
                ShowSaveFailure();
                State = FirstRunWizardState.CampusCredentials;
                return;
            }

            _campusPassword = string.Empty;
            PasswordResetRequested?.Invoke(this, EventArgs.Empty);
            ClearError();
            State = FirstRunWizardState.Completed;
        }
        catch (OperationCanceledException) when (cancellation.IsCancellationRequested)
        {
            State = FirstRunWizardState.CampusCredentials;
            SetError(
                "保存已取消。",
                "本机设置尚未确认保存完成。",
                "检查当前设置后重新点击「保存并完成」。");
        }
        catch (Exception)
        {
            ShowSaveFailure();
            State = FirstRunWizardState.CampusCredentials;
        }
        finally
        {
            _saveCancellation = null;
            cancellation.Dispose();
        }
    }

    private void ShowRequiredFieldsError()
    {
        SetError(
            "必填信息尚未填写。",
            "软路由地址、软路由登录名、校园网用户名和密码均为必填项。",
            "填写所有带星号的字段后重试。");
    }

    private void ShowSaveFailure()
    {
        SetError(
            "设置未保存。",
            "本机配置服务未能确认写入 data 文件夹。",
            "检查本机 data 文件夹是否可写，再重试。");
    }

    private void SetError(string reason, string cause, string solution)
    {
        ErrorReason = "发生了什么：" + reason;
        ErrorCause = "可能原因：" + cause;
        ErrorSolution = "怎么解决：" + solution;
        HasError = true;
    }

    private void ClearError()
    {
        HasError = false;
        ErrorReason = string.Empty;
        ErrorCause = string.Empty;
        ErrorSolution = string.Empty;
        RouterAddressError = string.Empty;
        RouterUsernameError = string.Empty;
        CampusUsernameError = string.Empty;
        CampusPasswordError = string.Empty;
        OnPropertyChanged(nameof(HasRouterAddressError));
        OnPropertyChanged(nameof(HasRouterUsernameError));
        OnPropertyChanged(nameof(HasCampusUsernameError));
        OnPropertyChanged(nameof(HasCampusPasswordError));
    }

#if DEBUG
    private sealed class DesignTimeSettingsStore : IFirstRunSettingsStore
    {
        public Task<Result<bool>> SaveAsync(FirstRunCredentials credentials, CancellationToken cancellationToken)
            => Task.FromResult(Result<bool>.Success(true));
    }
#endif
}
