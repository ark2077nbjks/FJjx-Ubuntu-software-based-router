// 体检页（0.9.0.1）：12 项配置体检结果 —— 结论式摘要 + 逐项一句人话 + 唯一动作按钮。
// 路由器端仍执行 check-config --json（不改路由器端）；本页只按 id/status 做呈现层映射（见 core/guide.dart）。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/guide.dart';
import '../../core/models.dart';
import '../glyphs.dart';
import '../guide_actions.dart';
import '../widgets.dart';

class CheckPage extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;

  const CheckPage({super.key, required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    if (!state.connected) {
      return const PageScroll(
        children: [
          EmptyHint(glyph: AppGlyphs.wifiOff, title: '尚未连接路由器', desc: '连接成功后才会显示配置体检结果。'),
        ],
      );
    }
    final st = state.state;
    if (st == null) {
      return PageScroll(
        children: [
          EmptyHint(
            glyph: AppGlyphs.cloudDownload,
            title: '基础组件未安装',
            desc: '请先到「仪表盘」上传安装包并安装 OpenWrt Lite，再回来体检。',
            action: FilledButton(onPressed: () => onNavigate(0), child: const Text('去仪表盘安装')),
          ),
        ],
      );
    }
    final cs = context.colorScheme;
    final chk = state.check;
    if (chk == null) {
      return PageScroll(
        children: [
          EmptyHint(
            glyph: AppGlyphs.verified,
            title: '暂无体检结果',
            desc: '体检只读，不改路由器配置。点下面按钮在路由器上执行一次体检。',
            action: FilledButton.icon(
              onPressed: state.busy ? null : state.refresh,
              icon: GlyphIcon(AppGlyphs.refresh, size: 17),
              label: const Text('重新体检'),
            ),
          ),
        ],
      );
    }

    final summary = summarizeCheck(chk, st: st);
    final tone = switch (summary.tone) {
      GuideTone.ok => GrTone.ok,
      GuideTone.fail => GrTone.fail,
      GuideTone.info => GrTone.info,
      _ => GrTone.warn,
    };
    final accent = grToneFg(context, tone);
    final fill = Color.alphaBlend(accent.withValues(alpha: 0.14), SurfaceLevel.card.colorOf(cs));
    final items = sortCheckItems(chk.items);
    final routerVer = chk.ver.isEmpty ? '—' : chk.ver;
    final pkgVer = chk.expect.isNotEmpty
        ? chk.expect
        : (state.packageVersion.isEmpty ? '未知' : state.packageVersion);

    return PageScroll(
      children: [
        GrCard(
          radius: 30,
          padding: const EdgeInsets.all(20),
          fill: fill,
          child: Row(
            children: [
              GrIconBox(summary.tone == GuideTone.ok ? AppGlyphs.verified : AppGlyphs.warning, accent, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      summary.title,
                      style: AppTextStyle.title3
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurface),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      summary.sub,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 13),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        StatusPill('通过 ${summary.passCount}', tone: GrTone.ok),
                        StatusPill('警告 ${summary.warnCount}', tone: GrTone.warn),
                        StatusPill('不足 ${summary.failCount}', tone: GrTone.fail),
                        StatusPill('提示 ${summary.infoCount}', tone: GrTone.info),
                        StatusPill('共 ${summary.total} 项', tone: GrTone.neutral),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              TonalButton(
                size: TonalButtonSize.section,
                glyph: AppGlyphs.refresh,
                label: '重新体检',
                onPressed: state.busy ? null : state.refresh,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        SectionTitle(
          '逐项结果',
          glyph: AppGlyphs.status,
          trailing: Text(
            '路由器端 v$routerVer · 安装包 v$pkgVer',
            style: AppTextStyle.caption1.of(context).copyWith(color: cs.outline),
          ),
        ),
        for (final it in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _ItemCard(
              item: it,
              guide: guideForCheckItem(it, st: st),
              busy: state.busy,
              onAction: (a) => runGuideAction(context, state, a, navigate: onNavigate),
            ),
          ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text(
            '体检只读，不改路由器配置；「不足」会让结论变成配置不够用，「警告」只做提醒。',
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.outline, height: 1.55),
          ),
        ),
      ],
    );
  }
}

class _ItemCard extends StatelessWidget {
  final CheckItem item;
  final CheckItemGuide guide;
  final bool busy;
  final Future<void> Function(GuideAction action) onAction;

  const _ItemCard({
    required this.item,
    required this.guide,
    required this.busy,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tone = checkTone(item.status);
    final accent = grToneFg(context, tone);
    return GrCard(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(16, 14, 18, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GrIconBox(checkGlyph(item.status), accent, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      item.name,
                      style: AppTextStyle.subheadline
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurface),
                    ),
                    StatusPill(checkStatusCn(item.status), tone: tone),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  guide.text,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 13),
                ),
                if (guide.hasAction) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TonalButton(
                      size: TonalButtonSize.section,
                      glyph: guideActionGlyph(guide.action),
                      label: guide.buttonLabel,
                      onPressed: busy ? null : () => onAction(guide.action),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
