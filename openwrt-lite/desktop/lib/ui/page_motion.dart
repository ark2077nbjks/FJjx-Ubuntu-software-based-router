// 页面切换动效（0.8.4.1）：FlClash 同款三档「无 / 平滑 / 淡出」。
//   平滑 = 手机/FlClash TabAnimation.slide：新旧页随页签顺序整幅同步滑动（300ms + Curves.easeOut）；
//          方向随导航布局：窄窗底部导航（手机布局）左右滑；桌面侧栏布局上下滑（沿侧栏顺序，新页从下/上进入）。
//   淡出 = FlClash TabAnimation.fade：旧页淡出、新页淡入交叉淡化（prism_ui fadeTabDuration 220ms + fadeTabCurve easeInOut）；
//   无   = 时长 0，瞬间切换（外壳不播放任何过渡，并向 prism_ui 注入 disableAnimations）。
// 结构恒定（AnimatedBuilder > FractionalTranslation > Opacity > child）：切换档位只改参数不改控件类型，
// 当前页子树（如设置页当前页签、滚动位置）不会被重建，页签状态不丢。
import 'package:flutter/widgets.dart';

import '../core/ui_prefs.dart';

class GrPageMotion extends StatelessWidget {
  final Animation<double> animation;

  /// 是否是「进场页」：由外壳按子页 key 是否等于目标页签下标给出（退场页走相反的位移/透明度）。
  final bool incoming;

  final MotionMode mode;

  /// 滑动轴（仅「平滑」档使用）：窄窗底部导航（手机布局）= 左右滑；桌面侧栏布局 = 上下滑。
  final Axis axis;

  /// +1：前往导航中更靠后的页签（横向布局从右进、纵向布局从下进）；-1：反之。
  final int direction;

  final Widget child;

  const GrPageMotion({
    super.key,
    required this.animation,
    required this.incoming,
    required this.mode,
    required this.axis,
    required this.direction,
    required this.child,
  });

  /// 与 FlClash 同款参数：kTabScrollDuration=300ms / Curves.easeOut；fadeTabDuration=220ms / Curves.easeInOut。
  static const Duration smoothDuration = Duration(milliseconds: 300);
  static const Duration fadeDuration = Duration(milliseconds: 220);
  static const Curve smoothCurve = Curves.easeOut;
  static const Curve fadeCurve = Curves.easeInOut;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final v = animation.value.clamp(0.0, 1.0).toDouble();
        // AnimatedSwitcher 的进场动画 0→1、退场动画 1→0；统一成「过渡正向进度」t（0→1）。
        final t = incoming ? v : 1.0 - v;
        var shift = 0.0;
        var opacity = 1.0;
        switch (mode) {
          case MotionMode.none:
            break;
          case MotionMode.smooth:
            final p = smoothCurve.transform(t);
            // 两页像 PageView 一样同步平移：进场页从 ±1 滑到 0，退场页从 0 滑到 ∓1。
            // axis 决定方向：左右（底部导航/手机布局）或上下（侧栏桌面布局）。
            shift = direction * (incoming ? 1.0 - p : -p);
          case MotionMode.fade:
            final p = fadeCurve.transform(t);
            opacity = incoming ? p : 1.0 - p;
        }
        return FractionalTranslation(
          translation: axis == Axis.horizontal ? Offset(shift, 0) : Offset(0, shift),
          child: Opacity(opacity: opacity, child: child),
        );
      },
    );
  }
}
