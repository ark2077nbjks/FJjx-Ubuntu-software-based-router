// 仪表盘 v2：按 FlClash v0.9.3 实机截图布局重排 ——
// 全宽玻璃 Hero（状态 pill + 大 IP + 大圆形伪装开关）→ 上传/下载双卡 → 玻璃快捷条 →
// 伪装/深澜自动认证开关卡 → 内网 IP/存储 → 服务状态/运行状态 → 内存。
// 对 OpenWrt 原生功能只读不接管；组件管理仍限于本工具三层组件。
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../detail_panel.dart';
import '../glyphs.dart';
import '../widgets.dart';

class OverviewPage extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;

  const OverviewPage({super.key, required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    // 给各卡片提供跳转回调（通过 state.onNavigateOf 调用，不改子卡构造签名）
    state.onNavigateOf = onNavigate;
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
    return Stack(
      children: [
        Positioned.fill(
          child: PageScroll(
            children: [
              _HeroCard(state: state, st: st, caps: state.caps),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, c) => _grid(context, c.maxWidth),
              ),
            ],
          ),
        ),
        // 卡片右侧详情面板图层（FlClash 仪表盘同款）：遮罩只盖仪表盘，导航不受影响。
        DetailLayer(state: state),
      ],
    );
  }

  Widget _grid(BuildContext context, double w) {
    if (w >= 880) return _grid4(context);
    if (w >= 560) return _grid2(context);
    return _grid1(context);
  }

  Widget _row(BuildContext context, List<Widget> children) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 14),
            Expanded(child: children[i]),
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
          _SpeedCard(state: state, up: true),
          _SpeedCard(state: state, up: false),
        ]),
        _row(context, [
          _CamoSwitchCard(state: state, st: st),
          _SrunAutoCard(state: state, st: st),
        ]),
        _row(context, [
          _IpCard(state: state, caps: state.caps),
          _StoreCard(state: state, caps: state.caps),
        ]),
        _row(context, [
          _ServiceCard(state: state, st: st, caps: state.caps),
          _RunCard(state: state),
        ]),
        _MemCard(state: state, caps: state.caps),
      ],
    );
  }

  Widget _grid2(BuildContext context) {
    final st = state.state!;
    return Column(
      spacing: 14,
      children: [
        _row(context, [
          _SpeedCard(state: state, up: true),
          _SpeedCard(state: state, up: false),
        ]),
        _row(context, [
          _CamoSwitchCard(state: state, st: st),
          _SrunAutoCard(state: state, st: st),
        ]),
        _row(context, [
          _IpCard(state: state, caps: state.caps),
          _StoreCard(state: state, caps: state.caps),
        ]),
        _row(context, [
          _ServiceCard(state: state, st: st, caps: state.caps),
          _RunCard(state: state),
        ]),
        _MemCard(state: state, caps: state.caps),
      ],
    );
  }

  Widget _grid1(BuildContext context) {
    final st = state.state!;
    return Column(
      spacing: 14,
      children: [
        _SpeedCard(state: state, up: true),
        _SpeedCard(state: state, up: false),
        _CamoSwitchCard(state: state, st: st),
        _SrunAutoCard(state: state, st: st),
        _IpCard(state: state, caps: state.caps),
        _StoreCard(state: state, caps: state.caps),
        _ServiceCard(state: state, st: st, caps: state.caps),
        _RunCard(state: state),
        _MemCard(state: state, caps: state.caps),
      ],
    );
  }
}

// ---------------- 通用 ----------------

String _fmtUptime(int? s) {
  if (s == null || s < 0) return '未知';
  if (s < 3600) return '${(s / 60).round()} 分钟';
  if (s < 86400) return '${s ~/ 3600} 小时 ${(s % 3600) ~/ 60} 分';
  return '${s ~/ 86400} 天 ${(s % 86400) ~/ 3600} 小时';
}

String _fmtBytes(int? b) {
  if (b == null || b < 0) return '—';
  if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(2)} GB';
  if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
  if (b >= 1 << 10) return '${(b / (1 << 10)).toStringAsFixed(1)} KB';
  return '$b B';
}

String _fmtSpeed(double? bps) {
  if (bps == null) return '—';
  if (bps >= 1 << 20) return '${(bps / (1 << 20)).toStringAsFixed(2)} MB/s';
  if (bps >= 1 << 10) return '${(bps / (1 << 10)).toStringAsFixed(1)} KB/s';
  return '${bps.round()} B/s';
}

