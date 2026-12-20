using System.Collections.ObjectModel;
using System.Windows.Input;
using NetPanel.Models;
using NetPanel.Services;

namespace NetPanel.ViewModels
{
    public sealed record SystemActionConfirmation(
        string Title,
        string Impact,
        string ExpectedDuration,
        string ConfirmText);

    public sealed class SystemViewModel : ViewModelBase
    {
        private readonly ISystemUpdateService _service;
        private readonly IAuthWatchdogStatusService _authWatchdogStatusService;
        private readonly CancellationToken _lifetime;
        private CancellationTokenSource? _operationCts;
        private AuthWatchdogStatus? _authWatchdogStatus;

        private bool _isBusy;
        private bool _hasError;
        private bool _isPreviewVisible;
        private string _statusText = "尚未检查";
        private string _panelCurrent = "未知";
        private string _panelAvailable = "未知";
        private string _scriptPackCurrent = "未知";
        private string _scriptPackAvailable = "未知";
        private string _dataCurrent = "未知";
        private string _dataAvailable = "未知";
        private string _scriptPackPreviewFromVersion = "未知";
        private string _scriptPackPreviewToVersion = "未知";
        private string _routesAffectedText = "未知";
        private string _errorReason = string.Empty;
        private string _errorCause = string.Empty;
        private string _errorSolution = string.Empty;
        private string? _panelAvailableRaw;
        private bool _shutdownRequested;
        private bool CanStart => !IsBusy && !_shutdownRequested && !_lifetime.IsCancellationRequested;
        public Action? ShutdownRequested { get; set; }

        public SystemViewModel(
            ISystemUpdateService? service = null,
            CancellationToken lifetime = default,
            IAuthWatchdogStatusService? authWatchdogStatusService = null)
        {
            _service = service ?? SystemUpdateServiceDefaults.Create();
            _authWatchdogStatusService = authWatchdogStatusService
                ?? new AuthWatchdogStatusService(new LogService());
            _lifetime = lifetime;

            CheckCommand = new AsyncCommand(CheckAsync, () => CanStart, label: "检查系统版本");
            PreviewScriptPackCommand = new AsyncCommand(PreviewScriptPackAsync, () => CanStart, label: "预览脚本包");
            UpdatePanelCommand = new AsyncCommand(UpdatePanelAsync, () => CanStart && IsKnown(_panelAvailableRaw), label: "更新面板");
            ApplyScriptPackCommand = new AsyncCommand(ApplyScriptPackAsync, () => CanStart, label: "更新脚本包");
            RollbackScriptPackCommand = new AsyncParameterCommand<string>(
                RollbackScriptPackAsync,
                () => CanStart && ScriptPackRollbackTargetVersion is not null);
            RunRescueCommand = new AsyncParameterCommand<RescueKind>(RunRescueAsync, () => CanStart);
            SwitchPanelVersionCommand = new AsyncParameterCommand<string>(SwitchPanelVersionAsync, () => CanStart);
            RestoreDataBackupCommand = new AsyncParameterCommand<string>(RestoreDataBackupAsync, () => CanStart);
            OpenRescueFolderCommand = new AsyncCommand(OpenRescueFolderAsync, () => CanStart, label: "打开救援工具文件夹");
            CancelCommand = new AsyncCommand(CancelAsync, () => IsBusy, label: "取消");
        }

        public ObservableCollection<string> PanelVersions { get; } = new();
        public ObservableCollection<string> DataBackups { get; } = new();
        public ObservableCollection<string> ChangedFiles { get; } = new();
        public AuthWatchdogStatus? AuthWatchdogStatus
        {
            get => _authWatchdogStatus;
            private set => SetProperty(ref _authWatchdogStatus, value);
        }

        public ICommand CheckCommand { get; }
        public ICommand PreviewScriptPackCommand { get; }
        public ICommand UpdatePanelCommand { get; }
        public ICommand ApplyScriptPackCommand { get; }
        public ICommand RollbackScriptPackCommand { get; }
        public ICommand RunRescueCommand { get; }
        public ICommand SwitchPanelVersionCommand { get; }
        public ICommand RestoreDataBackupCommand { get; }
        public ICommand OpenRescueFolderCommand { get; }
        public ICommand CancelCommand { get; }

