// 仪表盘：FlClash 同款响应式网格（4/2/1 列）——服务状态、伪装玻璃开关、网络信息、
// 内存/存储分段条、运行状态（CPU 占用率/负载/连接数/在线设备）与玻璃快捷操作条。
// 对 OpenWrt 原生功能只读不接管；组件管理仍限于本工具的三层组件。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../glyphs.dart';
import '../widgets.dart';

class OverviewPage extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;

  const OverviewPage({super.key, required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    if (!state.connected) {
      return PageScroll(
        children: [
          EmptyHint(
            glyph: state.connecting ? AppGlyphs.sync : AppGlyphs.wifiOff,
            title: state.connecting ? '正在连接路由器…' : '尚未连接路由器',
            desc: state.connError ??
                '请确认电脑已连接到路由器网络；也可以在「设置」里点「自动探测路由器」。',
            action: TonalButtonTheme(
              size: TonalButtonSize.section,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: state.connecting ? null : () => state.connect(),
                    icon: GlyphIcon(AppGlyphs.link, size: 18),
                    label: const Text('连接路由器'),
                  ),
                  TonalButton(
                    size: TonalButtonSize.section,
                    glyph: AppGlyphs.settings,
                    label: '连接设置',
                    onPressed: () => onNavigate(7),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    final st = state.state;
    if (st == null) {
      return PageScroll(children: [_NotInstalled(state: state)]);
    }
    return PageScroll(
      children: [
        LayoutBuilder(
          builder: (context, c) => _grid(context, c.maxWidth),
        ),
        const SizedBox(height: 16),
        _QuickBar(state: state, onNavigate: onNavigate),
      ],
    );
  }

  // ---------------- 响应式网格（FlClash：4/2/1 列） ----------------

  Widget _grid(BuildContext context, double w) {
    if (w >= 880) return _grid4(context);
    if (w >= 560) return _grid2(context);
    return _grid1(context);
  }

  Widget _row(BuildContext context, List<Widget> children, List<int> flex) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 14),
            Expanded(flex: flex[i], child: children[i]),
          ],
        ],
      ),
    );
  }

  Widget _grid4(BuildContext context) {
    final st = state.state!;
    return Column(
      spacing: 14,
      children: [
        _row(context, [
          _ServiceCard(state: state, st: st, caps: state.caps),
          _CamoCard(state: state, st: st, onNavigate: () => onNavigate(2)),
        ], [1, 1]),
        _row(context, [
          _NetCard(st: st, caps: state.caps),
          _MemCard(caps: state.caps),
          _StoreCard(caps: state.caps),
          _RunCard(state: state),
        ], [1, 1, 1, 1]),
      ],
    );
  }

  Widget _grid2(BuildContext context) {
    final st = state.state!;
    return Column(
      spacing: 14,
      children: [
        _row(context, [
          _ServiceCard(state: state, st: st, caps: state.caps),
          _CamoCard(state: state, st: st, onNavigate: () => onNavigate(2)),
        ], [1, 1]),
        _row(context, [_NetCard(st: st, caps: state.caps), _MemCard(caps: state.caps)], [1, 1]),
        _row(context, [_StoreCard(caps: state.caps), _RunCard(state: state)], [1, 1]),
      ],
    );
  }

  Widget _grid1(BuildContext context) {
    final st = state.state!;
    return Column(
      spacing: 14,
      children: [
        _ServiceCard(state: state, st: st, caps: state.caps),
        _CamoCard(state: state, st: st, onNavigate: () => onNavigate(2)),
        _NetCard(st: st, caps: state.caps),
        _MemCard(caps: state.caps),
        _StoreCard(caps: state.caps),
        _RunCard(state: state),
      ],
    );
  }
}

// ---------------- 通用小件 ----------------

String _fmtUptime(int? s) {
  if (s == null || s < 0) return '未知';
  if (s < 3600) return '${(s / 60).round()} 分钟';
  if (s < 86400) return '${s ~/ 3600} 小时 ${(s % 3600) ~/ 60} 分';
  return '${s ~/ 86400} 天 ${(s % 86400) ~/ 3600} 小时';
}

class _DashHeader extends StatelessWidget {
  final Color accent;
  final String title;
  final Widget? trailing;

