using System.IO.Compression;
using System.IO;
using System.Windows.Input;
using NetPanel.Services;

namespace NetPanel.ViewModels;

public sealed class ConnectionViewModel : ViewModelBase
{
    private readonly CancellationToken _lifetime;
    private readonly bool _useSampleData;
    private CancellationTokenSource? _operationCts;
    private RemoteConfig _config;
    private bool _isBusy;
    private bool _hasError;
    private bool _isDryRun;
    private bool _hasInitialized;
    private string _hosts = "";
    private string _user = "root";
    private string _portText = "22";
    private string _packagePath = "";
    private string _auth = "auto";
    private string _statusText = "尚未探测";
    private string _authText = "密钥或默认认证";
    private string _errorReason = "";
    private string _errorCause = "";
    private string _errorSolution = "";

    #if DEBUG
    public ConnectionViewModel() : this(default, true) { }
    public ConnectionViewModel(bool useSampleData) : this(default, useSampleData) { }
    #endif

    public ConnectionViewModel(CancellationToken lifetime = default) : this(lifetime, false) { }

#if DEBUG
    public ConnectionViewModel(CancellationToken lifetime, bool useSampleData)
#else
    private ConnectionViewModel(CancellationToken lifetime, bool useSampleData)
#endif
    {
        _lifetime = lifetime;
        _useSampleData = useSampleData;
        _config = _useSampleData
            ? new RemoteConfig { Host = "example-router.invalid", User = "root" }
            : RemoteConfig.Load();
        _hosts = _useSampleData
            ? "example-router.invalid"
            : string.IsNullOrWhiteSpace(_config.Hosts) ? _config.Host : _config.Hosts;
        _user = _useSampleData || string.IsNullOrWhiteSpace(_config.User) ? "root" : _config.User;
        _portText = _config.Port.ToString();
        _packagePath = _useSampleData ? "示例部署包.zip" : _config.LastPackage;
        _auth = _config.Auth;

        RefreshCommand = new AsyncCommand(RefreshAsync, () => !IsBusy);
        DetectCommand = new AsyncCommand(DetectAsync, () => !IsBusy);
        TestCommand = new AsyncCommand(TestAsync, () => !IsBusy);
        UploadCommand = new AsyncCommand(UploadAsync, () => !IsBusy);
        OpenTerminalCommand = new AsyncCommand(OpenTerminalAsync, () => !IsBusy);
        DeployCommand = new AsyncCommand(DeployAsync, () => !IsBusy);
        if (_useSampleData) LoadSampleData();
    }

    public System.Collections.ObjectModel.ObservableCollection<string> Logs { get; } = new();
    public ICommand RefreshCommand { get; }
    public ICommand DetectCommand { get; }
    public ICommand TestCommand { get; }
    public ICommand UploadCommand { get; }
    public ICommand OpenTerminalCommand { get; }
    public ICommand DeployCommand { get; }

    public Func<RemoteConfig, Task>? OpenTerminalRequested { get; set; }
    public Func<RemoteConfig, bool, Task>? DeployRequested { get; set; }
    public Func<string?>? SelectPackageRequested { get; set; }

    public bool IsBusy
    {
        get => _isBusy;
        private set
        {
            if (SetProperty(ref _isBusy, value))
            {
                RaiseCommands();
            }
        }
    }

    public bool HasError
    {
        get => _hasError;
        private set => SetProperty(ref _hasError, value);
    }

    public string Hosts { get => _hosts; set => SetProperty(ref _hosts, value); }
    public string User { get => _user; set => SetProperty(ref _user, value); }
    public string PortText { get => _portText; set => SetProperty(ref _portText, value); }
    public IReadOnlyList<string> AuthenticationOptions { get; } = new[] { "auto", "key", "password" };
    public string Authentication
    {
        get => _auth;
        set
        {
            if (SetProperty(ref _auth, value))
                AuthText = value == "password" ? "密码只在终端或部署窗口输入" : "密钥或默认认证";
        }
    }
    public string PackagePath { get => _packagePath; private set => SetProperty(ref _packagePath, value); }
    public bool IsDryRun { get => _isDryRun; set => SetProperty(ref _isDryRun, value); }
    public string StatusText { get => _statusText; private set => SetProperty(ref _statusText, value); }
    public string AuthText { get => _authText; private set => SetProperty(ref _authText, value); }
    public string ErrorReason { get => _errorReason; private set => SetProperty(ref _errorReason, value); }
    public string ErrorCause { get => _errorCause; private set => SetProperty(ref _errorCause, value); }
    public string ErrorSolution { get => _errorSolution; private set => SetProperty(ref _errorSolution, value); }

    public void ChoosePackage()
    {
        var path = SelectPackageRequested?.Invoke();
        if (string.IsNullOrWhiteSpace(path)) return;
        PackagePath = path;
        StatusText = "已选择部署包";
    }

    public async Task RefreshAsync()
    {
        if (IsBusy) return;
        if (_useSampleData)
        {
            LoadSampleData();
            return;
        }
        StatusText = _config.IsConfigured ? "连接配置已加载，尚未测试" : "请填写远端地址和用户名";
        HasError = false;
        await Task.CompletedTask;
    }

