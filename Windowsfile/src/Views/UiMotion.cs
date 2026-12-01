using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Animation;

namespace NetPanel.Views;

/// <summary>
/// 动效基础（PLAN §1 / F4）。时长与曲线按设计令牌 motion：按下 50、悬停 100、状态 150、进入 200、Toast 250 ms。
/// 细节（页面切换/骨架屏）等 D3 稿再定；系统关闭动画时只做淡入淡出（SystemParameters.ClientAreaAnimation=false 时直接显示）。
/// </summary>
public static class UiMotion
{
    public const int PressMs = 50;
    public const int HoverMs = 100;
    public const int StateMs = 150;
    public const int EnterMs = 200;
    public const int ToastMs = 250;

    public static bool AnimationEnabled => SystemParameters.ClientAreaAnimation;

    /// <summary>进入动画：淡入 + 轻微上移（8~12px）。用于页面/卡片加载。</summary>
    public static void Enter(FrameworkElement element, double offsetY = 10)
    {
        if (element is null) return;
        var ease = new CubicEase { EasingMode = EasingMode.EaseOut };

        // 减少动效：系统关闭动画时只保留淡入淡出，去掉位移（PLAN §1）。
        element.Opacity = 0;
        var fadeMs = AnimationEnabled ? EnterMs : 120;
        element.BeginAnimation(UIElement.OpacityProperty,
            new DoubleAnimation(0, 1, new Duration(TimeSpan.FromMilliseconds(fadeMs))) { EasingFunction = ease });

        if (AnimationEnabled)
        {
            var translate = new TranslateTransform(0, offsetY);
            element.RenderTransform = translate;
            translate.BeginAnimation(TranslateTransform.YProperty,
                new DoubleAnimation(offsetY, 0, new Duration(TimeSpan.FromMilliseconds(EnterMs))) { EasingFunction = ease });
        }
        else
        {
            element.RenderTransform = Transform.Identity;
        }
    }
}
