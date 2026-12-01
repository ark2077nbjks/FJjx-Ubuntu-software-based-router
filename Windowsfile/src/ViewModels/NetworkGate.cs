using System.ComponentModel;
using System.Runtime.CompilerServices;
using System.Windows.Input;
using NetPanel.Services;

namespace NetPanel.ViewModels;

/// <summary>
/// 网络操作锁的纯逻辑内核（不依赖 WPF，可在测试项目里直接测）。
/// 进入即占用、被占用就拒绝（不排队）；Exit 释放。记录当前操作名与开始时间。
/// </summary>
public sealed class NetworkGateCore
{
    private readonly object _sync = new();
    private string? _current;
    private DateTime _startedAt;

    public string? Current { get { lock (_sync) return _current; } }
    public DateTime StartedAt { get { lock (_sync) return _startedAt; } }
    public bool IsBusy { get { lock (_sync) return _current is not null; } }

    public bool TryEnter(string label, DateTime now)
    {
        lock (_sync)
        {
            if (_current is not null) return false;
            _current = string.IsNullOrWhiteSpace(label) ? "网络操作" : label;
            _startedAt = now;
            return true;
        }
    }

    public void Exit()
    {
        lock (_sync) _current = null;
    }
}

/// <summary>网络锁的当前状态（给灵动岛 F7 绑定）。单例长生命周期对象，订阅它不会泄漏。</summary>
public sealed class NetworkGateState : INotifyPropertyChanged
{
    public event PropertyChangedEventHandler? PropertyChanged;
    private void Set<T>(ref T field, T value, [CallerMemberName] string? name = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return;
        field = value;
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
    }

    private bool _isBusy;
    public bool IsBusy { get => _isBusy; private set => Set(ref _isBusy, value); }

    private string _label = "";
    public string Label { get => _label; private set => Set(ref _label, value); }

    private DateTime _startedAt;
    public DateTime StartedAt { get => _startedAt; private set => Set(ref _startedAt, value); }

    private string _lastLabel = "";
    public string LastLabel { get => _lastLabel; private set => Set(ref _lastLabel, value); }

    private bool _lastOk;
    public bool LastOk { get => _lastOk; private set => Set(ref _lastOk, value); }

    private string _lastDetail = "";
    public string LastDetail { get => _lastDetail; private set => Set(ref _lastDetail, value); }

    internal void Begin(string label, DateTime at) { Label = label; StartedAt = at; IsBusy = true; }
    internal void End(string label, bool ok, string detail) { IsBusy = false; LastLabel = label; LastOk = ok; LastDetail = detail; }
}

/// <summary>一次网络操作的结果：Ran=false 表示锁被占用、未执行。</summary>
public readonly record struct NetworkGateOutcome(bool Ran, bool Ok, string Detail);

/// <summary>
/// 全局网络操作入口（PLAN §2 / F2）。所有改网络的操作统一走 <see cref="RunAsync"/>：
/// 进入拿锁（被占则立即拒绝、不排队），执行完在 finally 释放并复位状态；异常/取消都不漏放。
/// 不做自动超时释放（并发改网比卡住更危险），超时交给操作自身的取消令牌。
/// </summary>
public static class NetworkGate
{
    private static readonly NetworkGateCore Core = new();

    /// <summary>当前锁状态（灵动岛 F7 直接订阅它的 PropertyChanged）。</summary>
    public static NetworkGateState State { get; } = new();

    public static string? Current => Core.Current;
    public static bool IsBusy => Core.IsBusy;

    public static bool TryEnter(string label)
    {
        if (!Core.TryEnter(label, DateTime.Now)) return false;
        State.Begin(Core.Current ?? label, Core.StartedAt);
        CommandManager.InvalidateRequerySuggested();
        return true;
    }

    public static void Exit()
    {
        Core.Exit();
        CommandManager.InvalidateRequerySuggested();
    }

    /// <summary>
    /// 统一执行入口：拿锁 → 执行 → finally 释放。
    /// 返回 Ran=false（锁被占）时 Detail 是「正在执行：xxx」，调用方应直接提示、不要执行。
    /// </summary>
    public static async Task<NetworkGateOutcome> RunAsync(
        string label,
        Func<CancellationToken, Task<(bool Ok, string Detail)>> action,
        CancellationToken cancellationToken = default)
    {
        if (action is null) throw new ArgumentNullException(nameof(action));
        if (!TryEnter(label))
            return new NetworkGateOutcome(false, false, "正在执行：" + (Current ?? "网络操作"));

        var ok = false;
        var detail = "";
        try
        {
            var result = await action(cancellationToken);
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
            AppPaths.Log($"[网络操作] {label} 异常: {ex.GetType().Name}: {ex.Message}");
            detail = ex.Message;
            return new NetworkGateOutcome(true, false, detail);
        }
        finally
        {
            State.End(label, ok, detail);
            Exit();
        }
    }
}