        /// <summary>由 SystemView 注入三段确认，不让 ViewModel 依赖 WPF 类型。</summary>
        public Func<SystemActionConfirmation, Task<bool>>? ConfirmActionAsync { get; set; }

        /// <summary>由 SystemView 注入本机文件夹打开动作。</summary>
        public Func<Task>? OpenRescueFolderAsyncCallback { get; set; }

        public bool IsBusy
        {
            get => _isBusy;
            private set
            {
                if (SetProperty(ref _isBusy, value)) RaiseCommands();
            }
        }

        public bool HasError
        {
            get => _hasError;
            private set => SetProperty(ref _hasError, value);
        }

        public bool IsPreviewVisible
        {
            get => _isPreviewVisible;
            private set => SetProperty(ref _isPreviewVisible, value);
        }

        public string StatusText
        {
            get => _statusText;
            private set => SetProperty(ref _statusText, value);
        }

        public string PanelCurrent
        {
            get => _panelCurrent;
            private set => SetProperty(ref _panelCurrent, value);
        }

        public string PanelAvailable
        {
            get => _panelAvailable;
            private set
            {
                if (SetProperty(ref _panelAvailable, value)) RaiseCommands();
            }
        }

        public string ScriptPackCurrent
        {
            get => _scriptPackCurrent;
            private set => SetProperty(ref _scriptPackCurrent, value);
        }

        public string ScriptPackAvailable
        {
            get => _scriptPackAvailable;
            private set => SetProperty(ref _scriptPackAvailable, value);
        }

        public string DataCurrent
        {
            get => _dataCurrent;
            private set => SetProperty(ref _dataCurrent, value);
        }

        public string DataAvailable
        {
            get => _dataAvailable;
            private set => SetProperty(ref _dataAvailable, value);
        }

        public string ScriptPackPreviewFromVersion
        {
            get => _scriptPackPreviewFromVersion;
            private set => SetProperty(ref _scriptPackPreviewFromVersion, value);
        }

        public string ScriptPackPreviewToVersion
        {
            get => _scriptPackPreviewToVersion;
            private set => SetProperty(ref _scriptPackPreviewToVersion, value);
        }

        public string RoutesAffectedText
        {
            get => _routesAffectedText;
            private set => SetProperty(ref _routesAffectedText, value);
        }

        // ctl 负责按时间选择上一份快照，预览的 FromVersion 是当前版本，不能作回退目标。
        public string? ScriptPackRollbackTargetVersion =>
            Version.TryParse(ScriptPackCurrent, out var current) && current.Build >= 0 && current.Revision < 0
                ? "previous" : null;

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

        public string RescueFolderDisplay => "发布目录旁的 rescue 文件夹";

        public async Task LoadAsync()
        {
            if (!CanStart) return;
            await CheckAsync();
            try
            {
                var result = await _authWatchdogStatusService.ReadAsync(_lifetime);
                if (result.IsSuccess && result.Value is not null)
                    AuthWatchdogStatus = result.Value;
            }
            catch (OperationCanceledException) when (_lifetime.IsCancellationRequested)
            {
            }
        }

        private async Task CheckAsync()
        {
            await ExecuteAsync("检查", async cancellationToken =>
            {
                ClearPreview();
                SetCurrentScriptVersion(null);
                _panelAvailableRaw = null;
                var hasFailure = false;

                var versions = await _service.GetVersionsAsync(cancellationToken);
                if (versions.IsSuccess && versions.Value is not null)
                {
                    ApplyVersions(versions.Value);
                }
                else
                {
                    ShowFailure(versions, "读取版本失败");
                    hasFailure = true;
                }

                var panelVersions = await _service.ListPanelVersionsAsync(cancellationToken);
                if (panelVersions.IsSuccess && panelVersions.Value is not null)
                {
                    PanelVersions.Clear();
                    foreach (var version in panelVersions.Value
                                 .Where(version => IsKnown(version) && !string.Equals(version, _panelCurrentRaw, StringComparison.OrdinalIgnoreCase)))
                    {
                        PanelVersions.Add(version);
                    }
                }
                else
                {
                    ShowFailure(panelVersions, "读取面板版本失败");
                    hasFailure = true;
                }

                var backups = await _service.ListDataBackupsAsync(cancellationToken);
                if (backups.IsSuccess && backups.Value is not null)
                {
                    DataBackups.Clear();
                    foreach (var backup in backups.Value.Where(IsKnown))
                    {
                        DataBackups.Add(backup);
                    }
                }
                else
                {
                    ShowFailure(backups, "读取数据备份失败");
                    hasFailure = true;
                }

                StatusText = hasFailure ? "检查部分失败" : "已检查";
            });
        }

