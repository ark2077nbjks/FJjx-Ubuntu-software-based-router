// 伪装页：总开关 + 当前生效情况（grayrouter-owrt camo status）+ 原理说明。
import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../theme.dart';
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
          EmptyHint(icon: Icons.wifi_off_rounded, title: '尚未连接路由器', desc: '连接成功后才会显示伪装组件状态。'),
        ],
      );
    }
    final st = state.state;
    if (st == null) {
      return PageScroll(
        children: [
          EmptyHint(
            icon: Icons.download_rounded,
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
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const GrIconBox(Icons.masks_rounded, GrColors.faint, size: 46),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('伪装组件未安装', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: GrColors.text)),
                          const SizedBox(height: 4),
                          Text(
                            supported
                                ? '安装后可用 UA2F 改写明文 HTTP 的 User-Agent，并统一 TTL / 随机 IPID / NTP 劫持（不改 HTTPS，不装证书）。'
                                : '当前设备不支持：${reason.isEmpty ? '不满足伪装组件的运行条件' : reason}',
                            style: const TextStyle(fontSize: 12.5, color: GrColors.subtext, height: 1.55),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (supported) ...[
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: state.busy ? null : () => state.installComponent('camo'),
                    icon: const Icon(Icons.download_rounded, size: 17),
                    label: const Text('安装伪装组件'),
                  ),
                ],
              ],
            ),
          )
        else
          GrCard(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                GrIconBox(Icons.masks_rounded, running ? GrColors.ok : GrColors.warn, size: 46),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text('伪装层总开关', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: GrColors.text)),
                          const SizedBox(width: 8),
                          StatusPill(running ? '运行中' : '已关闭', running ? GrColors.ok : GrColors.warn,
                              icon: running ? Icons.play_arrow_rounded : Icons.pause_rounded),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        running
                            ? '已开启：UA2F / TTL 统一 / IPID 随机化 / NTP 服务器与 123 劫持正在生效。'
                            : '已关闭：伪装程序已安装但未开启，当前没有伪装规则生效。',
                        style: const TextStyle(fontSize: 12.5, color: GrColors.subtext, height: 1.55),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Switch(
                  value: running,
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
          const SizedBox(height: 12),
          const InfoBanner(
            '当前是 AP 桥接模式：客户端二层转发流量不经过本机 L3 伪装规则，只有路由器自身发起的流量生效。要对下游设备生效，需要现场切到 router 路由模式。',
            color: GrColors.warn,
            icon: Icons.warning_amber_rounded,
          ),
        ],
        const SizedBox(height: 16),
        SectionTitle(
          '当前生效情况',
          icon: Icons.fact_check_outlined,
          trailing: IconButton(
            tooltip: '刷新伪装状态',
            onPressed: state.busy ? null : state.loadCamoStatus,
            icon: const Icon(Icons.refresh_rounded, size: 18),
          ),
        ),
        GrCard(
          padding: const EdgeInsets.all(14),
          child: state.camoText == null
              ? const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('正在读取伪装状态…', style: TextStyle(fontSize: 12.5, color: GrColors.subtext)),
                )
              : MonoBox(state.camoText!, maxHeight: 230),
        ),
        const SizedBox(height: 16),
        const SectionTitle('四层原理', icon: Icons.layers_outlined),
        const _LayerCard(
          rows: [
            (Icons.text_fields_rounded, 'UA2F（明文 HTTP UA）', '只改写明文 HTTP 请求的 User-Agent；HTTPS 不解密、不装证书。原 UA 短于自定义 UA 时会被截断/空格补齐。'),
            (Icons.timelapse_rounded, 'TTL 统一', '把出站 IP 包的 TTL 设为统一值，避免不同系统（Windows 128 / Linux 64）TTL 差异被识别。'),
            (Icons.shuffle_rounded, 'IPID 随机化', '用 nftables 原生随机 IPID（仅未分片包），替代 rkp-ipid 内核模块。'),
            (Icons.schedule_rounded, 'NTP 服务器 / 123 劫持', '局域网 UDP 123 重定向到路由器，统一时间戳；同时打开 OpenWrt 的 NTP 服务开关。'),
            (Icons.cookie_outlined, 'Flash Cookie 拦截', '未实现：没有通用规则，需要按学校 AC 抓包定向。'),
          ],
        ),
      ],
    );
  }
}

class _LayerCard extends StatelessWidget {
  final List<(IconData, String, String)> rows;
  const _LayerCard({required this.rows});

  @override
  Widget build(BuildContext context) {
    return GrCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(rows[i].$1, size: 18, color: GrColors.primary),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 190,
                    child: Text(
                      rows[i].$2,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: GrColors.text, height: 1.4),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      rows[i].$3,
                      style: const TextStyle(fontSize: 12.5, color: GrColors.subtext, height: 1.55),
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
