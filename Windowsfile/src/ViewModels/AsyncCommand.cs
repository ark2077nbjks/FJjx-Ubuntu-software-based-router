using System.Windows.Input;

namespace NetPanel.ViewModels;

/// <summary>
/// 异步命令：执行期间不允许重入（CanExecute 为 false，按钮自动禁用）。
/// 兜底 catch 并把异常记到日志（不吞、不冒到 UI 线程），LastError 保留供调试。
/// 业务异常由 ViewModel 内部转成三段式提示；这里只是最后防线（对应审查 M3）。
/// </summary>
public sealed class AsyncCommand : ICommand
{
    private readonly Func<Task> _execute;
    private readonly Func<bool>? _canExecute;
    private bool _isRunning;

    public AsyncCommand(Func<Task> execute, Func<bool>? canExecute = null)
    {
        _execute = execute ?? throw new ArgumentNullException(nameof(execute));
        _canExecute = canExecute;
        // 不订阅静态 CommandManager.RequerySuggested：那会长期持有命令实例造成泄漏（审核 R6）。
        // 本命令的 CanExecute 只依赖内部 _isRunning，执行前后手动 RaiseCanExecuteChanged 即可；
        // WPF 的按钮绑定本身会在 RequerySuggested 时回调 CanExecute，无需额外静态订阅。
    }

    public event EventHandler? CanExecuteChanged;

    public bool CanExecute(object? parameter) => !_isRunning && (_canExecute?.Invoke() ?? true);

    public async void Execute(object? parameter)
    {
        if (!CanExecute(parameter)) return;
        _isRunning = true;
        RaiseCanExecuteChanged();
        try
        {
            await _execute();
        }
        catch (Exception ex)
        {
            LastError = ex;
            // 只记类型与消息，不含参数/密码；避免通用命令静默吞异常。
            NetPanel.Services.AppPaths.Log("[AsyncCommand] 未捕获异常: " + ex.GetType().Name + ": " + ex.Message);
        }
        finally
        {
            _isRunning = false;
            RaiseCanExecuteChanged();
        }
    }

    public Exception? LastError { get; private set; }

    public void RaiseCanExecuteChanged() => CanExecuteChanged?.Invoke(this, EventArgs.Empty);
}