// ---------------- 卡片详情 Spec（0.7.1）：闭包引用 AppState，随轮询实时重建 ----------------

GrDetailSpec _memDetailSpec(AppState state) => GrDetailSpec(
      title: '内存 · 详情',
      build: () {
        final caps = state.caps;
        final total = caps?.memTotalKb;
        final totalPct = (total != null && total > 0) ? total : null;
        double? pct(int? kb) =>
            (kb != null && totalPct != null) ? kb * 100 / totalPct : null;
        final appKb = caps?.procsDetail.fold<int>(0, (s, p) => s + p.rssKb) ?? 0;
        return [
          GrDetailSection(title: '内存分布', rows: [
            GrDetailRow(
              label: '应用',
              value: totalPct != null ? formatKb(appKb) : '—',
              percent: pct(appKb),
              note: '进程内存合计（ua2f 等 Top 进程 RSS 之和）',
            ),
            GrDetailRow(
              label: '内核 slab',
              value: caps?.memSlabKb == null ? '—' : formatKb(caps!.memSlabKb),
              percent: pct(caps?.memSlabKb),
              note: 'slab · 驱动与连接跟踪等内核对象',
            ),
            GrDetailRow(
              label: '缓存',
              value: caps?.memCachedKb == null ? '—' : formatKb(caps!.memCachedKb),
              percent: pct(caps?.memCachedKb),
              note: 'Cached · 磁盘页缓存，可随时回收',
            ),
            GrDetailRow(
              label: '缓冲',
              value:
                  caps?.memBuffersKb == null ? '—' : formatKb(caps!.memBuffersKb),
              percent: pct(caps?.memBuffersKb),
              note: 'Buffers · 块设备 I/O 缓冲',
            ),
            GrDetailRow(
              label: '可用',
              value: caps?.memAvailKb == null ? '—' : formatKb(caps!.memAvailKb),
              percent: pct(caps?.memAvailKb),
              note: 'MemAvailable · 无需换出即可分配给新进程',
            ),
          ]),
          GrDetailSection(title: '进程占用 Top', rows: [
            if (caps == null || caps.procsDetail.isEmpty)
              const GrDetailRow(
                label: '进程明细',
                value: '—',
                note: hasDetailNote,
              )
            else
              for (final p in caps.procsDetail)
                GrDetailRow(
                  label: p.name,
                  value: formatKb(p.rssKb),
                  percent: pct(p.rssKb),
                ),
          ]),
        ];
      },
    );

const String hasDetailNote = '内存细分与进程占用需路由器端组件 0.7.1+；升级后自动出现。';

GrDetailSpec _storeDetailSpec(AppState state) => GrDetailSpec(
      title: '存储 · 详情',
      build: () {
        final caps = state.caps;
        final total = caps?.overlayTotalKb;
        final used = caps?.overlayUsedKb;
        final free = caps?.overlayFreeKb;
        final totalPct = (total != null && total > 0) ? total : null;
        double? pct(int? kb) =>
            (kb != null && totalPct != null) ? kb * 100 / totalPct : null;
        return [
          GrDetailSection(title: 'overlay 分区', rows: [
            GrDetailRow(
              label: '已用',
              value: used == null ? '—' : formatKb(used),
              percent: pct(used),
              note: '含已安装组件与配置（/overlay，可写层）',
            ),
            GrDetailRow(
              label: '可用',
              value: free == null ? '—' : formatKb(free),
              percent: pct(free),
            ),
            GrDetailRow(
              label: '总量',
              value: total == null ? '—' : formatKb(total),
            ),
          ]),
        ];
      },
    );