    public async Task InitializeAsync()
    {
        if (_hasInitialized) return;
        _hasInitialized = true;
        await RefreshAsync();
        if (!string.IsNullOrWhiteSpace(User))
            await DetectCoreAsync(true);
    }

    public Task DetectAsync() => DetectCoreAsync(false);

    private async Task DetectCoreAsync(bool silent)
    {
        if (IsBusy) return;
        if (_useSampleData)
        {
            StatusText = "Debug 示例数据仅用于界面预览";
            return;
        }
        if (!TryBuildConfig(out var cfg, allowEmptyHosts: true)) return;
        IsBusy = true;
        HasError = false;
        _operationCts?.Dispose();
        _operationCts = CancellationTokenSource.CreateLinkedTokenSource(_lifetime);
        _operationCts.CancelAfter(TimeSpan.FromSeconds(8));
        try
        {
            if (!silent) AddLog("开始自动探测远端地址");
            StatusText = "正在检查本机已知候选地址";
            var hit = await RemoteDiscovery.DiscoverAsync(
                cfg,
                cfg.Port,
                message =>
                {
                    if (!silent) AddLog(message);
                },
                _operationCts.Token);
            if (hit is null)
            {
                if (!silent)
                    ShowError("自动探测失败", "网关、邻居表和同网段候选都没有通过验证", "手动填写地址后重试；仍失败时打开诊断");
                else
                    StatusText = "未探测到远端，可手动填写地址";
                return;
            }

            Hosts = hit.Host;
            _config.Host = hit.Host;
            SaveConfig();
            StatusText = $"已找到 {hit.Host}";
            AuthText = hit.Verified ? "SSH 密钥验证通过" : "端口可达";
        }
        catch (OperationCanceledException)
        {
            StatusText = "探测已取消";
        }
        catch (Exception ex)
        {
            AppPaths.Log("[连接] 探测异常：" + ex.GetType().Name);
            ShowError("自动探测异常", "远端候选地址查询没有完成", "检查本机网络后重试");
        }
        finally
        {
            IsBusy = false;
            _operationCts?.Dispose();
            _operationCts = null;
        }
    }

    public async Task TestAsync()
    {
        if (IsBusy) return;
        if (_useSampleData)
        {
            StatusText = "Debug 示例数据仅用于界面预览";
            return;
        }
        if (!TryBuildConfig(out var cfg)) return;
        IsBusy = true;
        HasError = false;
        try
        {
            AddLog($"开始测试 {cfg.HostList().Count} 个候选地址");
            var host = await Remote.ResolveAsync(cfg, AddLog, _lifetime);
            if (host is null)
            {
                ShowError("SSH 测试失败", "候选地址的端口都没有回应", "确认软路由已开机并与本机在同一网络后重试");
                return;
            }

            var (ok, detail) = await Remote.TestAsync(cfg);
            AuthText = detail;
            StatusText = ok ? $"SSH 已连通 · {host}" : "SSH 未通过认证";
            if (!ok) ShowError("SSH 测试失败", detail, "检查用户名、端口和登录方式后重试");
            cfg.Save();
            _config = cfg;
        }
        catch (OperationCanceledException)
        {
            StatusText = "测试已取消";
        }
        catch (Exception ex)
        {
            AppPaths.Log("[连接] SSH 测试异常：" + ex.GetType().Name);
            ShowError("SSH 测试异常", "连接验证没有完成", "检查连接参数后重试");
        }
        finally
        {
            IsBusy = false;
        }
    }

    public async Task OpenTerminalAsync()
    {
        if (IsBusy) return;
        if (_useSampleData)
        {
            StatusText = "Debug 示例数据仅用于界面预览";
            return;
        }
        if (!TryBuildConfig(out var cfg)) return;
        SaveConfig();
        if (OpenTerminalRequested is null)
        {
            ShowError("终端未打开", "当前页面没有接入终端入口", "由主窗口接线后重试");
            return;
        }

        try
        {
            await OpenTerminalRequested(cfg);
            StatusText = $"已打开终端：{cfg.Target}";
        }
        catch (Exception ex)
        {
            AppPaths.Log("[连接] 打开终端异常：" + ex.GetType().Name);
            ShowError("终端未打开", "远端地址不可达或本机未能启动终端", "测试 SSH 并检查本机终端配置后重试");
        }
    }

    public async Task UploadAsync()
    {
        if (IsBusy) return;
        if (_useSampleData)
        {
            StatusText = "Debug 示例数据仅用于界面预览";
            return;
        }
        if (!TryBuildConfig(out var cfg)) return;
        if (string.IsNullOrWhiteSpace(PackagePath))
        {
            ShowError("上传失败", "还没有选择部署包", "先选择 zip 文件后重试");
            return;
        }

        IsBusy = true;
        HasError = false;
        try
        {
            cfg.Save();
            _config = cfg;
            var directory = await Task.Run(() => PreparePackageDirectory(PackagePath), _lifetime);
            var (ok, message) = await Remote.UploadAsync(cfg, directory);
            if (!ok)
            {
                ShowError("上传失败", message, "检查 SSH 登录方式和部署包内容后重试");
                return;
            }

            AddLog("部署包已上传到远端临时目录");
            StatusText = "上传完成";
            SaveConfig();
        }
        catch (OperationCanceledException)
        {
            StatusText = "上传已取消";
        }
        catch (Exception ex)
        {
            AppPaths.Log("[连接] 上传异常：" + ex.GetType().Name);
            ShowError("上传异常", "部署包处理或上传没有完成", "检查文件和连接配置后重试");
        }
        finally
        {
            IsBusy = false;
        }
    }