        private string? _panelCurrentRaw;

        private void ApplyVersions(SystemVersions versions)
        {
            _panelCurrentRaw = versions.PanelCurrent;
            _panelAvailableRaw = versions.PanelAvailable;
            PanelCurrent = DisplayVersion(versions.PanelCurrent);
            PanelAvailable = DisplayVersion(versions.PanelAvailable);
            SetCurrentScriptVersion(versions.ScriptPackCurrent);
            ScriptPackAvailable = DisplayVersion(versions.ScriptPackAvailable);
            DataCurrent = DisplayVersion(versions.DataSchemaCurrent);
            DataAvailable = DisplayVersion(versions.DataSchemaAvailable);
        }

        private void SetCurrentScriptVersion(string? version)
        {
            ScriptPackCurrent = DisplayVersion(version);
            OnPropertyChanged(nameof(ScriptPackRollbackTargetVersion));
        }

        private void ClearPreview()
        {
            IsPreviewVisible = false;
            ChangedFiles.Clear();
            ScriptPackPreviewFromVersion = ScriptPackPreviewToVersion = RoutesAffectedText = "未知";
        }

        private async Task PreviewScriptPackAsync()
        {
            await ExecuteAsync("预览", async cancellationToken =>
            {
                ClearPreview();
                var result = await _service.PreviewScriptPackAsync(cancellationToken);
                if (!TryGet(result, "预览脚本包失败", out var preview)) return;

                foreach (var file in preview.ChangedFiles.Where(file => !string.IsNullOrWhiteSpace(file)))
                {
                    ChangedFiles.Add(file);
                }

                ScriptPackPreviewFromVersion = DisplayVersion(preview.FromVersion);
                ScriptPackPreviewToVersion = DisplayVersion(preview.ToVersion);
                RoutesAffectedText = preview.RoutesAffected ? "会影响路由" : "不影响路由";
                SetCurrentScriptVersion(preview.FromVersion);

                IsPreviewVisible = true;
                StatusText = ChangedFiles.Count == 0 ? "预览完成，没有变更文件" : "预览完成";
            });
        }

        private async Task UpdatePanelAsync()
        {
            if (!IsKnown(_panelAvailableRaw)) return;
            var version = _panelAvailableRaw!;
            await ExecutePanelAsync(new SystemActionConfirmation(
                    "更新面板",
                    $"面板将切换到 {version}，旧版文件夹会保留，可再切回。",
                    "约 10 秒",
                    "我知道面板会重启"),
                cancellationToken => _service.UpdatePanelAsync(cancellationToken));
        }

        private async Task SwitchPanelVersionAsync(string version)
        {
            if (!IsKnown(version)) return;
            await ExecutePanelAsync(new SystemActionConfirmation(
                    "切换旧目录",
                    $"面板将切换到旧版目录 {version} 并重启，当前版本目录会保留。",
                    "约 10 秒",
                    "我知道面板会重启"),
                cancellationToken => _service.SwitchPanelVersionAsync(version, cancellationToken));
        }

        private async Task ApplyScriptPackAsync()
        {
            await ExecuteResultAsync(new SystemActionConfirmation(
                    "更新脚本包",
                    "脚本与服务会重启，安装后会自动校验，不通过时退回上一版。",
                    "约 2 分钟",
                    "我知道软路由服务会重启"),
                cancellationToken => _service.ApplyScriptPackAsync(cancellationToken));
        }

        private async Task RollbackScriptPackAsync(string targetVersion)
        {
            if (targetVersion != ScriptPackRollbackTargetVersion) return;
            await ExecuteResultAsync(new SystemActionConfirmation(
                    "回退脚本包",
                    "将使用软路由保留的上一份脚本快照，软路由服务会重启。",
                    "约 1 分钟",
                    "我知道软路由服务会重启"),
                cancellationToken =>
                {
                    // ctl 的 previous 会随回退前快照而变化。请求发出后须重新检查，不能复用旧状态。
                    ClearPreview();
                    SetCurrentScriptVersion(null);
                    return _service.RollbackScriptPackAsync(targetVersion, cancellationToken);
                });
        }

