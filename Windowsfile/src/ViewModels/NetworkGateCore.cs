namespace NetPanel.ViewModels;

/// <summary>一次网络操作的结果：Ran=false 表示锁被占用、未执行。</summary>
public readonly record struct NetworkGateOutcome(bool Ran, bool Ok, string Detail);

/// <summary>
/// 网络操作锁的纯逻辑内核（不依赖 WPF，可在测试项目里直接测）。
/// 进入即占用、被占用就拒绝（不排队）；Exit 释放。记录当前操作名与开始时间。
/// <see cref="RunAsync"/> 把「拿锁 → 执行 → finally 释放」收在一处：异常、取消都不漏放。
/// </summary>
public sealed class NetworkGateCore
{
    private readonly object _sync = new();
    private string? _current;
    private DateTime _startedAt;
    private CancellationTokenSource? _activeCancellation;

    public string? Current { get { lock (_sync) return _current; } }
    public DateTime StartedAt { get { lock (_sync) return _startedAt; } }
    public bool IsBusy { get { lock (_sync) return _current is not null; } }

    public bool TryEnter(string label, DateTime now)
    {
        lock (_sync)
        {
            return TryEnterLocked(label, now);
        }
    }

    private bool TryEnterLocked(string label, DateTime now)
    {
        if (_current is not null) return false;
        _current = string.IsNullOrWhiteSpace(label) ? "网络操作" : label;
        _startedAt = now;
        return true;
    }

    public void Exit()
    {
        lock (_sync) _current = null;
    }

    public bool CancelCurrent()
    {
        CancellationTokenSource? activeCancellation;
        lock (_sync)
        {
            activeCancellation = _activeCancellation;
            if (activeCancellation is null || activeCancellation.IsCancellationRequested) return false;
        }

        try
        {
            activeCancellation.Cancel();
            return true;
        }
        catch (ObjectDisposedException)
        {
            return false;
        }
    }

    /// <summary>
    /// 拿锁 → 执行 → finally 释放。被占用时返回 Ran=false、不执行。
    /// 动作抛异常或取消时也一定释放锁；异常/取消通过返回值表达，不向调用方抛。
    /// onEntered / onException 是给上层写状态和日志的可选回调，内核本身不依赖 UI。
    /// </summary>
    public async Task<NetworkGateOutcome> RunAsync(
        string label,
        Func<CancellationToken, Task<(bool Ok, string Detail)>> action,
        DateTime now,
        Action<string, DateTime>? onEntered = null,
        Action<Exception>? onException = null,
        CancellationToken cancellationToken = default)
    {
        if (action is null) throw new ArgumentNullException(nameof(action));
        using var activeCancellation = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        lock (_sync)
        {
            if (!TryEnterLocked(label, now))
                return new NetworkGateOutcome(false, false, "正在执行：" + (_current ?? "网络操作"));
            _activeCancellation = activeCancellation;
        }

        var ok = false;
        var detail = "";
        try
        {
            // 放进 try 第一行：onEntered 回调（F7 订阅 State.PropertyChanged）抛异常时，
            // 也必须走 finally Exit，否则锁已拿却泄漏。
            onEntered?.Invoke(Current ?? "网络操作", StartedAt);

            var result = await action(activeCancellation.Token);
            ok = result.Ok;
            detail = result.Detail ?? "";
            return new NetworkGateOutcome(true, ok, detail);
        }
        catch (OperationCanceledException)
        {
            detail = "已取消";
            return new NetworkGateOutcome(true, false, detail);
        }
        catch (Exception ex)
        {
            onException?.Invoke(ex);
            detail = ex.Message;
            return new NetworkGateOutcome(true, false, detail);
        }
        finally
        {
            lock (_sync)
            {
                if (ReferenceEquals(_activeCancellation, activeCancellation)) _activeCancellation = null;
                _current = null;
            }
        }
    }
}