    public async Task DeployAsync()
    {
        if (IsBusy) return;
        if (_useSampleData)
        {
            StatusText = "Debug 示例数据仅用于界面预览";
            return;
        }
        if (!TryBuildConfig(out var cfg)) return;
        SaveConfig();
        if (DeployRequested is null)
        {
            ShowError("部署未打开", "当前页面没有接入部署窗口", "由主窗口接线后重试");
            return;
        }

        try
        {
            await DeployRequested(cfg, IsDryRun);
            StatusText = "已打开部署窗口";
        }
        catch (Exception ex)
        {
            AppPaths.Log("[连接] 打开部署窗口异常：" + ex.GetType().Name);
            ShowError("部署窗口未打开", "部署窗口未能初始化", "检查部署配置后重试");
        }
    }

    public void Cancel() => _operationCts?.Cancel();

    private bool TryBuildConfig(out RemoteConfig cfg, bool allowEmptyHosts = false)
    {
        cfg = new RemoteConfig();
        if (!int.TryParse(PortText, out var port) || port is < 1 or > 65535)
        {
            ShowError("连接参数无效", "端口必须是 1 到 65535 的数字", "修改端口后重试");
            return false;
        }
        if ((!allowEmptyHosts && string.IsNullOrWhiteSpace(Hosts)) || string.IsNullOrWhiteSpace(User))
        {
            ShowError("连接参数不完整", "地址和用户名不能为空", "填写地址和用户名后重试");
            return false;
        }

        cfg.Hosts = Hosts.Trim();
        cfg.Host = cfg.Hosts.Split(new[] { ',', ';', ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries).FirstOrDefault() ?? "";
        cfg.User = User.Trim();
        cfg.Port = port;
        cfg.Auth = Authentication;
        cfg.LastPackage = PackagePath;
        return true;
    }

    private void SaveConfig()
    {
        if (!TryBuildConfig(out var cfg)) return;
        cfg.Save();
        _config = cfg;
    }

    private string PreparePackageDirectory(string path)
    {
        if (Directory.Exists(path)) return FindInstallDirectory(path);
        if (!File.Exists(path)) throw new FileNotFoundException("找不到部署包", path);
        if (!path.EndsWith(".zip", StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException("部署包必须是 zip");

        var target = Path.Combine(AppPaths.TmpDir, "grayrouter-pkg");
        if (Directory.Exists(target)) Directory.Delete(target, true);
        Directory.CreateDirectory(target);
        ZipFile.ExtractToDirectory(path, target);
        return FindInstallDirectory(target);
    }

    private static string FindInstallDirectory(string root)
    {
        if (File.Exists(Path.Combine(root, "install.sh"))) return root;
        foreach (var directory in Directory.GetDirectories(root))
            if (File.Exists(Path.Combine(directory, "install.sh"))) return directory;
        throw new InvalidDataException("部署包里没有 install.sh");
    }

    private void AddLog(string message)
    {
        Logs.Add(message);
        while (Logs.Count > 30) Logs.RemoveAt(0);
    }

    private void LoadSampleData()
    {
        Hosts = "example-router.invalid";
        User = "root";
        PortText = "22";
        _auth = "auto";
        OnPropertyChanged(nameof(Authentication));
        PackagePath = "示例部署包.zip";
        AuthText = "密钥登录示例";
        StatusText = "Debug 示例数据";
        HasError = false;
        Logs.Clear();
        Logs.Add("候选地址 2 个：示例软路由、默认网关");
        Logs.Add("SSH 已连通 · 8 ms");
        Logs.Add("部署包已选择 · 示例部署包.zip");
    }

    private void ShowError(string reason, string cause, string solution)
    {
        HasError = true;
        ErrorReason = string.IsNullOrWhiteSpace(reason) ? "连接操作失败" : reason;
        ErrorCause = string.IsNullOrWhiteSpace(cause) ? "未知原因" : cause;
        ErrorSolution = string.IsNullOrWhiteSpace(solution) ? "请重试" : solution;
        StatusText = "失败";
    }

    private void RaiseCommands()
    {
        (RefreshCommand as AsyncCommand)?.RaiseCanExecuteChanged();
        (DetectCommand as AsyncCommand)?.RaiseCanExecuteChanged();
        (TestCommand as AsyncCommand)?.RaiseCanExecuteChanged();
        (UploadCommand as AsyncCommand)?.RaiseCanExecuteChanged();
        (OpenTerminalCommand as AsyncCommand)?.RaiseCanExecuteChanged();
        (DeployCommand as AsyncCommand)?.RaiseCanExecuteChanged();
    }
}
