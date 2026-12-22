// 通用组件：基于 prism_ui（与 FlClash 同一套设计系统）的卡片、胶囊、横幅、空态、确认框与等宽文本块。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import 'glyphs.dart';

/// 语义色调：成功 / 警告 / 失败 / 信息 / 中性 / 主色。
enum GrTone { ok, warn, fail, info, neutral, primary }

({Color fg, Color bg}) grToneColors(BuildContext context, GrTone tone) {
  final c = context.colorScheme;
  return switch (tone) {
    GrTone.ok => (fg: c.onSuccessContainer, bg: c.successContainer),
    GrTone.warn => (fg: c.onWarningContainer, bg: c.warningContainer),
    GrTone.fail => (fg: c.onErrorContainer, bg: c.errorContainer),
    GrTone.info => (fg: c.onPrimaryContainer, bg: c.primaryContainer),
    GrTone.primary => (fg: c.onPrimary, bg: c.primary),
    GrTone.neutral => (fg: c.onSurfaceVariant, bg: c.surfaceContainerHighest),
  };
}

/// 色调对应的前景色（用于图标、强调文字）。
Color grToneFg(BuildContext context, GrTone tone) {
  final c = context.colorScheme;
  return switch (tone) {
    GrTone.ok => c.success,
    GrTone.warn => c.warning,
    GrTone.fail => c.error,
    GrTone.info => c.primary,
    GrTone.primary => c.primary,
    GrTone.neutral => c.outline,
  };
}

/// 卡片投影：FlClash 仪表盘同款的一层柔和阴影（深色下更轻）。
List<BoxShadow> grShadow(BuildContext context) {
  final dark = context.colorScheme.brightness == Brightness.dark;
  return dark
      ? const [
          BoxShadow(color: Color(0x30000000), offset: Offset(0, 8), blurRadius: 24),
        ]
      : const [
          BoxShadow(color: Color(0x14000000), offset: Offset(0, 8), blurRadius: 24),
        ];
}

/// 圆角大卡片（FlClash 仪表盘 32 dp 圆角、SurfaceLevel.card 填充）。
/// [onDetail] 非空时在右上角固定一个「>」玻璃小按钮（FlClash 内存卡同款），
/// 点击打开右侧详情面板；没有详情的卡不显示，避免误点。
class GrCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? fill;
  final VoidCallback? onTap;
  final VoidCallback? onDetail;
  final double radius;
  final Color? border;
  final bool glass;

  /// 是否按圆角裁剪内容（0.8.3.1：速度卡底层实时曲线要贴圆角边，FlClash 卡片 clipBehavior 同款）。
  /// 默认不裁剪，保持既有卡片观感；阴影画在裁剪层之外，不受影响。
  final bool clip;

  const GrCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.fill,
    this.onTap,
    this.onDetail,
    this.radius = 28,
    this.border,
    this.glass = false,
    this.clip = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final shape = AppShape.all(radius);
    final content = Padding(padding: padding, child: child);
    Widget wrapped = content;
    if (onDetail != null) {
      wrapped = Stack(
        children: [
          content,
          Positioned(
            top: 10,
            right: 8,
            child: MinIconButtonTheme(
              child: IconButton(
                tooltip: '查看详情',
                onPressed: onDetail,
                icon: GlyphIcon(AppGlyphs.chevronForward, size: 15),
              ),
            ),
          ),
        ],
      );
    }
    // 0.8.4：设置 → 外观 关闭液态玻璃时（LiquidGlassScope.enabled=false），
    // 玻璃卡退回普通实色卡，观感与普通 GrCard 一致。
    if (glass && LiquidGlassScope.of(context)) {
      return LiquidGlass(
        style: LiquidGlassStyle.regular(cs),
        borderRadius: BorderRadius.circular(radius),
        shadows: grShadow(context),
        child: wrapped,
      );
    }
    final side = border == null
        ? BorderSide.none
        : BorderSide(color: border!, width: 1);
    Widget inner = onTap == null
        ? wrapped
        : PressSurface(
            fill: const Color(0x00000000),
            shape: shape,
            onPressed: onTap,
            childFills: true,
            child: wrapped,
          );
    if (clip) {
      inner = ClipRRect(borderRadius: BorderRadius.circular(radius), child: inner);
    }
    final box = Container(
      decoration: ShapeDecoration(
        color: fill ?? SurfaceLevel.card.colorOf(cs),
        shape: shape.copyWith(side: side),
        shadows: grShadow(context),
      ),
      child: inner,
    );
    return box;
  }
}

