// 通用组件：基于 prism_ui（与 FlClash 同一套设计系统）的卡片、胶囊、横幅、空态、确认框与等宽文本块。
import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import 'glyphs.dart';
import 'theme.dart';

export 'theme_tokens.dart' show GrTokens;

/// 语义色调：成功 / 警告 / 失败 / 信息 / 中性 / 主色。
enum GrTone { ok, warn, fail, info, neutral, primary }

({Color fg, Color bg}) grToneColors(BuildContext context, GrTone tone) {
  final t = GrTokens.of(context);
  return switch (tone) {
    GrTone.ok => (fg: t.onOkContainer, bg: t.okContainer),
    GrTone.warn => (fg: t.onWarnContainer, bg: t.warnContainer),
    GrTone.fail => (fg: t.onFailContainer, bg: t.failContainer),
    GrTone.info => (fg: t.onInfoContainer, bg: t.infoContainer),
    GrTone.primary => (fg: t.onPrimary, bg: t.primary),
    GrTone.neutral => (fg: t.textSecondary, bg: t.block),
  };
}

/// 色调对应的前景色（用于图标、强调文字）。
Color grToneFg(BuildContext context, GrTone tone) {
  final t = GrTokens.of(context);
  return switch (tone) {
    GrTone.ok => t.ok,
    GrTone.warn => t.warn,
    GrTone.fail => t.fail,
    GrTone.info => t.info,
    GrTone.primary => t.primary,
    GrTone.neutral => t.outline,
  };
}

/// 卡片投影：由主题令牌提供（深色更轻、浅色更淡）。
List<BoxShadow> grShadow(BuildContext context) {
  final t = GrTokens.of(context);
  return [
    BoxShadow(color: t.shadowColor, offset: const Offset(0, 8), blurRadius: 24),
  ];
}

/// 统一圆角卡片：实色主题卡片（16dp），可选点击；玻璃仅外层壳使用。
class GrCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? fill;
  final VoidCallback? onTap;
  final double radius;
  final Color? border;
  final bool glass;

  const GrCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.fill,
    this.onTap,
    this.radius = 16,
    this.border,
    this.glass = false,
  });

  @override
  Widget build(BuildContext context) {
    final t = GrTokens.of(context);
    final shape = AppShape.all(radius);
    final content = Padding(padding: padding, child: child);
    if (glass) {
      return LiquidGlass(
        style: LiquidGlassStyle.regular(context.colorScheme),
        borderRadius: BorderRadius.circular(radius),
        shadows: grShadow(context),
        child: content,
      );
    }
    final side = BorderSide(color: border ?? t.border, width: 1);
    final box = Container(
      decoration: ShapeDecoration(
        color: fill ?? t.card,
        shape: shape.copyWith(side: side),
        shadows: grShadow(context),
      ),
      child: onTap == null
          ? content
          : PressSurface(
              fill: const Color(0x00000000),
              shape: shape,
              onPressed: onTap,
              childFills: true,
              child: content,
            ),
    );
    return box;
  }
}

/// 统一内嵌块：比卡片深一层/浅一层的实色面（12dp），用于代码块、表单分组、列表底板。
class GrInset extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const GrInset({super.key, required this.child, this.padding = const EdgeInsets.all(12)});

  @override
  Widget build(BuildContext context) {
    final t = GrTokens.of(context);
    return Container(
      padding: padding,
      decoration: ShapeDecoration(
        color: t.inset,
        shape: AppShape.all(t.radiusInset).copyWith(side: BorderSide(color: t.border, width: 1)),
      ),
      child: child,
    );
  }
}

/// 状态胶囊（TonalChip，与 FlClash 的 "Running / Quality Good" 同款）。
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

/// 页面头部：标题 / 说明 / 右侧状态或操作。
class GrPageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const GrPageHeader({super.key, required this.title, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    final t = GrTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyle.title2.of(context, emphasized: true).copyWith(color: t.textPrimary),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: AppTextStyle.footnote.of(context).copyWith(color: t.textSecondary, height: 1.5),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 12),
            trailing!,
          ],
        ],
      ),
    );
  }
}

class PageScroll extends StatelessWidget {
  final List<Widget> children;

  /// 传了就加 `PageStorageKey(storageKey)`：切页回来滚动位置还在（路由自带 PageStorage）。
  final String? storageKey;
  const PageScroll({super.key, required this.children, this.storageKey});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: storageKey == null ? null : PageStorageKey<String>(storageKey!),
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 34),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

/// 32×32 的小图标按钮（卡片标题行用）：devices / system / wireless 三页共用（原三份重复的 _MiniIconButton）。
class GrMiniIconButton extends StatelessWidget {
  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onPressed;