GrDetailSpec _runDetailSpec(AppState state) => GrDetailSpec(
      title: '运行状态 · 详情',
      build: () {
        final caps = state.caps;
        final cpu = state.cpuPercent;
        return [
          GrDetailSection(title: 'CPU 与负载', rows: [
            GrDetailRow(
              label: 'CPU 占用',
              value: cpu == null ? '—' : '${cpu.round()}%',
              percent: cpu,
              note: '两次刷新之间 /proc/stat 非空闲差分',
            ),
            GrDetailRow(
              label: '负载 1 分钟',
              value: caps?.load1 == null ? '—' : caps!.load1!.toStringAsFixed(2),
              percent: caps?.load1 == null ? null : caps!.load1! * 100,
            ),
            GrDetailRow(
              label: '负载 5 分钟',
              value: caps?.load5 == null ? '—' : caps!.load5!.toStringAsFixed(2),
              percent: caps?.load5 == null ? null : caps!.load5! * 100,
            ),
            GrDetailRow(
              label: '负载 15 分钟',
              value: caps?.load15 == null ? '—' : caps!.load15!.toStringAsFixed(2),
              percent: caps?.load15 == null ? null : caps!.load15! * 100,
            ),
          ]),
          GrDetailSection(title: '更多信息', rows: [
            GrDetailRow(
              label: '连接数',
              value: caps?.conntrack == null ? '—' : '${caps!.conntrack}',
              note: 'nf_conntrack 跟踪的活动连接',
            ),
            GrDetailRow(
              label: '在线设备',
              value: caps?.leases == null ? '—（AP 由上级分配）' : '${caps!.leases}',
              note: 'DHCP 租约数',
            ),
            GrDetailRow(
              label: '进程数',
              value: caps?.procs == null ? '—' : '${caps!.procs}',
            ),
            GrDetailRow(
              label: '运行时长',
              value: _fmtUptime(caps?.uptimeS),
            ),
            const GrDetailRow(
              label: '温度',
              value: '无传感器',
              note: 'R4AC（MT7628）无温度传感器，可用 CPU 占用与负载代替热度判断。',
            ),
            if (caps != null && caps.dns.isNotEmpty)
              GrDetailRow(label: 'DNS', value: caps.dns.join('  ·  ')),
            if (caps != null && caps.gateway.isNotEmpty)
              GrDetailRow(
                label: '网关',
                value: caps.gateway,
                note: '接口 ${caps.netIface.isEmpty ? '-' : caps.netIface}',
              ),
          ]),
        ];
      },
    );

GrDetailSpec _speedDetailSpec(AppState state, {required bool up}) =>
    GrDetailSpec(
      title: up ? '上传 · 详情' : '下载 · 详情',
      build: () {
        final caps = state.caps;
        final speed = up ? state.netUpBps : state.netDownBps;
        final total = up ? caps?.netTxBytes : caps?.netRxBytes;
        final devs = caps?.netDevs ?? const <NetDevBytes>[];
        final shareTotal = devs.fold<int>(
            0, (s, d) => s + (up ? d.txBytes : d.rxBytes));
        return [
          GrDetailSection(title: '出口接口', rows: [
            GrDetailRow(
              label: '实时速率',
              value: _fmtSpeed(speed),
            ),
            GrDetailRow(
              label: up ? '累计发送' : '累计接收',
              value: _fmtBytes(total),
            ),
            GrDetailRow(
              label: '接口',
              value: caps == null || caps.netIface.isEmpty ? '-' : caps.netIface,
              note: '按 /proc/net/dev 出口接口统计（差分得速率）',
            ),
          ]),
          GrDetailSection(title: '各接口累计', rows: [
            if (devs.isEmpty)
              const GrDetailRow(
                label: '接口明细',
                value: '—',
                note: '逐接口字节数需路由器端组件 0.7.1+；升级后自动出现。',
              )
            else
              for (final d in devs)
                GrDetailRow(
                  label: d.name,
                  value:
                      '收 ${_fmtBytes(d.rxBytes)} · 发 ${_fmtBytes(d.txBytes)}',
                  percent: shareTotal > 0
                      ? (up ? d.txBytes : d.rxBytes) * 100 / shareTotal
                      : null,
                ),
          ]),
        ];
      },
    );

