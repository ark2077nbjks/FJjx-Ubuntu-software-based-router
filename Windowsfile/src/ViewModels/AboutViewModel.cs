using System.IO;
using System.Diagnostics;
using System.Security.Principal;
using System.Windows.Input;
using Microsoft.Win32;
using NetPanel.Services;

namespace NetPanel.ViewModels;

public sealed record AboutFileEntry(string Title, string Path, bool IsDirectory = false, bool IsExecutable = false);

public sealed class AboutViewModel : ViewModelBase
{
    private readonly AppSettings _settings;
    private readonly bool _useSampleData;
    private bool _isCheckingUpdate;
    private bool _isDownloadingUpdate;
    private bool _hasError;
    private bool _closeToTray;
    private bool _notifyOffline;
    private bool _startWithWindows;
    private bool _hasUpdate;
    private string _currentVersion = "";
    private string _latestVersion = "尚未检查";
    private string _updateStatus = "打开页面时检查更新";
    private string _logDirectory = "";
    private string _systemText = "";
    private string _runtimeText = "";
    private string _privilegeText = "";
    private string _errorReason = "";
    private string _errorCause = "";
    private string _errorSolution = "";
    private Updater.ReleaseInfo? _release;

#if DEBUG
    public AboutViewModel() : this(null, true, 0) { }
    public AboutViewModel(bool useSampleData) : this(null, useSampleData, 0) { }
    public AboutViewModel(AppSettings settings, bool useSampleData) : this(settings, useSampleData, 0) { }
#else
    public AboutViewModel() : this(null, false, 0) { }
    public AboutViewModel(AppSettings settings) : this(settings, false, 0) { }
#endif

    private AboutViewModel(AppSettings? settings, bool useSampleData, int _)
    {
        _useSampleData = useSampleData;
        _settings = _useSampleData ? new AppSettings() : settings ?? AppSettings.Load();
        _closeToTray = _settings.CloseToTray;
        _notifyOffline = _settings.NotifyOnOffline;
        _startWithWindows = !_useSampleData && ReadStartupEntry();
        _logDirectory = _useSampleData ? "示例 data\\app.log" : AppPaths.LogDir;
        _currentVersion = _useSampleData ? "v1.51 · 示例" : "v" + Updater.CurrentVersion();
        _systemText = _useSampleData ? "Windows 11 · 示例" : System.Runtime.InteropServices.RuntimeInformation.OSDescription;
        _runtimeText = _useSampleData ? ".NET 10 · x64 · 示例" : $".NET {Environment.Version} · {System.Runtime.InteropServices.RuntimeInformation.OSArchitecture}";
        _privilegeText = _useSampleData ? "管理员 · 示例" : IsAdministrator() ? "管理员" : "标准用户";
        var dataDirectory = _useSampleData ? "示例 data" : AppPaths.DataDir;
        Files.Add(new AboutFileEntry("日志", _useSampleData ? "示例 data\\app.log" : AppPaths.LogFile));
        Files.Add(new AboutFileEntry("设置", _useSampleData ? "示例 data\\settings.ini" : AppPaths.SettingsFile));
        Files.Add(new AboutFileEntry("导出目录", _useSampleData ? "示例 data\\export" : string.IsNullOrWhiteSpace(_settings.LastExportDir) ? dataDirectory : _settings.LastExportDir, true));
        Files.Add(new AboutFileEntry("卸载程序", _useSampleData ? "示例路径\\卸载程序.exe" : System.IO.Path.GetFullPath(System.IO.Path.Combine(AppPaths.BaseDir, "..", "卸载程序.exe")), IsExecutable: true));
        Files.Add(new AboutFileEntry("采样记录", _useSampleData ? "示例 data\\traffic" : System.IO.Path.GetDirectoryName(Traffic.TodayFile) ?? dataDirectory, true));

        CheckUpdateCommand = new AsyncCommand(CheckUpdateAsync, () => !IsCheckingUpdate && !IsDownloadingUpdate);
        DownloadUpdateCommand = new AsyncCommand(DownloadAndRestartAsync, () => HasUpdate && !IsCheckingUpdate && !IsDownloadingUpdate);
        if (_useSampleData)
        {
            LatestVersion = "v1.52 · 示例";
            UpdateStatus = "Debug 示例数据 · 仅供界面预览";
        }
    }