  const GrMiniIconButton({super.key, required this.glyph, required this.tooltip, this.onPressed});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return SizedBox(
      width: 32,
      height: 32,
      child: IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        iconSize: 18,
        style: ButtonStyle.from(
          minimumSize: const Size.square(32),
          fixedSize: const Size.square(32),
          tapTargetSize: TapTargetSize.shrinkWrap,
          foregroundColor: cs.onSurfaceVariant,
        ),
        onPressed: onPressed,
        icon: GlyphIcon(glyph, size: 18),
      ),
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
      decoration: ShapeDecoration(color: t.bg, shape: AppShape.all(12)),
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
    final t = GrTokens.of(context);
    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: ShapeDecoration(
        color: t.inset,
        shape: AppShape.all(t.radiusInset).copyWith(side: BorderSide(color: t.border, width: 1)),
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
            color: t.textPrimary,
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


/// 右侧详情面板的内容区宿主：遮罩与面板只压在本宿主边界内（右侧内容区），左侧导航保持原样。
class SideSheetHost extends StatefulWidget {
  final Widget child;
  const SideSheetHost({super.key, required this.child});

  @override
  State<SideSheetHost> createState() => _SideSheetHostState();
}

class _SideSheetRequest {
  final String title;
  final WidgetBuilder builder;
  const _SideSheetRequest(this.title, this.builder);
}

class _SideSheetHostState extends State<SideSheetHost> {
  _SideSheetRequest? _request;
  Completer<void>? _done;

  Future<void> open(String title, WidgetBuilder builder) {
    final prev = _done;
    if (prev != null && !prev.isCompleted) prev.complete();
    final done = Completer<void>();
    setState(() {
      _request = _SideSheetRequest(title, builder);
      _done = done;
    });
    return done.future;
  }

  void close() {
    final done = _done;
    if (_request == null && done == null) return;
    if (mounted) {
      setState(() {
        _request = null;
        _done = null;
      });
    } else {
      _request = null;
      _done = null;
    }
    if (done != null && !done.isCompleted) done.complete();
  }

  @override
  void dispose() {
    final done = _done;
    _request = null;
    _done = null;
    if (done != null && !done.isCompleted) done.complete();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tk = GrTokens.of(context);
    final req = _request;
    return _SideSheetHostScope(
      host: this,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final sheetWidth = constraints.maxWidth < 420 ? constraints.maxWidth : 420.0;
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(child: widget.child),
              if (req != null) ...[
                Positioned.fill(
                  child: ModalBarrier(
                    dismissible: true,
                    onDismiss: close,
                    color: tk.sheetBarrier,
                    semanticsLabel: '关闭详情面板',
                  ),
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  bottom: 0,
                  width: sheetWidth,
                  child: CallbackShortcuts(
                    bindings: <ShortcutActivator, VoidCallback>{
                      const SingleActivator(LogicalKeyboardKey.escape): close,
                    },
                    child: Focus(
                      autofocus: true,
                      child: Container(
                        decoration: BoxDecoration(
                          color: tk.card,
                          borderRadius: const BorderRadius.horizontal(left: Radius.circular(16)),
                          border: Border(left: BorderSide(color: tk.border)),
                          boxShadow: grShadow(context),
                        ),
                        child: ClipRRect(
                          borderRadius: const BorderRadius.horizontal(left: Radius.circular(16)),
                          child: _GrDetailSheet(
                            title: req.title,
                            onClose: close,
                            child: Builder(builder: req.builder),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _SideSheetHostScope extends InheritedWidget {
  final _SideSheetHostState host;
  const _SideSheetHostScope({required this.host, required super.child});

  @override
  bool updateShouldNotify(_SideSheetHostScope oldWidget) => host != oldWidget.host;
}

/// 右侧滑出详情面板：内容区宿主内走自建面板（侧栏不变暗），宿主外回退 prism_ui showSheet。
/// 兜底：showSheet 抛异常 → 回退旧的居中对话框内容（保证功能不丢）。
Future<void> showGrDetailSheet({
  required BuildContext context,
  required String title,
  required WidgetBuilder builder,
}) async {
  final scope = context.getInheritedWidgetOfExactType<_SideSheetHostScope>();
  if (scope != null) {
    await scope.host.open(title, builder);
    return;
  }
  try {
    await showSheet<void>(
      context: context,
      builder: (_) => _GrDetailSheet(title: title, child: Builder(builder: builder)),
    );
  } catch (_) {
    if (!context.mounted) return;
    await showFloatingDialog<void>(
      context: context,
      child: Builder(
        builder: (ctx) => AlertDialog(
          title: title,
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('好')),
          ],
          child: SingleChildScrollView(child: builder(ctx)),
        ),
      ),
    );
  }
}

class _GrDetailSheet extends StatelessWidget {
  final String title;
  final Widget child;
  final VoidCallback? onClose;
  const _GrDetailSheet({required this.title, required this.child, this.onClose});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.title2.of(context, emphasized: true).copyWith(color: cs.onSurface),
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: onClose ?? () => Navigator.of(context).pop(),
                  icon: GlyphIcon(AppGlyphs.close, size: 18, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}