GrDetailSpec _serviceDetailSpec(AppState state) => GrDetailSpec(
      title: '服务状态 · 详情',
      build: () {
        final st = state.state;
        const baseItems = [
          ('grayrouter-owrt 总控脚本', '所有功能命令的入口：状态、伪装、深澜、体检、更新都由它执行'),
          ('开机规则服务', '开机自动恢复伪装规则与深澜自动认证守护'),
          ('ua2f 程序', '明文 HTTP UA 改写引擎（伪装核心二进制）'),
          ('/etc/grayrouter-owrt 配置', 'config、伪装开关标志、NTP 备份、深澜账号模板'),
        ];
        return [
          GrDetailSection(title: '基础组件（默认随系统就绪）', rows: [
            for (final item in baseItems)
              GrDetailRow(label: item.$1, value: '已就绪', note: item.$2),
          ]),
          GrDetailSection(title: '校验与版本', rows: [
            GrDetailRow(
              label: 'SSH 连接',
              value: state.connected ? '已连接' : '未连接',
            ),
            GrDetailRow(
              label: '文件校验',
              value: st == null
                  ? '—'
                  : (st.verifyOk ? 'ok' : (st.verify.isEmpty ? '未知' : st.verify)),
            ),
            GrDetailRow(
              label: '组件版本',
              value: st == null || st.ver.isEmpty ? '—' : 'v${st.ver}',
            ),
            GrDetailRow(
              label: '运行时长',
              value: _fmtUptime(state.caps?.uptimeS),
            ),
          ]),
        ];
      },
    );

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

// ---------------- Hero：状态 + 大 IP + 大圆形伪装开关（FlClash 首卡同构） ----------------

class _HeroCard extends StatelessWidget {
  final AppState state;
  final RouterState st;
  final Capabilities? caps;

  const _HeroCard({required this.state, required this.st, required this.caps});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final running = st.camoRunning;
    final installed = st.camoInstalled;
    final isRouter = st.isRouter;
    final wan = caps?.wanIpv4 ?? '';
    final lan = caps?.lanIp ?? '';
    final bigIp = isRouter && wan.isNotEmpty ? wan : (lan.isNotEmpty ? lan : '—');
    final ipCaption = isRouter ? 'WAN 出口 IP（校园网）' : 'LAN 管理地址';
    final model = (caps?.model.isNotEmpty ?? false) ? caps!.model : 'OpenWrt 路由器';
    return GrCard(
      glass: true,
      radius: 32,
      padding: const EdgeInsets.all(24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusPill(
                      !installed ? '伪装未安装' : (running ? '伪装运行中' : '伪装已关闭'),
                      tone: !installed ? GrTone.neutral : (running ? GrTone.ok : GrTone.warn),
                      glyph: AppGlyphs.vpn,
                    ),
                    StatusPill(st.modeCn, tone: isRouter ? GrTone.ok : GrTone.info, glyph: AppGlyphs.swap),
                    StatusPill(
                      st.verifyOk ? '校验 ok' : '校验 ${st.verify.isEmpty ? '未知' : st.verify}',
                      tone: st.verifyOk ? GrTone.ok : GrTone.warn,
                      glyph: AppGlyphs.verified,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  bigIp,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.largeTitle
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurface, letterSpacing: -0.5),
                ),
                const SizedBox(height: 6),
                Text(
                  ipCaption,
                  style: AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _kv(context, '设备', model),
                    _kv(context, '运行', _fmtUptime(caps?.uptimeS)),
                    _kv(context, '出口', st.iface.isEmpty ? '-' : st.iface),
                  ],
                ),
              ],
            ),
            ),
          const SizedBox(width: 16),
          // 大圆形伪装开关：FlClash 启动按钮同构（点击切换 camo on/off）
          Semantics(
            label: running ? '关闭伪装' : '开启伪装',
            button: true,
            child: GestureDetector(
              onTap: !installed || state.busy
                  ? null
                  : () {
                      if (running) {
                        state.camoOff();
                      } else {
                        state.camoOn();
                      }
                    },
              child: Tooltip(
                message: running ? '关闭伪装' : '开启伪装',
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: running
                        ? cs.success
                        : (installed ? cs.primary.withValues(alpha: 0.85) : cs.surfaceContainerHighest),
                  ),
                  child: GlyphIcon(
                    AppGlyphs.bolt,
                    size: 32,
                    color: installed ? Colors.white : cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kv(BuildContext context, String k, String v) {
    final cs = context.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          k,
          style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(width: 5),
        Text(
          v,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.caption1
              .of(context, emphasized: true)
              .copyWith(color: cs.onSurface),
        ),
      ],
    );
  }
}

// ---------------- 上传 / 下载（FlClash 双卡同构） ----------------

class _SpeedCard extends StatelessWidget {
  final AppState state;
  final bool up;

