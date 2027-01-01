// 伪装组件配置区块（0.7.2 起并入组件页，不再单独一页）：
// 总开关 + 当前生效情况（grayrouter-owrt camo status）+ 四层原理说明。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../glyphs.dart';
import '../widgets.dart';

class CamoConfigSection extends StatelessWidget {
  final AppState state;

  const CamoConfigSection({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final st = state.state;
    final running = st?.camoRunning ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GrCard(
          radius: 28,
          padding: const EdgeInsets.all(20),
          onTap: state.busy
              ? null
              : () {
                  if (running) {
                    state.camoOff();
                  } else {
                    state.camoOn();
                  }
                },
          child: Row(
            children: [
              GrIconBox(AppGlyphs.vpn, running ? cs.primary : cs.outline, size: 50),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '伪装层总开关',
                          style: AppTextStyle.title3
                              .of(context, emphasized: true)
                              .copyWith(color: cs.onSurface),
                        ),
                        const SizedBox(width: 10),
                        StatusPill(running ? '运行中' : '已关闭', tone: running ? GrTone.ok : GrTone.warn),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              GrSwitch(
                value: running,
                semanticLabel: '伪装层总开关',
                onChanged: state.busy
                    ? null
                    : (v) {
                        if (v) {
                          state.camoOn();
                        } else {
                          state.camoOff();
                        }
                      },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionTitle(
          '当前生效情况',
          glyph: AppGlyphs.status,
          trailing: GrGlassIconButton(
            AppGlyphs.refresh,
            tooltip: '刷新伪装状态',
            onPressed: state.busy ? null : state.loadCamoStatus,
          ),
        ),
        GrCard(
          radius: 26,
          padding: const EdgeInsets.all(12),
          child: state.camoText == null
              ? Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    '正在读取伪装状态…',
                    style: AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant),
                  ),
                )
              : MonoBox(state.camoText!, maxHeight: 240),
        ),
        const SizedBox(height: 18),
        const SectionTitle('模块说明', glyph: AppGlyphs.layers),
        _LayerCard(
          rows: [
            (AppGlyphs.wrap, 'UA 改写（明文 HTTP UA）', '改写明文 HTTP 请求的 User-Agent（当前后端 ua2f）；HTTPS 不解密。'),
            (AppGlyphs.clock, 'TTL 统一', '统一出站 TTL，避免系统差异被识别。'),
            (AppGlyphs.shuffle, 'IPID 随机化', 'nftables 随机 IPID（仅未分片包）。'),
            (AppGlyphs.target, 'NTP 服务器 / 123 劫持', 'UDP 123 重定向到路由器，统一时间戳。'),
          ],
        ),
      ],
    );
  }
}

class _LayerCard extends StatelessWidget {
  final List<(Glyph, String, String)> rows;
  const _LayerCard({required this.rows});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: GlyphIcon(rows[i].$1, size: 18, color: cs.primary),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 196,
                    child: Text(
                      rows[i].$2,
                      style: AppTextStyle.subheadline
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurface, height: 1.4),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      rows[i].$3,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant, height: 1.55, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
