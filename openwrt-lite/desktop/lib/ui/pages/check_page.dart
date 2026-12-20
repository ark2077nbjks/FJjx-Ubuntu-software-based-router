// 体检页：12 项配置体检结果（来自路由器端 check-config --json，与安装包版本比对）。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../glyphs.dart';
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
    if (state.state == null) {
      return PageScroll(
        children: [
          EmptyHint(
            glyph: AppGlyphs.cloudDownload,
            title: '基础组件未安装',
            desc: '请先到「概览」上传安装包并安装 OpenWrt Lite，再回来体检。',
            action: FilledButton(onPressed: () => onNavigate(0), child: const Text('去概览安装')),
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
            desc: '点击下面按钮在路由器上执行一次体检（grayrouter-owrt check-config --json）。',
            action: FilledButton.icon(
              onPressed: state.busy ? null : state.refresh,
              icon: GlyphIcon(AppGlyphs.refresh, size: 17),
              label: const Text('重新体检'),
            ),
          ),
        ],
      );
    }

    final tone = chk.ok ? GrTone.ok : (chk.fail > 0 ? GrTone.fail : GrTone.warn);
    final accent = grToneFg(context, tone);
    final title = chk.ok
        ? '配置足够，可以登录校园网'
        : (chk.fail > 0 ? '配置还不够，共 ${chk.fail} 项不足' : '有 ${chk.warn} 项提醒（不影响登录）');
    final sub = chk.ok
        ? (chk.warn > 0 ? '另有 ${chk.warn} 项提醒：不影响登录，但建议看一眼下面的建议。' : '所有检查项均通过。')
        : '请按每项下面的「修复建议」处理，改完后点右上角刷新重新体检。';
    final fill = Color.alphaBlend(accent.withValues(alpha: 0.14), SurfaceLevel.card.colorOf(cs));

    return PageScroll(
      children: [
        GrCard(
          radius: 30,
          padding: const EdgeInsets.all(20),
          fill: fill,
          child: Row(
            children: [
              GrIconBox(chk.ok ? AppGlyphs.verified : AppGlyphs.warning, accent, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyle.title3
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurface),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      sub,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 13),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        StatusPill('通过 ${chk.pass}', tone: GrTone.ok),
                        StatusPill('警告 ${chk.warn}', tone: GrTone.warn),
                        StatusPill('不足 ${chk.fail}', tone: GrTone.fail),
                        StatusPill('提示 ${chk.info}', tone: GrTone.info),
                        StatusPill('共 ${chk.items.length} 项', tone: GrTone.neutral),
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
            '路由器端 v${chk.ver} · 安装包 v${chk.expect.isEmpty ? (state.packageVersion.isEmpty ? '未知' : state.packageVersion) : chk.expect}',
            style: AppTextStyle.caption1.of(context).copyWith(color: cs.outline),
          ),
        ),
        for (final it in chk.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _ItemCard(item: it),
          ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text(
            '体检由路由器端 grayrouter-owrt check-config 执行；「不足」项会让结论变成配置不够用，「警告」只做提醒。',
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
  const _ItemCard({required this.item});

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
                  item.text,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 13),
                ),
                if (item.hint.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: GlyphIcon(AppGlyphs.bolt, size: 14, color: cs.warning),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '修复建议：${item.hint}',
                          style: AppTextStyle.footnote
                              .of(context)
                              .copyWith(color: cs.warning, height: 1.5, fontSize: 12.5),
                        ),
                      ),
                    ],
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