    public System.Collections.ObjectModel.ObservableCollection<AboutFileEntry> Files { get; } = new();
    public ICommand CheckUpdateCommand { get; }
    public ICommand DownloadUpdateCommand { get; }
    public Func<string?>? SelectLogDirectoryRequested { get; set; }
    public Func<string, Task<bool>>? ConfirmUpdateRequested { get; set; }
    public Action<AppSettings>? SettingsChanged { get; set; }
    public Action<Action>? DispatchToUi { get; set; }
    public Action? ShutdownRequested { get; set; }

    public bool IsCheckingUpdate
    {
        get => _isCheckingUpdate;
        private set
        {
            if (SetProperty(ref _isCheckingUpdate, value))
            {
                (CheckUpdateCommand as AsyncCommand)?.RaiseCanExecuteChanged();
                (DownloadUpdateCommand as AsyncCommand)?.RaiseCanExecuteChanged();
            }
        }
    }

    public bool IsDownloadingUpdate
    {
        get => _isDownloadingUpdate;
        private set
        {
            if (SetProperty(ref _isDownloadingUpdate, value))
            {
                (CheckUpdateCommand as AsyncCommand)?.RaiseCanExecuteChanged();
                (DownloadUpdateCommand as AsyncCommand)?.RaiseCanExecuteChanged();
            }
        }
    }

    public bool HasUpdate
    {
        get => _hasUpdate;
        private set
        {
            if (SetProperty(ref _hasUpdate, value))
                (DownloadUpdateCommand as AsyncCommand)?.RaiseCanExecuteChanged();
        }
    }

    public bool HasError { get => _hasError; private set => SetProperty(ref _hasError, value); }
    public bool CloseToTray { get => _closeToTray; set { if (SetProperty(ref _closeToTray, value)) SaveSettingsAsync(); } }
    public bool NotifyOffline { get => _notifyOffline; set { if (SetProperty(ref _notifyOffline, value)) SaveSettingsAsync(); } }
    public bool StartWithWindows { get => _startWithWindows; set { if (SetProperty(ref _startWithWindows, value)) SetStartupAsync(value); } }
    public string CurrentVersion { get => _currentVersion; private set => SetProperty(ref _currentVersion, value); }
    public string LatestVersion { get => _latestVersion; private set => SetProperty(ref _latestVersion, value); }
    public string UpdateStatus { get => _updateStatus; private set => SetProperty(ref _updateStatus, value); }
    public string LogDirectory { get => _logDirectory; private set => SetProperty(ref _logDirectory, value); }
    public string SystemText { get => _systemText; private set => SetProperty(ref _systemText, value); }
    public string RuntimeText { get => _runtimeText; private set => SetProperty(ref _runtimeText, value); }
    public string PrivilegeText { get => _privilegeText; private set => SetProperty(ref _privilegeText, value); }
    public string ErrorReason { get => _errorReason; private set => SetProperty(ref _errorReason, value); }
    public string ErrorCause { get => _errorCause; private set => SetProperty(ref _errorCause, value); }
    public string ErrorSolution { get => _errorSolution; private set => SetProperty(ref _errorSolution, value); }

    public async Task CheckUpdateAsync()
    {
        if (_useSampleData)
        {
            UpdateStatus = "Debug 示例数据 · 未检查网络";
            return;
        }
        if (IsCheckingUpdate || IsDownloadingUpdate) return;
        IsCheckingUpdate = true;
        HasError = false;
        UpdateStatus = "正在查询 GitHub…";
        try
        {
            var (release, error) = await Task.Run(() => Updater.CheckAsync());
            _release = release;
            if (release is null)
            {
                HasUpdate = false;
                LatestVersion = "—";
                ShowError("无法检查更新", error, "检查网络连接后稍后重试");
                return;
            }

            LatestVersion = release.Tag;
            HasUpdate = Updater.IsNewer(release.Tag);
            UpdateStatus = HasUpdate
                ? $"发现新版本 · {release.Size / 1024.0 / 1024.0:F1} MB"
                : $"已是最新版本 · {DateTime.Now:HH:mm}";
        }
        catch (Exception ex)
        {
            AppPaths.Log("[关于] 检查更新异常：" + ex.GetType().Name);
            HasUpdate = false;
            ShowError("无法检查更新", "Release 查询没有完成", "检查网络连接后稍后重试");
        }
        finally
        {
            IsCheckingUpdate = false;
        }
    }