  const _DashHeader({required this.accent, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: AppTextStyle.footnote
                .of(context, emphasized: true)
                .copyWith(color: cs.onSurfaceVariant),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

// ---------------- 服务状态（绿） ----------------

class _ServiceCard extends StatelessWidget {
  final AppState state;
  final RouterState st;
  final Capabilities? caps;

  const _ServiceCard({required this.state, required this.st, required this.caps});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final os = (caps != null && caps!.osId.isNotEmpty)
        ? '${caps!.osId} ${caps!.osRelease}'
        : 'OpenWrt';
    final model = (caps?.model.isNotEmpty ?? false) ? caps!.model : 'OpenWrt 路由器';
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DashHeader(
            accent: cs.success,
            title: '服务状态',
            trailing: Text(
              model,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            os,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.title2
                .of(context, emphasized: true)
                .copyWith(color: cs.onSurface, letterSpacing: -0.3),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              StatusPill('SSH 已连接', tone: GrTone.ok, glyph: AppGlyphs.checkCircle),
              StatusPill(
                st.verifyOk ? '校验 ok' : '校验 ${st.verify.isEmpty ? '未知' : st.verify}',
                tone: st.verifyOk ? GrTone.ok : GrTone.warn,
                glyph: AppGlyphs.verified,
              ),
              StatusPill('组件 v${st.ver}', tone: GrTone.info, glyph: AppGlyphs.layers),
              StatusPill('运行 ${_fmtUptime(caps?.uptimeS)}', tone: GrTone.neutral, glyph: AppGlyphs.clock),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------- 伪装组件（玻璃卡 + 玻璃开关） ----------------

class _CamoCard extends StatelessWidget {
  final AppState state;
  final RouterState st;
  final VoidCallback onNavigate;

  const _CamoCard({required this.state, required this.st, required this.onNavigate});

  static (bool, bool, bool, bool) _parts(String? text) {
    if (text == null || text.isEmpty) return (false, false, false, false);
    bool lineOn(String key, {String ok = 'on'}) {
      for (final l in text.split('\n')) {
        final t = l.trim();
        if (!t.contains(key)) continue;
        final v = t.contains('：') ? t.split('：').last : t;
        return v.contains('running') || v.contains(ok);
      }
      return false;
    }

    final ntp = text.split('\n').any((l) => l.contains('123劫持=on'));
    return (
      lineOn('UA2F', ok: 'running'),
      lineOn('TTL 统一'),
      lineOn('IPID 随机化'),
      ntp,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final running = st.camoRunning;
    final installed = st.camoInstalled;
    final parts = _parts(state.camoText);
    final value = !installed ? '未安装' : (running ? '运行中' : '已关闭');
    final valueColor = !installed ? cs.onSurfaceVariant : (running ? cs.success : cs.warning);
    final dots = {
      'UA2F': parts.$1,
      'TTL': parts.$2,
      'IPID': parts.$3,
      'NTP': parts.$4,
    };
    return GrCard(
      glass: true,
      radius: 28,
      padding: const EdgeInsets.all(20),
      onTap: installed && !state.busy ? onNavigate : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '伪装组件',
                  style: AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ),
              Text(
                '开关',
                style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(width: 8),
              GrSwitch(
                value: running,
                onChanged: !installed || state.busy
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
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.title2
                      .of(context, emphasized: true)
                      .copyWith(color: valueColor, letterSpacing: -0.3),
                ),
              ),
              GlyphIcon(AppGlyphs.vpn, size: 26, color: running ? cs.primary : cs.outline),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              for (final e in dots.entries)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      e.key,
                      style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(width: 4),
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: e.value ? cs.success : cs.outline,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------- 网络信息 ----------------

class _NetCard extends StatelessWidget {
  final RouterState st;
  final Capabilities? caps;

  const _NetCard({required this.st, required this.caps});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final rows = <(String, String)>[
      ('模式', st.modeCn),
      ('出口接口', st.iface.isEmpty ? '-' : st.iface),
      ('LAN', caps?.lanIp.isEmpty ?? true ? '-' : caps!.lanIp),
      ('网关', caps?.gateway.isEmpty ?? true ? '-' : caps!.gateway),
      ('DNS', (caps?.dns.isEmpty ?? true) ? '-' : caps!.dns.take(2).join(' / ')),
      ('WAN IPv4', (caps?.wanIpv4.isEmpty ?? true) ? (st.isRouter ? '-' : '—（AP 无）') : caps!.wanIpv4),
    ];
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DashHeader(accent: cs.primary, title: '网络信息'),
          const SizedBox(height: 10),
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 64,
                  child: Text(
                    r.$1,
                    style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                Expanded(
                  child: SelectableText(
                    r.$2,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: cs.onSurface, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------- 内存 / 存储（FlClash 分段条） ----------------

class _MemCard extends StatelessWidget {
  final Capabilities? caps;

  const _MemCard({required this.caps});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    const accent = Color(0xFFBF5AF2);
    final memTotal = caps?.memTotalKb;
    final memAvail = caps?.memAvailKb;
    final memUsed = (memTotal != null && memAvail != null && memTotal >= memAvail)
        ? memTotal - memAvail
        : null;
    final usedPct = (memUsed == null || memTotal == null || memTotal <= 0)
        ? null
        : (memUsed * 100 / memTotal).round();
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DashHeader(
            accent: accent,
            title: '运行内存',
            trailing: Text(
              '${usedPct ?? '-'}%',
              style: AppTextStyle.subheadline.of(context).copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 12),
          GrBar(segments: [
            (kb: memUsed ?? 0, color: accent),
            (kb: memAvail ?? 0, color: cs.surfaceContainerHighest),
          ]),
          const SizedBox(height: 8),
          Text(
            '已用 ${formatKb(memUsed)} / 共 ${formatKb(memTotal)}（余 ${formatKb(memAvail)}）',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _StoreCard extends StatelessWidget {
  final Capabilities? caps;

  const _StoreCard({required this.caps});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    const accent = Color(0xFFFF9F0A);
    final used = caps?.overlayUsedKb;
    final total = caps?.overlayTotalKb;
    final free = caps?.overlayFreeKb;
    final usedPct = (used == null || total == null || total <= 0)
        ? null
        : (used * 100 / total).round();
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DashHeader(
            accent: accent,
            title: '存储 overlay',
            trailing: Text(
              '${usedPct ?? '-'}%',
              style: AppTextStyle.subheadline.of(context).copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 12),
          GrBar(segments: [
            (kb: used ?? 0, color: accent),
            (kb: free ?? 0, color: cs.surfaceContainerHighest),
          ]),
          const SizedBox(height: 8),
          Text(
            '已用 ${formatKb(used)} / 共 ${formatKb(total)}（余 ${formatKb(free)}）',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

// ---------------- 运行状态（CPU 占用 / 负载 / 连接 / 设备；温度如实标注） ----------------

class _RunCard extends StatelessWidget {
  final AppState state;

  const _RunCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final caps = state.caps;
    final cpu = state.cpuPercent;
    final cpuColor = cpu == null
        ? cs.outline
        : (cpu >= 90 ? cs.destructive : (cpu >= 70 ? cs.warning : cs.success));
    final rows = <(String, String)>[
      ('CPU 占用', cpu == null ? '—' : '${cpu.round()}%'),
      ('负载 1/5/15', caps == null
          ? '—'
          : '${caps.load1?.toStringAsFixed(2) ?? '-'} / ${caps.load5?.toStringAsFixed(2) ?? '-'} / ${caps.load15?.toStringAsFixed(2) ?? '-'}'),
      ('连接数', caps?.conntrack == null ? '—' : '${caps!.conntrack}'),
      ('在线设备', caps?.leases == null ? '—' : '${caps!.leases}'),
      ('进程数', caps?.procs == null ? '—' : '${caps!.procs}'),
      ('温度', '设备无传感器'),
    ];
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DashHeader(accent: cpuColor, title: '运行状态'),
          const SizedBox(height: 10),
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: 6),
            Row(
              children: [
                SizedBox(
                  width: 76,
                  child: Text(
                    r.$1,
                    style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                Expanded(
                  child: Text(
                    r.$2,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: cs.onSurface, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------- 玻璃快捷操作条 ----------------

class _QuickBar extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;

  const _QuickBar({required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final st = state.state!;
    return GrCard(
      glass: true,
      radius: 26,
      padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (!st.camoInstalled)
            TonalButton(
              size: TonalButtonSize.section,
              glyph: AppGlyphs.vpn,
              label: '安装伪装',
              onPressed: state.busy ? null : () => onNavigate(1),
            ),
          if (!st.srunInstalled)
            TonalButton(
              size: TonalButtonSize.section,
              glyph: AppGlyphs.wifi,
              label: '安装深澜',
              onPressed: state.busy ? null : () => onNavigate(1),
            ),
          TonalButton(
            size: TonalButtonSize.section,
            glyph: AppGlyphs.wrench,
            label: '组件',
            onPressed: () => onNavigate(1),
          ),
          FilledButton.icon(
            onPressed: () => onNavigate(4),
            icon: GlyphIcon(AppGlyphs.verified, size: 17),
            label: const Text('体检'),
          ),
          TonalButton(
            size: TonalButtonSize.section,
            glyph: AppGlyphs.logs,
            label: '日志',
            onPressed: () => onNavigate(6),
          ),
          TonalButton(
            size: TonalButtonSize.section,
            glyph: AppGlyphs.sync,
            label: '更新',
            onPressed: () => onNavigate(5),
          ),
        ],
      ),
    );
  }
}

class _NotInstalled extends StatelessWidget {
  final AppState state;
  const _NotInstalled({required this.state});

  @override
  Widget build(BuildContext context) {
    final ver = state.packageVersion.isEmpty ? '（未内置安装包）' : 'v${state.packageVersion}';
    return EmptyHint(
      glyph: AppGlyphs.cloudDownload,
      title: '路由器上还没有安装 OpenWrt Lite 基础组件',
      desc:
          '已连接到 ${state.config.host}，检测到 OpenWrt，但还没有 grayrouter-owrt。点击下面按钮会把桌面端内置安装包 $ver 上传到路由器，并安装基础组件与当前设备支持的组件（不支持的架构会自动跳过）。',
      action: FilledButton.icon(
        onPressed: state.busy ? null : state.installFromScratch,
        icon: GlyphIcon(AppGlyphs.cloudDownload, size: 18),
        label: const Text('上传安装包并安装'),
      ),
    );
  }
}
