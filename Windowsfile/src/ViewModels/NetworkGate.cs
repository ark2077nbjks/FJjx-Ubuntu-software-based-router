using System.Windows.Input;
using NetPanel.Services;

namespace NetPanel.ViewModels;

/// <summary>
/// 全局网络操作入口（PLAN §2 / F2）。所有改网络的操作统一走 <see cref="RunAsync"/>：
/// 进入拿锁（被占则立即拒绝、不排队），执行完在 finally 释放并复位状态；异常/取消都不漏放。
/// 不做自动超时释放（并发改网比卡住更危险），超时交给操作自身的取消令牌。
/// 锁内核与释放保证在 <see cref="NetworkGateCore.RunAsync"/>（无 WPF 依赖，测试项目直接覆盖）。
/// </summary>
public static class NetworkGate
{
    private static readonly NetworkGateCore Core = new();

    /// <summary>当前锁状态（灵动岛 F7 直接订阅它的 PropertyChanged）。</summary>
    public static NetworkGateState State { get; } = new();

    public static string? Current => Core.Current;
    public static bool IsBusy => Core.IsBusy;

    public static Task<bool> CancelCurrentAsync() => Task.Run(Core.CancelCurrent);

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

        var outcome = await Core.RunAsync(
            label,
            action,
            DateTime.Now,
            (enteredLabel, at) =>
            {
                State.Begin(enteredLabel, at);
                CommandManager.InvalidateRequerySuggested();
            },
            ex => AppPaths.Log($"[网络操作] {label} 异常: {ex.GetType().Name}: {ex.Message}"),
            cancellationToken);

        if (outcome.Ran)
        {
            State.End(label, outcome.Ok, outcome.Detail);
            CommandManager.InvalidateRequerySuggested();
        }
        return outcome;
    }
}
