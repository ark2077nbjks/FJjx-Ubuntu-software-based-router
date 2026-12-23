// 卡片右侧详情面板（0.7.1）：FlClash 仪表盘同款交互 ——
// 点击卡片右上角 > 后，仪表盘压上黑色 45% 遮罩（250ms 渐入），
// 液态玻璃详情面板从右侧滑入（easeOutCubic 250ms）；导航栏不遮不暗。
// 窄窗口（<600px，底部导航模式）自动改为底部升起面板（FlClash 手机端逻辑）。
// 关闭：× / 点遮罩 / ESC / 再点一次 >。
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import 'glyphs.dart';
import 'widgets.dart';

/// 挂在仪表盘 Stack 顶层的常驻图层：监听 AppState.detail（ValueNotifier）。
/// 开：置 spec → 滑入动画；关：置 null → 滑出动画完成后卸载内容。
/// 面板内容每次 build 时调用 spec.build()，随轮询实时刷新。
class DetailLayer extends StatefulWidget {
  final AppState state;

  const DetailLayer({super.key, required this.state});

  @override
  State<DetailLayer> createState() => _DetailLayerState();
}

class _DetailLayerState extends State<DetailLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
    value: widget.state.detail.value != null ? 1 : 0,
  );
  late final CurvedAnimation _a = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  GrDetailSpec? _spec;

  @override
  void initState() {
    super.initState();
    widget.state.detail.addListener(_onDetailChanged);
    widget.state.traffic.addListener(_onTraffic);
    _spec = widget.state.detail.value;
  }

  @override
  void didUpdateWidget(covariant DetailLayer old) {
    super.didUpdateWidget(old);
    if (!identical(widget.state, old.state)) {
      old.state.detail.removeListener(_onDetailChanged);
      old.state.traffic.removeListener(_onTraffic);
      widget.state.detail.addListener(_onDetailChanged);
      widget.state.traffic.addListener(_onTraffic);
      _spec = widget.state.detail.value;
    }
  }

  /// 0.8.4 起：滑入/收回时长跟随 设置 → 外观 的动画档位（基准 250ms；「无」→ 0ms）。
  Duration get _motion => widget.state.uiPrefs.scale(const Duration(milliseconds: 250));

  void _onDetailChanged() {
    final s = widget.state.detail.value;
    final d = _motion;
    if (s != null) {
      setState(() => _spec = s);
      _c.duration = d;
      if (d == Duration.zero) {
        _c.value = 1;
      } else {
        _c.forward();
      }
    } else if (_spec != null) {
      _c.duration = d;
      if (d == Duration.zero) {
        // 关闭动画：直接收回并卸载内容。
        _c.value = 0;
        setState(() => _spec = null);
        return;
      }
      // 先播放收回动画，结束后再卸载内容（内容在动画期间保持可见）。
      _c.reverse().whenComplete(() {
        if (mounted) setState(() => _spec = null);
      });
    }
  }

  /// 0.8.3.1：流量采样（1Hz）只刷新已展开的详情面板（速度详情的「实时速率」随曲线走）。
  void _onTraffic() {
    if (mounted && _spec != null) setState(() {});
  }

  void _close() => widget.state.closeDetail();

  @override
  void dispose() {
    widget.state.detail.removeListener(_onDetailChanged);
    widget.state.traffic.removeListener(_onTraffic);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = _spec;
    if (spec == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: _a,
      builder: (context, _) {
        final t = _a.value;
        return LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            final narrow = w < 600;
            // 桌面端：右侧滑出，宽 = 窗口 45%（320~420 之间）；
            // 窄窗：底部升起，高约 62%。
            final panelW = narrow ? w : (w * 0.45).clamp(320.0, 420.0);
            final panelH = narrow ? (w * 0.62).clamp(380.0, 520.0) : double.infinity;
            Widget panel = _PanelBody(spec: spec, onClose: _close);
            panel = SizedBox(
              width: panelW,
              height: panelH,
              child: panel,
            );
            panel = FractionalTranslation(
              translation: narrow ? Offset(0, 1 - t) : Offset(1 - t, 0),
              child: panel,
            );
            return Stack(
              children: [
                // 遮罩：黑色 45%，随动画渐入渐出；点按或 ESC 收回。
                Positioned.fill(
                  child: Opacity(
                    opacity: 0.45 * t,
                    child: ColoredBox(
                      color: const Color(0xFF000000),
                      child: Focus(
                        autofocus: true,
                        onKeyEvent: (node, ev) {
                          if (ev is KeyDownEvent &&
                              ev.logicalKey == LogicalKeyboardKey.escape) {
                            _close();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _close,
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment:
                      narrow ? Alignment.bottomCenter : Alignment.centerRight,
                  child: Padding(
                    padding: narrow
                        ? EdgeInsets.zero
                        : const EdgeInsets.fromLTRB(0, 10, 10, 10),
                    child: panel,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _PanelBody extends StatelessWidget {
  final GrDetailSpec spec;
  final VoidCallback onClose;

  const _PanelBody({required this.spec, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final sections = spec.build();
    return GrCard(
      glass: true,
      radius: 24,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 10, 0),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GlyphIcon(
                    AppGlyphs.info,
                    size: 18,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                Expanded(
                  child: Text(
                    spec.title,
                    style: AppTextStyle.title3
                        .of(context, emphasized: true)
                        .copyWith(color: cs.onSurface),
                  ),
                ),
                MinIconButtonTheme(
                  child: IconButton(
                    tooltip: '关闭详情',
                    onPressed: onClose,
                    icon: GlyphIcon(AppGlyphs.close, size: 18),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Container(
              height: 0.5,
              margin: const EdgeInsets.symmetric(horizontal: 22),
              color: cs.outline.withValues(alpha: 0.25),
            ),
          ),
          if (spec.action != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
              child: TonalButtonTheme(
                size: TonalButtonSize.section,
                child: FilledButton.icon(
                  onPressed: spec.action!.onTap,
                  icon: GlyphIcon(AppGlyphs.target, size: 17),
                  label: Text(spec.action!.label),
                ),
              ),
            ),
          ],
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 6, 22, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, sec) in sections.indexed) ...[
                    if (i > 0) const SizedBox(height: 14),
                    SectionTitle(sec.title),
                    _SectionBox(rows: sec.rows),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionBox extends StatelessWidget {
  final List<GrDetailRow> rows;

  const _SectionBox({required this.rows});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: ShapeDecoration(
        color: SurfaceLevel.inset.colorOf(cs),
        shape: AppShape.all(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: 12),
            _RowBody(row: r),
          ],
        ],
      ),
    );
  }
}

class _RowBody extends StatelessWidget {
  final GrDetailRow row;

  const _RowBody({required this.row});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final pct = row.percent?.clamp(0.0, 100.0);
    Widget? bar;
    if (pct != null) {
      final v = pct.round();
      bar = Padding(
        padding: const EdgeInsets.only(top: 6),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 6,
            child: Row(
              children: [
                Expanded(flex: v, child: ColoredBox(color: cs.primary)),
                Expanded(
                  flex: 100 - v,
                  child: ColoredBox(color: cs.surfaceContainerHighest),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                row.label,
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ),
            Text(
              row.value,
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: cs.onSurface),
            ),
          ],
        ),
        ?bar,
        if (row.note != null && row.note!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            row.note!,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant, fontSize: 12, height: 1.4),
          ),
        ],
      ],
    );
  }
}
