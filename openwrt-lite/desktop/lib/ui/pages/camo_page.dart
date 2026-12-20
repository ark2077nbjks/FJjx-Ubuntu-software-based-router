// 伪装页：总开关 + 当前生效情况（grayrouter-owrt camo status）+ 原理说明。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../glyphs.dart';
import '../widgets.dart';

class CamoPage extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;

  const CamoPage({super.key, required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    if (!state.connected) {
      return const PageScroll(
        children: [
          EmptyHint(glyph: AppGlyphs.wifiOff, title: '尚未连接路由器', desc: '连接成功后才会显示伪装组件状态。'),
        ],
      );
    }
    final cs = context.colorScheme;
    final st = state.state;
    if (st == null) {
      return PageScroll(
        children: [
          EmptyHint(
            glyph: AppGlyphs.cloudDownload,
            title: '基础组件未安装',
            desc: '请先到「概览」上传安装包并安装 OpenWrt Lite。',
            action: FilledButton(onPressed: () => onNavigate(0), child: const Text('去概览安装')),
          ),
        ],
      );
    }
    final installed = st.camoInstalled;
    final running = st.camoRunning;
    final camoInfo = state.components.where((c) => c.id == 'camo').toList();
    final supported = camoInfo.isEmpty || camoInfo.first.supported;
    final reason = camoInfo.isEmpty ? '' : camoInfo.first.reason;

    return PageScroll(
      children: [
        if (!installed)
          GrCard(
            radius: 28,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    GrIconBox(AppGlyphs.vpn, cs.outline, size: 50),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '伪装组件未安装',
                            style: AppTextStyle.title3
                                .of(context, emphasized: true)
                                .copyWith(color: cs.onSurface),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            supported
                                ? '安装后可用 UA2F 改写明文 HTTP 的 User-Agent，并统一 TTL / 随机 IPID / NTP 劫持（不改 HTTPS，不装证书）。'
                                : '当前设备不支持：${reason.isEmpty ? '不满足伪装组件的运行条件' : reason}',
                            style: AppTextStyle.footnote
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (supported) ...[
                  const SizedBox(height: 16),
                  TonalButtonTheme(
                    size: TonalButtonSize.section,
                    child: FilledButton.icon(
                      onPressed: state.busy ? null : () => state.installComponent('camo'),
                      icon: GlyphIcon(AppGlyphs.cloudDownload, size: 18),
                      label: const Text('安装伪装组件'),
                    ),
                  ),
                ],
              ],
            ),
          )
        else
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
                      const SizedBox(height: 5),
                      Text(
                        running
                            ? '已开启：UA2F / TTL 统一 / IPID 随机化 / NTP 服务器与 123 劫持正在生效。'
                            : '已关闭：伪装程序已安装但未开启，当前没有伪装规则生效。',
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 13),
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
        if (st.isRouter == false) ...[
          const SizedBox(height: 14),
          const InfoBanner(
            '当前是 AP 桥接模式：客户端二层转发流量不经过本机 L3 伪装规则，只有路由器自身发起的流量生效。要对下游设备生效，需要现场切到 router 路由模式。',
            tone: GrTone.warn,
          ),
        ],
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
        const SectionTitle('四层原理', glyph: AppGlyphs.layers),
        const _LayerCard(
          rows: [
            (AppGlyphs.wrap, 'UA2F（明文 HTTP UA）', '只改写明文 HTTP 请求的 User-Agent；HTTPS 不解密、不装证书。原 UA 短于自定义 UA 时会被截断/空格补齐。'),
            (AppGlyphs.clock, 'TTL 统一', '把出站 IP 包的 TTL 设为统一值，避免不同系统（Windows 128 / Linux 64）TTL 差异被识别。'),
            (AppGlyphs.shuffle, 'IPID 随机化', '用 nftables 原生随机 IPID（仅未分片包），替代 rkp-ipid 内核模块。'),
            (AppGlyphs.target, 'NTP 服务器 / 123 劫持', '局域网 UDP 123 重定向到路由器，统一时间戳；同时打开 OpenWrt 的 NTP 服务开关。'),
            (AppGlyphs.block, 'Flash Cookie 拦截', '未实现：没有通用规则，需要按学校 AC 抓包定向。'),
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