    public async Task DownloadAndRestartAsync()
    {
        if (_useSampleData)
        {
            UpdateStatus = "Debug 示例数据不会启动更新";
            return;
        }
        if (_release is null || !HasUpdate || IsDownloadingUpdate) return;
        if (ConfirmUpdateRequested is not null
            && !await ConfirmUpdateRequested(_release.Tag))
        {
            UpdateStatus = "已取消更新";
            return;
        }

        IsDownloadingUpdate = true;
        HasError = false;
        try
        {
            var release = _release;
            var result = await Task.Run(() => Updater.DownloadAsync(release, (received, total) =>
            {
                Dispatch(() =>
                {
                    var progress = total > 0 ? $" · {received * 100.0 / total:F0}%" : "";
                    UpdateStatus = $"下载中 {received / 1048576.0:F1} MB{progress}";
                });
            }));
            if (!result.Ok)
            {
                ShowError("更新下载失败", "下载文件未通过大小或 SHA256 校验，或网络连接中断", "检查网络连接后重新检查更新");
                UpdateStatus = result.Msg;
                return;
            }

            if (!await Task.Run(() => Updater.LaunchUpdater(result.Path, Updater.CurrentExePath(), out _, release.Sha256)))
            {
                ShowError("更新未启动", "替换程序的后台更新进程没有启动", "关闭其他 NetPanel 实例后重试");
                UpdateStatus = "更新器没有启动";
                return;
            }

            UpdateStatus = "下载完成，面板即将重启";
            await Task.Delay(900);
            ShutdownRequested?.Invoke();
        }
        catch (Exception ex)
        {
            AppPaths.Log("[关于] 更新异常：" + ex.GetType().Name);
            ShowError("更新失败", "下载或重启更新器时发生异常", "检查程序目录权限后重试");
        }
        finally
        {
            IsDownloadingUpdate = false;
        }
    }

    public async Task OpenItemAsync(AboutFileEntry item)
    {
        if (item is null) return;
        if (_useSampleData)
        {
            UpdateStatus = "Debug 示例数据不会打开本机路径";
            return;
        }
        try
        {
            var path = item.Path;
            if (item.IsExecutable)
            {
                await Task.Run(() =>
                {
                    if (!System.IO.File.Exists(path))
                        throw new FileNotFoundException("卸载程序不存在");
                    Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });
                });
                HasError = false;
                return;
            }