  const _SpeedCard({required this.state, required this.up});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final caps = state.caps;
    final speed = up ? state.netUpBps : state.netDownBps;
    final total = up ? caps?.netTxBytes : caps?.netRxBytes;
    final accent = up ? cs.primary : cs.success;
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      onDetail: () => state.showDetail(_speedDetailSpec(state, up: up)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GlyphIcon(up ? AppGlyphs.upload : AppGlyphs.arrowDown, size: 18, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  up ? '上传' : '下载',
                  style: AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 30),
                child: Text(
                  '累计 ${_fmtBytes(total)}',
                  style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _fmtSpeed(speed),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.largeTitle
                .of(context, emphasized: true)
                .copyWith(color: cs.onSurface, letterSpacing: -0.5),
          ),
          const SizedBox(height: 4),
          Text(
            '接口 ${caps?.netIface.isEmpty ?? true ? '-' : caps!.netIface}',
            style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

// ---------------- 开关卡：伪装 / 深澜自动认证（FlClash 系统代理卡同构） ----------------

class _CamoSwitchCard extends StatelessWidget {
  final AppState state;
  final RouterState st;

  const _CamoSwitchCard({required this.state, required this.st});

  /// 模块 id → camo status 文本的判定关键字（未来新模块在此登记映射）
  static const Map<String, List<String>> _moduleKeys = {
    'ua2f': ['UA2F'],
    'ttl': ['TTL 统一'],
    'ipid': ['IPID 随机化'],
    'ntp': ['123劫持=on'],
  };

  bool _moduleOn(String id, String text) {
    final keys = _moduleKeys[id];
    if (keys == null || text.isEmpty) return false;
    for (final l in text.split('\n')) {
      final t = l.trim();
      if (keys.any(t.contains)) {
        final v = t.contains('：') ? t.split('：').last : t;
        return v.contains('running') || v.contains('on');
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final running = st.camoRunning;
    final installed = st.camoInstalled;
    // 分项按注册表动态渲染：模块清单来自 camo modules --json，状态来自 camo status 文本
    final modules = state.camoModules.where((m) => m.implemented).toList();
    final text = state.camoText ?? '';
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          GrIconBox(AppGlyphs.vpn, running ? cs.primary : cs.outline, size: 46),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '伪装层',
                  style: AppTextStyle.subheadline
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurface),
                ),
                const SizedBox(height: 3),
                Text(
                  !installed ? '未安装' : (running ? '各伪装模块已生效' : '已关闭，点击开关开启'),
                  style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant, fontSize: 12),
                ),
                if (modules.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    children: [
                      for (final m in modules)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              m.name,
                              style: AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(color: cs.onSurfaceVariant, fontSize: 11),
                            ),
                            const SizedBox(width: 4),
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: installed && _moduleOn(m.id, text)
                                    ? cs.success
                                    : cs.outline,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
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
    );
  }
}

class _SrunAutoCard extends StatelessWidget {
  final AppState state;
  final RouterState st;

  const _SrunAutoCard({required this.state, required this.st});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final cfgOk = st.srunCfgOk;
    final on = cfgOk && st.srunAutoOn;
    final watch = st.watchRunning;
    final caption = !st.srunInstalled
        ? '深澜组件未安装'
        : (!cfgOk ? '需先填写深澜账号' : (watch ? '守护运行中，掉线自动重登' : '守护未运行'));
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          GrIconBox(AppGlyphs.sync, on ? cs.success : cs.outline, size: 46),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '深澜自动认证',
                  style: AppTextStyle.subheadline
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurface),
                ),
                const SizedBox(height: 3),
                Text(
                  caption,
                  style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          GrSwitch(
            value: on,
            onChanged: !cfgOk || state.busy
                ? null
                : (v) {
                    if (v) {
                      state.srunAuto(true);
                    } else {
                      state.srunAuto(false);
                    }
                  },
          ),
        ],
      ),
    );
  }
}

// ---------------- 内网 IP（大字 + 复制）与存储进度（FlClash 内网 IP/配置卡同构） ----------------

class _IpCard extends StatelessWidget {
  final AppState state;
  final Capabilities? caps;

  const _IpCard({required this.state, required this.caps});