/// 状态胶囊（TonalChip，与 FlClash 的 "Running / Quality Good" 同款）。
/// FlClash 内存卡同款分段进度条：整圆角、8 高、分段间 2px 间隔，
/// 数值变化时按整百分比做 250ms Easing.standard 动画（与 FlClash _MemoryBar 一致）。
class GrBar extends StatelessWidget {
  final List<({int kb, Color color})> segments;

  const GrBar({super.key, required this.segments});

  static const double _gap = 2;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    // 动画关闭（设置 → 外观「关闭」/ 系统减少动态效果）时进度条直接跳到新值。
    final dur = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 250);
    final total = segments.fold<int>(0, (sum, s) => sum + (s.kb > 0 ? s.kb : 0));
    Widget bar;
    if (total <= 0) {
      bar = ColoredBox(color: cs.surfaceContainerHighest);
    } else {
      bar = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, s) in segments.indexed) ...[
            if (i > 0)
              AnimatedContainer(
                duration: dur,
                curve: Easing.standard,
                width: s.kb > 0 && segments.take(i).any((p) => p.kb > 0) ? _gap : 0,
              ),
            TweenAnimationBuilder<double>(
              // 整百分比：两次轮询之间的微小漂移不会反复重放动画。
              tween: Tween(end: ((s.kb > 0 ? s.kb : 0) * 100 / total).roundToDouble()),
              duration: dur,
              curve: Easing.standard,
              builder: (_, percent, child) => Expanded(
                flex: (percent * 100).round(),
                child: child!,
              ),
              child: ColoredBox(color: s.color),
            ),
          ],
        ],
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(height: 8, child: bar),
    );
  }
}

class StatusPill extends StatelessWidget {
  final String label;
  final GrTone tone;
  final Glyph? glyph;

  const StatusPill(this.label, {super.key, this.tone = GrTone.neutral, this.glyph});

  @override
  Widget build(BuildContext context) {
    final t = grToneColors(context, tone);
    final chip = TonalChip(label: label, color: t.bg, foregroundColor: t.fg);
    if (glyph == null) return chip;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [GlyphIcon(glyph!, size: 14, color: t.fg), chip],
    );
  }
}

/// FlClash 同款开关尺寸包装：Switch 的按下伸缩会画到轨道外，不限制高度会把整行撑高。
class GrSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  const GrSwitch({super.key, required this.value, this.onChanged, this.semanticLabel});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: Switch.trackWidth,
      height: Switch.trackHeight,
      child: OverflowBox(
        maxWidth: double.infinity,
        maxHeight: double.infinity,
        child: Switch(value: value, onChanged: onChanged, semanticLabel: semanticLabel),
      ),
    );
  }
}

/// FlClash 顶栏/区块同款液态玻璃图标按钮（TonalButtonTheme(glass: true) + IconButton）。
class GrGlassIconButton extends StatelessWidget {
  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onPressed;
  final TonalButtonSize size;

  const GrGlassIconButton(
    this.glyph, {
    super.key,
    required this.tooltip,
    this.onPressed,
    this.size = TonalButtonSize.compact,
  });

