using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;

namespace NetPanel.Views;

/// <summary>
/// 窗口背景材质（PLAN §1 / F4）：用 DWM P/Invoke 自写，不加 NuGet。
/// Win11 22H2+ 尝试 Mica；Win10 或不支持返回 false，调用方保持实色（不 AllowsTransparency、不做毛玻璃）。
/// 细节（半透明面板、描边、阴影）等 D3 设计稿再定。
/// </summary>
public static class WindowBackdrop
{
    private const int DwmwaUseImmersiveDarkMode = 20;
    private const int DwmwaSystemBackdropType = 38;
    private const int DwmSbtMainWindow = 2;   // Mica

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    /// <summary>按系统外观同步标题栏深色模式。DWM 不支持或调用失败时静默返回。</summary>
    public static void ApplyTitleBarTheme(Window window, bool isLightTheme)
    {
        try
        {
            var hwnd = new WindowInteropHelper(window).Handle;
            if (hwnd == IntPtr.Zero) return;

            var enabled = isLightTheme ? 0 : 1;
            _ = DwmSetWindowAttribute(hwnd, DwmwaUseImmersiveDarkMode, ref enabled, sizeof(int));
        }
        catch
        {
            // 标题栏外观失败不应影响窗口启动或主题切换。
        }
    }
    /// <summary>尝试给窗口加 Mica。成功返回 true；Win10/不支持返回 false（调用方用实色）。</summary>
    public static bool TryApplyMica(Window window)
    {
        try
        {
            if (Environment.OSVersion.Version.Build < 22621) return false;   // Win11 22H2 起才有 SYSTEMBACKDROP_TYPE
            var hwnd = new WindowInteropHelper(window).Handle;
            if (hwnd == IntPtr.Zero) return false;
            var type = DwmSbtMainWindow;
            return DwmSetWindowAttribute(hwnd, DwmwaSystemBackdropType, ref type, sizeof(int)) == 0;
        }
        catch
        {
            return false;
        }
    }
}