            if (item.IsDirectory) Directory.CreateDirectory(path);
            var directory = item.IsDirectory ? path : System.IO.Path.GetDirectoryName(path);
            if (string.IsNullOrWhiteSpace(directory))
                throw new DirectoryNotFoundException("目标文件没有所在目录");
            await Task.Run(() =>
            {
                if (!System.IO.Directory.Exists(directory))
                    throw new FileNotFoundException("目标文件或目录不存在");
                Process.Start(new ProcessStartInfo(directory) { UseShellExecute = true });
            });
            HasError = false;
        }
        catch (Exception ex)
        {
            AppPaths.Log("[关于] 打开位置失败：" + ex.GetType().Name);
            ShowError("无法打开位置", "目标文件或目录不存在或系统拒绝访问", "检查文件是否已创建及当前用户权限");
        }
    }

    public async Task ChangeLogDirectoryAsync()
    {
        if (_useSampleData) return;
        var directory = SelectLogDirectoryRequested?.Invoke();
        if (string.IsNullOrWhiteSpace(directory)) return;
        HasError = false;
        var result = await Task.Run(() => AppPaths.MoveLogTo(directory));
        if (!result.ok)
        {
            ShowError("日志目录更改失败", "现有日志未能完整迁移", "选择有写入权限的目录后重试");
            return;
        }

        _settings.LogDir = directory;
        await Task.Run(_settings.Save);
        LogDirectory = AppPaths.LogDir;
        SettingsChanged?.Invoke(_settings);
    }

    public async Task RestoreDefaultLogDirectoryAsync()
    {
        if (_useSampleData) return;
        HasError = false;
        var result = await Task.Run(() => AppPaths.MoveLogTo(null));
        if (!result.ok)
        {
            ShowError("日志目录恢复失败", "现有日志未能完整迁移", "检查默认数据目录权限后重试");
            return;
        }

        _settings.LogDir = "";
        await Task.Run(_settings.Save);
        LogDirectory = AppPaths.LogDir;
        SettingsChanged?.Invoke(_settings);
    }

    public async Task OpenProjectAsync()
    {
        if (_useSampleData)
        {
            UpdateStatus = "Debug 示例数据不会打开外部网页";
            return;
        }
        await OpenUrlAsync("https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router");
    }

    public Task OpenReleaseNotesAsync()
    {
        if (_useSampleData)
        {
            UpdateStatus = "Debug 示例数据不会打开外部网页";
            return Task.CompletedTask;
        }
        return OpenUrlAsync("https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases/latest");
    }

    private async Task OpenUrlAsync(string url)
    {
        try
        {
            await Task.Run(() => Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }));
        }
        catch (Exception ex)
        {
            AppPaths.Log("[关于] 打开项目地址失败：" + ex.GetType().Name);
            ShowError("无法打开项目地址", "系统浏览器没有启动", "检查默认浏览器设置后重试");
        }
    }

    private void SaveSettingsAsync()
    {
        if (_useSampleData) return;
        _settings.CloseToTray = CloseToTray;
        _settings.NotifyOnOffline = NotifyOffline;
        _ = Task.Run(_settings.Save).ContinueWith(_ =>
        {
            Dispatch(() => SettingsChanged?.Invoke(_settings));
        }, TaskScheduler.Default);
    }

    private void SetStartupAsync(bool enabled)
    {
        if (_useSampleData) return;
        _ = Task.Run(() =>
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run", writable: true);
            if (key is null) throw new InvalidOperationException("无法访问 Windows 启动项");
            if (enabled) key.SetValue("NetPanel", $"\"{Updater.CurrentExePath()}\"");
            else key.DeleteValue("NetPanel", throwOnMissingValue: false);
        }).ContinueWith(task =>
        {
            Dispatch(() =>
            {
                if (task.IsFaulted)
                {
                    _startWithWindows = !enabled;
                    OnPropertyChanged(nameof(StartWithWindows));
                    AppPaths.Log("[关于] 开机自启设置失败：" + task.Exception?.GetBaseException().GetType().Name);
                    ShowError("开机自启设置失败", "Windows 启动项没有更新", "确认当前用户允许修改启动项后重试");
                }
                else
                {
                    HasError = false;
                    AppPaths.Log("[关于] 已更新开机自启设置");
                }
            });
        }, TaskScheduler.Default);
    }

    private void Dispatch(Action action)
    {
        if (DispatchToUi is not null) DispatchToUi(action);
        else action();
    }

    private static bool ReadStartupEntry()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run");
            return key?.GetValue("NetPanel") is string value
                && value.Contains(Updater.CurrentExePath(), StringComparison.OrdinalIgnoreCase);
        }
        catch
        {
            return false;
        }
    }

    private static bool IsAdministrator()
    {
        try
        {
            using var identity = WindowsIdentity.GetCurrent();
            return new WindowsPrincipal(identity).IsInRole(WindowsBuiltInRole.Administrator);
        }
        catch
        {
            return false;
        }
    }

    private void ShowError(string reason, string cause, string solution)
    {
        HasError = true;
        ErrorReason = string.IsNullOrWhiteSpace(reason) ? "本机操作失败" : reason;
        ErrorCause = string.IsNullOrWhiteSpace(cause) ? "未知原因" : cause;
        ErrorSolution = string.IsNullOrWhiteSpace(solution) ? "请重试" : solution;
        UpdateStatus = ErrorReason;
    }
}