        private async Task RunRescueAsync(RescueKind kind)
        {
            var confirmation = kind switch
            {
                RescueKind.Rescue => new SystemActionConfirmation(
                    "运行 rescue",
                    "救援命令会尝试把软路由恢复到可上网的基础状态，期间可能断网。",
                    "约 30–60 秒",
                    "我知道救援命令会改动网络"),
                RescueKind.Panic => new SystemActionConfirmation(
                    "运行 panic",
                    "紧急救援命令会重置必要的无线与网络服务，已连接设备需要重连。",
                    "约 20 秒",
                    "我知道无线服务会重启"),
                RescueKind.RestoreScripts => new SystemActionConfirmation(
                    "运行 restore-scripts",
                    "脚本将回到上一版，相关服务会重启，当前脚本状态会被替换。",
                    "约 1 分钟",
                    "我知道脚本会回退"),
                _ => throw new ArgumentOutOfRangeException(nameof(kind), kind, null),
            };

            await ExecuteResultAsync(confirmation, cancellationToken => _service.RunRescueAsync(kind, cancellationToken));
        }

        private async Task RestoreDataBackupAsync(string backup)
        {
            if (!IsKnown(backup)) return;
            await ExecuteResultAsync(new SystemActionConfirmation(
                    "恢复数据备份",
                    $"当前 data 会先备份，再用 {backup} 替换。恢复后需要重新检查版本。",
                    "约 5 秒",
                    "我知道当前数据会被替换"),
                cancellationToken => _service.RestoreDataBackupAsync(backup, cancellationToken));
        }

        private async Task OpenRescueFolderAsync()
        {
            if (OpenRescueFolderAsyncCallback is null)
            {
                ShowFailure(
                    "打开救援工具文件夹失败",
                    "文件夹打开入口还没有接线。",
                    "请由页面接入本机文件夹打开动作后重试。");
                return;
            }

            await ExecuteAsync("打开救援工具文件夹", async _ =>
            {
                try
                {
                    await OpenRescueFolderAsyncCallback();
                    StatusText = "已打开救援工具文件夹";
                }
                catch (Exception ex)
                {
                    ShowFailure(
                        "打开救援工具文件夹失败",
                        ex.Message,
                        "请确认发布目录旁存在 rescue 文件夹，再重试。");
                }
            });
        }

        private Task CancelAsync()
        {
            _operationCts?.Cancel();
            return Task.CompletedTask;
        }

        private Task ExecutePanelAsync(SystemActionConfirmation confirmation,
            Func<CancellationToken, Task<Result<PanelUpdateOutcome>>> action) =>
            ExecuteAsync(confirmation.Title, async token =>
            {
                if (ShutdownRequested is not { } shutdown)
                {
                    ShowFailure("未执行面板更新", "退出入口尚未接线。", "请重新打开系统页后重试。");
                    return;
                }
                if (!await RequestConfirmationAsync(confirmation)) return;
                token.ThrowIfCancellationRequested();
                var result = await action(token);
                if (!TryGet(result, confirmation.Title + "失败", out var outcome)) return;
                StatusText = outcome.Message;
                if (!outcome.UpdaterStarted) return;

                // 启动后即使收到迟到的取消，也必须释放可执行文件，且不能再次启动更新器。
                _shutdownRequested = true;
                shutdown();
            });

        private Task ExecuteResultAsync(SystemActionConfirmation confirmation,
            Func<CancellationToken, Task<Result<string>>> action) =>
            ExecuteAsync(confirmation.Title, async token =>
            {
                if (!await RequestConfirmationAsync(confirmation)) return;
                token.ThrowIfCancellationRequested();
                var result = await action(token);
                if (TryGet(result, confirmation.Title + "失败", out _)) StatusText = confirmation.Title + "完成";
            });

        private async Task ExecuteAsync(string operation, Func<CancellationToken, Task> action)
        {
            if (!CanStart) return;

            IsBusy = true;
            HasError = false;
            StatusText = operation + "中…";
            _operationCts?.Dispose();
            _operationCts = CancellationTokenSource.CreateLinkedTokenSource(_lifetime);
            try
            {
                await action(_operationCts.Token);
            }
            catch (OperationCanceledException) when (_operationCts.IsCancellationRequested)
            {
                StatusText = operation + "已取消";
            }
            catch (Exception ex)
            {
                ShowFailure(operation + "失败", ex.Message, "请重试；仍失败时查看日志中的三段式原因。");
            }
            finally
            {
                _operationCts.Dispose();
                _operationCts = null;
                IsBusy = false;
            }
        }

