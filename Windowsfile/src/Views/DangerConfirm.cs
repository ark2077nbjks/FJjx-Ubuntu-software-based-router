using System.Windows;
using NetPanel.ViewModels;

namespace NetPanel.Views;

/// <summary>
/// 确认弹窗统一入口（PLAN §3 / F3）。
/// A：会断网/断连，用三段确认对话框（影响 → 勾选「我知道会断网」→ 执行），默认「取消」。
/// B：影响部分设备，单步确认，默认「取消」。
/// C：只读，不确认（调用方直接执行）。
/// </summary>
public static class DangerConfirm
{
    /// <summary>B 类单步确认，默认「取消」。</summary>
    public static bool AskB(Window? owner, string title, string what)
    {
        var text = what + "\n\n确定继续？";
        return owner is null
            ? MessageBox.Show(text, title, MessageBoxButton.YesNo, MessageBoxImage.Warning, MessageBoxResult.No) == MessageBoxResult.Yes
            : MessageBox.Show(owner, text, title, MessageBoxButton.YesNo, MessageBoxImage.Warning, MessageBoxResult.No) == MessageBoxResult.Yes;
    }

    /// <summary>A 类三段确认，默认「取消」；forecast 写预计断网时长（拿不准写「可能断网约 1 分钟」）。
    /// 不断网的 A 类可传 confirmText，如「我知道这会改动网络配置」。</summary>
    public static bool AskA(Window? owner, string title, string impact, string forecast, string confirmText = "我知道这会断开网络")
    {
        var text = impact;
        if (!string.IsNullOrWhiteSpace(forecast)) text += "\n\n预计断网时长：" + forecast;
        var dlg = new ConfirmDangerDialog
        {
            Title = title,
            ImpactText = text,
            ConfirmText = confirmText,
        };
        if (owner is not null) dlg.Owner = owner;
        return dlg.ShowDialog() == true;
    }

    /// <summary>
    /// A 类统一入口：先三段确认，再进全局网络锁执行（被占即拒绝、不排队，finally 必释放）。
    /// 返回 null 表示用户在确认阶段取消；返回值 Ran=false 表示锁被占用，调用方只提示、不再执行。
    /// </summary>
    public static async Task<NetworkGateOutcome?> RunAAsync(
        Window? owner, string title, string impact, string forecast,
        string confirmText, Func<CancellationToken, Task<(bool Ok, string Detail)>> action)
    {
        if (!AskA(owner, title, impact, forecast, confirmText)) return null;
        return await NetworkGate.RunAsync(title, action);
    }
}
