using System.Windows.Input;

namespace NetPanel.ViewModels;

/// <summary>
/// 异步命令：执行期间不允许重入（CanExecute 为 false，按钮自动禁用）。
/// <paramref name="networkOperation"/> 为 true 时额外参与全局网络操作锁（PLAN §2）：任何同类命令在跑时本命令不可用。
/// 兜底 catch 记日志，不吞异常、不冒到 UI 线程；LastError 保留供调试。
/// </summary>
public sealed class AsyncCommand : ICommand
{
    private readonly Func<object?, Task> _execute;
    private readonly Func<object?, bool>? _canExecute;
    private readonly bool _networkOperation;
    private readonly string _label;
    private bool _isRunning;

    public AsyncCommand(Func<Task> execute, Func<bool>? canExecute = null, bool networkOperation = false, string? label = null)
    {
        ArgumentNullException.ThrowIfNull(execute);
        _execute = _ => execute();
        _canExecute = canExecute is null ? null : _ => canExecute();
        _networkOperation = networkOperation;
        _label = label ?? "网络操作";
        // 不订阅静态 CommandManager.RequerySuggested（会长期持有命令实例造成泄漏，审核 R6）。
        // CanExecute 依赖内部 _isRunning 与 NetworkGate.IsBusy；执行前后手动 RaiseCanExecuteChanged，
        // 锁释放时 NetworkGate.Exit 会 InvalidateRequerySuggested 让按钮重新询问。
    }

    /// <summary>表格行命令使用实际点击的行，不依赖选中项。</summary>
    public AsyncCommand(Func<object?, Task> execute, Func<object?, bool> canExecute)
    {
        _execute = execute ?? throw new ArgumentNullException(nameof(execute));
        _canExecute = canExecute ?? throw new ArgumentNullException(nameof(canExecute));
        _label = "网络操作";
    }

    public event EventHandler? CanExecuteChanged;

    public bool CanExecute(object? parameter)
        => !_isRunning
           && (!_networkOperation || !NetworkGate.IsBusy)
           && (_canExecute?.Invoke(parameter) ?? true);

    public async void Execute(object? parameter)
    {
        if (!CanExecute(parameter)) return;
        if (_networkOperation && !NetworkGate.TryEnter(_label)) return;

        _isRunning = true;
        RaiseCanExecuteChanged();
        try
        {
            await _execute(parameter);
        }
        catch (Exception ex)
        {
            LastError = ex;
            NetPanel.Services.AppPaths.Log("[AsyncCommand] 未捕获异常: " + ex.GetType().Name + ": " + ex.Message);
        }
        finally
        {
            _isRunning = false;
            if (_networkOperation) NetworkGate.Exit();
            RaiseCanExecuteChanged();
        }
    }

    public Exception? LastError { get; private set; }

    public void RaiseCanExecuteChanged() => CanExecuteChanged?.Invoke(this, EventArgs.Empty);
}