        private async Task<bool> RequestConfirmationAsync(SystemActionConfirmation confirmation)
        {
            if (ConfirmActionAsync is null)
            {
                ShowFailure(
                    confirmation.Title + "未执行",
                    "三段确认入口还没有接线。",
                    "请由页面接入确认对话框后重试。");
                return false;
            }

            try
            {
                var confirmed = await ConfirmActionAsync(confirmation);
                if (!confirmed) StatusText = "已取消";
                return confirmed;
            }
            catch (Exception ex)
            {
                ShowFailure(
                    confirmation.Title + "未执行",
                    ex.Message,
                    "请关闭确认框后重试。");
                return false;
            }
        }

        private bool TryGet<T>(Result<T> result, string fallback, out T value)
        {
            if (result.IsSuccess && result.Value is not null)
            {
                value = result.Value;
                return true;
            }

            ShowFailure(result, fallback);
            value = default!;
            return false;
        }

        private void ShowFailure<T>(Result<T> result, string fallback)
        {
            ShowFailure(
                string.IsNullOrWhiteSpace(result.Reason) ? fallback : result.Reason,
                string.IsNullOrWhiteSpace(result.PossibleCause) ? "服务没有返回可能原因。" : result.PossibleCause,
                string.IsNullOrWhiteSpace(result.Solution) ? "请重试；仍失败时查看日志。" : result.Solution);
        }

        private void ShowFailure(string reason, string cause, string solution)
        {
            HasError = true;
            ErrorReason = reason;
            ErrorCause = cause;
            ErrorSolution = solution;
            StatusText = "失败";
        }

        private void RaiseCommands()
        {
            foreach (var command in new[]
                     {
                         CheckCommand,
                         PreviewScriptPackCommand,
                         UpdatePanelCommand,
                         ApplyScriptPackCommand,
                         RollbackScriptPackCommand,
                         RunRescueCommand,
                         SwitchPanelVersionCommand,
                         RestoreDataBackupCommand,
                         OpenRescueFolderCommand,
                         CancelCommand,
                     })
            {
                switch (command)
                {
                    case AsyncCommand asyncCommand:
                        asyncCommand.RaiseCanExecuteChanged();
                        break;
                    case AsyncParameterCommand<RescueKind> rescueCommand:
                        rescueCommand.RaiseCanExecuteChanged();
                        break;
                    case AsyncParameterCommand<string> stringCommand:
                        stringCommand.RaiseCanExecuteChanged();
                        break;
                }
            }
        }

        private static bool IsKnown(string? value) => !string.IsNullOrWhiteSpace(value)
            && value != "未知" && !string.Equals(value, "unknown", StringComparison.OrdinalIgnoreCase);

        private static string DisplayVersion(string? value) => IsKnown(value) ? value! : "未知";

        private sealed class AsyncParameterCommand<T> : ICommand
        {
            private readonly Func<T, Task> _execute;
            private readonly Func<bool>? _canExecute;
            private bool _isRunning;

            public AsyncParameterCommand(Func<T, Task> execute, Func<bool>? canExecute = null)
            {
                _execute = execute;
                _canExecute = canExecute;
            }

            public event EventHandler? CanExecuteChanged;

            public bool CanExecute(object? parameter)
                => !_isRunning && (_canExecute?.Invoke() ?? true) && parameter is T;

            public async void Execute(object? parameter)
            {
                if (parameter is not T value || !CanExecute(parameter)) return;
                _isRunning = true;
                RaiseCanExecuteChanged();
                try
                {
                    await _execute(value);
                }
                catch (Exception ex)
                {
                    NetPanel.Services.AppPaths.Log("[SystemViewModel] 未捕获异常: " + ex.GetType().Name + ": " + ex.Message);
                }
                finally
                {
                    _isRunning = false;
                    RaiseCanExecuteChanged();
                }
            }

            public void RaiseCanExecuteChanged() => CanExecuteChanged?.Invoke(this, EventArgs.Empty);
        }

    }
}