  Future<void> _modeAction(BuildContext context, String action) async {
    final s = state;
    if (s.busy || s.connecting || !s.connected) return;
    if (action == 'on') {
      final ok = await confirmDialog(
        context,
        title: '切换到 Router 模式',
        message: '将执行 grayrouter-owrt router on：\n\n· LAN 会变更为 192.168.168.1，本软件连接会断开；\n· 需在 180 秒内用 192.168.168.1 重新连上并点「确认模式」，否则自动回滚 AP；\n· 切换后可用「设置 → 自动探测路由器」找回。\n\n确认切换？',
        confirmLabel: '切换 Router',
        danger: true,
      );
      if (ok != true) return;
      await s.routerOn();
      if (context.mounted) {
        showGrBanner(context, '已下发 router on：180 秒内用 192.168.168.1 连上后点「确认模式」');
      }
    } else if (action == 'off') {
      final ok = await confirmDialog(
        context,
        title: '切回 AP 桥接模式',
        message: '将执行 grayrouter-owrt router off：LAN 恢复 192.168.60.2，本软件连接会断开，可用「自动探测路由器」找回。\n\n确认切回 AP？',
        confirmLabel: '切回 AP',
        danger: true,
      );
      if (ok != true) return;
      await s.routerOff();
      if (context.mounted) showGrBanner(context, '已切回 AP 桥接模式');
    } else {
      await s.routerConfirm();
      if (context.mounted) showGrBanner(context, '已确认网络模式（不再自动回滚）');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final lan = caps?.lanIp.isEmpty ?? true ? '-' : caps!.lanIp;
    final isRouter = state.state?.isRouter == true;
    final rows = <(String, String)>[
      ('出口接口', caps?.netIface.isEmpty ?? true ? '-' : caps!.netIface),
      ('网关', caps?.gateway.isEmpty ?? true ? '-' : caps!.gateway),
      ('DNS', (caps?.dns.isEmpty ?? true) ? '-' : caps!.dns.take(2).join(' / ')),
      ('WAN IPv4', (caps?.wanIpv4.isEmpty ?? true) ? '—（AP 无）' : caps!.wanIpv4),
    ];
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DashHeader(
            accent: cs.primary,
            title: '内网 IP',
            trailing: MinIconButtonTheme(
              child: IconButton(
                tooltip: '复制内网 IP',
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: lan));
                  if (context.mounted) showGrBanner(context, '已复制 $lan');
                },
                icon: GlyphIcon(AppGlyphs.copy, size: 17),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            lan,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.title2
                .of(context, emphasized: true)
                .copyWith(color: cs.onSurface, letterSpacing: -0.3),
          ),
          const SizedBox(height: 10),
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: 6),
            Row(
              children: [
                SizedBox(
                  width: 64,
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
          const SizedBox(height: 14),
          _DashHeader(accent: cs.primary, title: '网络模式'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TonalButtonTheme(
                size: TonalButtonSize.section,
                child: TonalButton(
                  size: TonalButtonSize.section,
                  glyph: AppGlyphs.swap,
                  label: isRouter ? 'Router ✓' : '切 Router',
                  onPressed: state.busy ? null : () => _modeAction(context, isRouter ? 'confirm' : 'on'),
                ),
              ),
              TonalButtonTheme(
                size: TonalButtonSize.section,
                child: TonalButton(
                  size: TonalButtonSize.section,
                  glyph: AppGlyphs.undo,
                  label: '切回 AP',
                  onPressed: !isRouter || state.busy ? null : () => _modeAction(context, 'off'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isRouter
                ? 'Router 模式：若尚未点「Router ✓」确认，180 秒后会自动回滚 AP。'
                : 'AP 桥接模式：伪装仅对本机流量生效；接入校园网请切 Router。',
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant, fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _StoreCard extends StatelessWidget {
  final AppState state;
  final Capabilities? caps;

  const _StoreCard({required this.state, required this.caps});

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
      onDetail: () => state.showDetail(_storeDetailSpec(state)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DashHeader(
            accent: accent,
            title: '存储 overlay',
            trailing: Padding(
              padding: const EdgeInsets.only(right: 30),
              child: Text(
                '${usedPct ?? '-'}% 已用',
                style: AppTextStyle.subheadline.of(context).copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ),
          const SizedBox(height: 14),
          GrBar(segments: [
            (kb: used ?? 0, color: accent),
            (kb: free ?? 0, color: cs.surfaceContainerHighest),
          ]),
          const SizedBox(height: 8),
          Text(
            '${formatKb(used)} / ${formatKb(total)}（余 ${formatKb(free)}）',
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

// ---------------- 服务状态（右上角 > 打开右侧详情面板，含基础组件说明） ----------------

class _ServiceCard extends StatelessWidget {
  final AppState state;
  final RouterState st;
  final Capabilities? caps;

  const _ServiceCard({required this.state, required this.st, required this.caps});

  @override
  Widget build(BuildContext context) {
    final caps = this.caps;
    final cs = context.colorScheme;
    final os = (caps != null && caps.osId.isNotEmpty)
        ? '${caps.osId} ${caps.osRelease}'
        : 'OpenWrt';
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      onDetail: () => state.showDetail(_serviceDetailSpec(state)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DashHeader(
            accent: cs.success,
            title: '服务状态',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 34),
                  child: Text(
                    (caps?.model.isNotEmpty ?? false) ? caps!.model : 'OpenWrt 路由器',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                MinIconButtonTheme(
                  child: IconButton(
                    tooltip: '打开体检页',
                    onPressed: () => state.onNavigateOf?.call(4),
                    icon: GlyphIcon(AppGlyphs.target, size: 16),
                  ),
                ),
              ],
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
          const SizedBox(height: 10),
          Text(
            '基础组件是这套软件运行的前提（总控脚本 / 开机规则 / ua2f / 配置），点击右上角「>」查看各项用途。',
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant, fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }
}

// ---------------- 运行状态（右上角 > 打开右侧详情面板） ----------------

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
    final l1 = caps?.load1, l5 = caps?.load5, l15 = caps?.load15;

    Widget miniBar(double? pct, Color color) {
      final v = (pct?.clamp(0.0, 100.0) ?? 0).round();
      return ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: SizedBox(
          height: 6,
          child: Row(
            children: [
              Expanded(flex: v, child: ColoredBox(color: color)),
              Expanded(flex: 100 - v, child: ColoredBox(color: cs.surfaceContainerHighest)),
            ],
          ),
        ),
      );
    }

    Widget row(String label, String value, {Widget? bar}) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 72,
                child: Text(
                  label,
                  style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
                ),
              ),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.right,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: cs.onSurface, fontSize: 12.5),
                ),
              ),
            ],
          ),
          if (bar != null) ...[const SizedBox(height: 5), bar],
        ],
      );
    }

    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      onDetail: () => state.showDetail(_runDetailSpec(state)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DashHeader(
            accent: cpuColor,
            title: '运行状态',
          ),
          const SizedBox(height: 10),
          row('CPU 占用', cpu == null ? '—' : '${cpu.round()}%', bar: miniBar(cpu, cpuColor)),
          const SizedBox(height: 8),
          row('负载 1 分钟', l1 == null ? '—' : l1.toStringAsFixed(2),
              bar: miniBar(l1 == null ? null : l1 * 100, cs.primary)),
          const SizedBox(height: 6),
          row('负载 5 分钟', l5 == null ? '—' : l5.toStringAsFixed(2),
              bar: miniBar(l5 == null ? null : l5 * 100, cs.primary)),
          const SizedBox(height: 6),
          row('负载 15 分钟', l15 == null ? '—' : l15.toStringAsFixed(2),
              bar: miniBar(l15 == null ? null : l15 * 100, cs.primary)),
          const SizedBox(height: 8),
          row('连接数', caps?.conntrack == null ? '—' : '${caps!.conntrack}'),
          const SizedBox(height: 6),
          row('在线设备', caps?.leases == null ? '—（AP 由上级分配）' : '${caps!.leases}'),
          const SizedBox(height: 6),
          row('进程数', caps?.procs == null ? '—' : '${caps!.procs}'),
        ],
      ),
    );
  }
}

// ---------------- 内存（FlClash 内存信息卡同构） ----------------

class _MemCard extends StatelessWidget {
  final AppState state;
  final Capabilities? caps;

  const _MemCard({required this.state, required this.caps});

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
      onDetail: () => state.showDetail(_memDetailSpec(state)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DashHeader(
            accent: accent,
            title: '内存信息',
            trailing: Padding(
              padding: const EdgeInsets.only(right: 30),
              child: Text(
                '${usedPct ?? '-'}% 已用',
                style: AppTextStyle.subheadline.of(context).copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ),
          const SizedBox(height: 14),
          GrBar(segments: [
            (kb: memUsed ?? 0, color: accent),
            (kb: memAvail ?? 0, color: cs.surfaceContainerHighest),
          ]),
          const SizedBox(height: 8),
          Text(
            '${formatKb(memUsed)} / ${formatKb(memTotal)}（余 ${formatKb(memAvail)}）',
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