  @override
  Widget build(BuildContext context) {
    return TonalButtonTheme(
      glass: true,
      size: size,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: GlyphIcon(glyph, fill: 1),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  final Glyph? glyph;

  const SectionTitle(this.text, {super.key, this.trailing, this.glyph});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 10),
      child: Row(
        children: [
          if (glyph != null)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GlyphIcon(glyph!, size: 16, color: cs.onSurfaceVariant),
            ),
          Expanded(
            child: Text(
              text,
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 页面滚动内容距窗口底部的留白。
/// 宽窗无底部导航，沿用 34；窄窗（<600px）底部有 FlClash 同款悬浮液态玻璃 dock，
/// 取 NavigationDock.insetOf（dock 高 62 + 底边距 21）再加 8，让最后一项能滚到 dock 上方。
double grPageBottomInset(BuildContext context) {
  if (!ViewScope.isMobileOf(context)) return 34;
  return NavigationDock.insetOf(context) + 8;
}

class PageScroll extends StatelessWidget {
  final List<Widget> children;
  const PageScroll({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 6, 28, grPageBottomInset(context)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

class GrIconBox extends StatelessWidget {
  final Glyph glyph;
  final Color color;
  final double size;

  const GrIconBox(this.glyph, this.color, {super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: color.withValues(alpha: 0.16),
        shape: AppShape.all(size * 0.3),
      ),
      child: GlyphIcon(glyph, size: size * 0.5, color: color),
    );
  }
}

class EmptyHint extends StatelessWidget {
  final Glyph glyph;
  final String title;
  final String desc;
  final Widget? action;

  const EmptyHint({
    super.key,
    required this.glyph,
    required this.title,
    required this.desc,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return GrCard(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 42),
      child: Column(
        children: [
          GrIconBox(glyph, cs.primary, size: 64),
          const SizedBox(height: 18),
          Text(
            title,
            style: AppTextStyle.title3
                .of(context, emphasized: true)
                .copyWith(color: cs.onSurface),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: Text(
              desc,
              textAlign: TextAlign.center,
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant, height: 1.55),
            ),
          ),
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    );
  }
}

class InfoBanner extends StatelessWidget {
  final String text;
  final GrTone tone;
  final Glyph glyph;

  const InfoBanner(
    this.text, {
    super.key,
    this.tone = GrTone.warn,
    this.glyph = AppGlyphs.warning,
  });

  @override
  Widget build(BuildContext context) {
    final t = grToneColors(context, tone);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: ShapeDecoration(color: t.bg, shape: AppShape.all(18)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: GlyphIcon(glyph, size: 17, color: t.fg),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: t.fg, height: 1.5, fontSize: 12.8),
            ),
          ),
        ],
      ),
    );
  }
}

/// 等宽只读文本块（日志、诊断、体检、原理说明）。
class MonoBox extends StatelessWidget {
  final String text;
  final double maxHeight;

  const MonoBox(this.text, {super.key, this.maxHeight = 380});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: ShapeDecoration(
        color: SurfaceLevel.inset.colorOf(cs),
        shape: AppShape.all(18),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: SelectableText(
          text,
          style: TextStyle(
            fontFamily: 'JetBrainsMono',
            fontFamilyFallback: const ['Consolas', 'Cascadia Mono', 'Courier New'],
            fontSize: 12.5,
            height: 1.6,
            color: cs.onSurface.withValues(alpha: 0.9),
          ),
        ),
      ),
    );
  }
}

GrTone checkTone(String status) {
  switch (status) {
    case 'pass':
      return GrTone.ok;
    case 'warn':
      return GrTone.warn;
    case 'fail':
      return GrTone.fail;
    default:
      return GrTone.info;
  }
}

Glyph checkGlyph(String status) {
  switch (status) {
    case 'pass':
      return AppGlyphs.checkCircle;
    case 'warn':
      return AppGlyphs.warning;
    case 'fail':
      return AppGlyphs.error;
    default:
      return AppGlyphs.info;
  }
}

String checkStatusCn(String status) {
  switch (status) {
    case 'pass':
      return '通过';
    case 'warn':
      return '警告';
    case 'fail':
      return '不足';
    default:
      return '提示';
  }
}

/// iOS 27 风格确认框（prism_ui AlertDialog，开启液态玻璃后自动为玻璃面板）。
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确认',
  bool danger = false,
}) async {
  final r = await showFloatingDialog<bool>(
    context: context,
    child: Builder(
      builder: (ctx) => AlertDialog(
        title: title,
        destructive: danger,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14),
        ),
      ),
    ),
  );
  return r ?? false;
}

/// 顶部 iOS 风格通知横幅（成功/错误）。
void showGrBanner(BuildContext context, String text, {bool error = false}) {
  BannerHost.maybeOf(context)?.show(
    text,
    level: error ? BannerLevel.error : BannerLevel.success,
  );
}
