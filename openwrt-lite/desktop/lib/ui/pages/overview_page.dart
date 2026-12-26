// 仪表盘 v3（0.7.3）：按 FlClash + UniFi/1Panel/B 端 Dashboard 调研结论重排 ——
// 信息零重复：Hero 只当状态总览+唯一主开关；资源三卡上移中部；低频入口全收「>」详情面板。
// 0.9.0.1：Hero 内嵌一行结论 + 唯一「下一步」按钮（见 core/guide.dart resolveHeroStep），
// 深澜卡未填账号时整行可点去填写，仪表盘可见期间每 20 秒静默只读刷新（不置 busy、失败静默）。
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/guide.dart';
import '../../core/models.dart';
import '../../core/traffic_meter.dart';
import '../detail_panel.dart';
import '../glyphs.dart';
import '../guide_actions.dart';
import '../widgets.dart';

class OverviewPage extends StatefulWidget {
  final AppState state;
  final void Function(int index) onNavigate;

  const OverviewPage({super.key, required this.state, required this.onNavigate});

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  AppState get state => widget.state;
  void Function(int index) get onNavigate => widget.onNavigate;
  Timer? _silentTimer;

  @override
  void initState() {
    super.initState();
    // 0.8.3.1：仪表盘可见期间才开 1Hz 流量采样；离开页面（dispose）即停，不空转 SSH。
    widget.state.traffic.watch();
    // 0.9.0.1（可选 E）：仪表盘可见期间每 20 秒静默只读刷新一次（不置 busy、不显示进度条）。
    _silentTimer = Timer.periodic(const Duration(seconds: 20), (_) => _silentTick());
  }

  void _silentTick() {
    if (!mounted) return;
    final s = widget.state;
    if (!s.connected || s.busy || s.connecting) return;
    unawaited(s.silentRefresh());
  }

  @override
  void didUpdateWidget(covariant OverviewPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.state, widget.state)) {
      oldWidget.state.traffic.unwatch();
      widget.state.traffic.watch();
    }
  }

  @override
  void dispose() {
    _silentTimer?.cancel();
    widget.state.traffic.unwatch();
    super.dispose();
  }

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
                    onPressed: () => onNavigate(3),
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
          // 0.7.5：FlClash 桌面仪表盘完整尺寸体系移植 ——
          // 4 列网格、列宽 min(room/4, 440) 封顶、固定行高（top 208 / control 64 / middle 176 / summary 120）、
          // 每张卡 SizedBox(宽=span(列数), 高=行高) 宽高全锁死，多余宽度变两侧留白整体居中。
          child: SingleChildScrollView(
            // 窄窗底部有悬浮液态玻璃 dock，留白随之加大（0.7.9）。
            padding: EdgeInsets.fromLTRB(24, 6, 28, grPageBottomInset(context)),
            child: Center(
              child: ConstrainedBox(
                // 4×440 + 3×14 = 1802：与 FlClash _maxColumnWidth 同款的总宽上限。
                constraints: const BoxConstraints(maxWidth: 1802),
                child: _desktopGrid(st, state),
              ),
            ),
          ),
        ),
        // 卡片右侧详情面板图层（FlClash 仪表盘同款）：遮罩只盖仪表盘，导航不受影响。
        DetailLayer(state: state),
      ],
    );
  }

  // ---- FlClash 桌面网格同款常量（lib/views/dashboard/dashboard.dart + layout.dart）----
  static const double _gap = 14;
  static const double _maxColumnWidth = 440;
  static const int _gridColumns = 4;
  // 行高（FlClash DashboardRowHeights standard 档；summary 行 0.7.7 起并入 middle）
  static const double _hTop = 208;
  static const double _hControl = 64;
  static const double _hMiddle = 176;

  Widget _desktopGrid(RouterState st, AppState state) {
    return LayoutBuilder(
      builder: (context, box) {
        final room = box.maxWidth;
        // FlClash：宽 <860 走 flow 配对布局，≥860 才进 4 列固定网格。
        if (room < 860) return _grid(context, room);
        // 每列宽度封顶（FlClash: column = min(room/列数, _maxColumnWidth)）。
        final column = ((room - _gap * (_gridColumns - 1)) / _gridColumns)
            .clamp(120.0, _maxColumnWidth);
        double span(int n) => column * n + _gap * (n - 1);
        Widget cell(Widget card, int cols, double height) => SizedBox(
              width: span(cols),
              height: height,
              child: card,
            );
        Widget gap() => const SizedBox(width: _gap);
        Widget row(List<Widget> cells) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < cells.length; i++) ...[
                  if (i > 0) gap(),
                  cells[i],
                ],
              ],
            );
        // 行结构完全对应 FlClash：top（状态+网速）/ control（模式+开关 tile）/ middle（1 列小卡）/ summary（2 列卡）。
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            row([
              cell(_HeroCard(state: state, st: st, caps: state.caps), 2, _hTop),
              cell(_SpeedPairCard(state: state), 2, _hTop),
            ]),
            const SizedBox(height: _gap),
            row([
              cell(_ModeBarCard(state: state), 2, _hControl),
              cell(_SrunTile(state: state, st: st), 2, _hControl),
            ]),
            const SizedBox(height: _gap),
            row([
              cell(_CamoStatusCard(state: state, st: st), 1, _hMiddle),
              cell(_RunCard(state: state), 1, _hMiddle),
              cell(_MemCard(state: state, caps: state.caps), 1, _hMiddle),
              cell(_StoreCard(state: state, caps: state.caps), 1, _hMiddle),
            ]),
            const SizedBox(height: _gap),
            row([
              cell(_DevicesCard(state: state), 2, _hMiddle),
              cell(
                _ServiceSummaryCard(state: state, st: st, caps: state.caps),
                1,
                _hMiddle,
              ),
              cell(_IpSummaryCard(state: state, caps: state.caps), 1, _hMiddle),
            ]),
          ],
        );
      },
    );
  }

  Widget _grid(BuildContext context, double w) {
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

  Widget _grid2(BuildContext context) {
    final st = state.state!;
    return Column(
      spacing: 14,
      children: [
        // 0.7.5 修复：Hero 状态卡在 flow 布局里也要置顶（FlClash flow 同款，任何宽度都不消失）。
        _HeroCard(state: state, st: st, caps: state.caps),
        _row(context, [
          _SpeedCard(state: state, up: true),
          _SpeedCard(state: state, up: false),
        ]),
        _row(context, [
          _ModeBarCard(state: state),
          _SrunTile(state: state, st: st),
        ]),
        _row(context, [
          _CamoStatusCard(state: state, st: st),
          _RunCard(state: state),
        ]),
        _row(context, [
          _MemCard(state: state, caps: state.caps),
          _StoreCard(state: state, caps: state.caps),
        ]),
        _DevicesCard(state: state),
        _row(context, [
          _IpCard(state: state, caps: state.caps),
          _ServiceCard(state: state, st: st, caps: state.caps),
        ]),
      ],
    );
  }

  Widget _grid1(BuildContext context) {
    final st = state.state!;
    return Column(
      spacing: 14,
      children: [
        _HeroCard(state: state, st: st, caps: state.caps),
        _SpeedCard(state: state, up: true),
        _SpeedCard(state: state, up: false),
        _ModeBarCard(state: state),
        _SrunTile(state: state, st: st),
        _CamoStatusCard(state: state, st: st),
        _RunCard(state: state),
        _MemCard(state: state, caps: state.caps),
        _StoreCard(state: state, caps: state.caps),
        _DevicesCard(state: state),
        _IpCard(state: state, caps: state.caps),
        _ServiceCard(state: state, st: st, caps: state.caps),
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
        final meter = state.traffic;
        final speed = (up ? meter.latestUp : meter.latestDown) ??
            (up ? state.netUpBps : state.netDownBps);
        final peak = up ? meter.peakUp : meter.peakDown;
        final total = up ? caps?.netTxBytes : caps?.netRxBytes;
        final devs = caps?.netDevs ?? const <NetDevBytes>[];
        final shareTotal = devs.fold<int>(
            0, (s, d) => s + (up ? d.txBytes : d.rxBytes));
        return [
          GrDetailSection(title: '出口接口', rows: [
            GrDetailRow(
              label: '实时速率',
              value: _fmtSpeed(speed),
              note: meter.revision > 0 ? '仪表盘可见时 1Hz 采样（最近 30 秒窗口）' : null,
            ),
            GrDetailRow(
              label: '窗口峰值',
              value: _fmtSpeed(peak),
              note: '最近 30 秒滑动窗口内最高速率（FlClash 同款 30 点）',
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
      // 0.7.3：体检页入口从卡片 header 挪进面板（低频入口收进抽屉）。
      action: GrDetailPanelAction(
        label: '打开体检页',
        onTap: () {
          state.closeDetail();
          state.onNavigateOf?.call(2);
        },
      ),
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
    final step = resolveHeroStep(connected: state.connected, connecting: state.connecting, st: st);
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
                // 0.9.0.1：一行结论 + 唯一「下一步」按钮（替换原先重复的伪装/模式/校验胶囊）。
                _HeroConclusion(state: state, step: step),
                const SizedBox(height: 8),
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

/// Hero 顶部的一行结论 + 唯一「下一步」按钮（0.9.0.1）。
/// 文案/动作来自纯逻辑 resolveHeroStep（core/guide.dart）；按钮只调用既有 AppState 方法或跳页，
/// 完成后 AppState 自身刷新状态，Hero 按最新状态自动呈现下一步（无向导页、无步骤记忆）。
class _HeroConclusion extends StatelessWidget {
  final AppState state;
  final HeroStep step;

  const _HeroConclusion({required this.state, required this.step});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final ok = step.tone == GuideTone.ok;
    final tone = switch (step.tone) {
      GuideTone.ok => GrTone.ok,
      GuideTone.warn => GrTone.warn,
      GuideTone.fail => GrTone.fail,
      GuideTone.info => GrTone.info,
      GuideTone.neutral => GrTone.neutral,
    };
    final fg = grToneFg(context, tone);
    final Glyph glyph = switch (step.tone) {
      GuideTone.ok => AppGlyphs.checkCircle,
      GuideTone.warn => AppGlyphs.warning,
      GuideTone.fail => AppGlyphs.error,
      _ => AppGlyphs.info,
    };
    return Row(
      children: [
        GlyphIcon(glyph, size: 16, color: fg),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            step.text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.subheadline
                .of(context, emphasized: true)
                .copyWith(color: ok ? fg : cs.onSurface, height: 1.3),
          ),
        ),
        if (step.hasAction) ...[
          const SizedBox(width: 10),
          FilledButton.icon(
            onPressed: state.busy || state.connecting
                ? null
                : () => runGuideAction(
                      context,
                      state,
                      step.action,
                      navigate: (i) => state.onNavigateOf?.call(i),
                    ),
            icon: GlyphIcon(guideActionGlyph(step.action), size: 16),
            label: Text(step.buttonLabel),
          ),
        ],
      ],
    );
  }
}

// ---------------- 上传 / 下载（FlClash 双卡同构 + 0.8.3.1 实时曲线） ----------------

/// 实时流量曲线：FlClash SpeedCard 同源组件（prism_ui LineChart）。
/// 30 点滚动窗口 / 最小满量程 8 KiB/s / 基线贴底；数据来自 TrafficMeter 独立通知，
/// 仅本磁贴局部重建（1Hz），不带动 Shell 整页刷新。
class _SpeedChart extends StatelessWidget {
  final TrafficMeter meter;
  final bool up;
  final Color color;

  const _SpeedChart({required this.meter, required this.up, required this.color});

  @override
  Widget build(BuildContext context) {
    return LineChart(
      values: up ? meter.upSamples : meter.downSamples,
      revision: meter.revision,
      capacity: kTrafficWindow,
      minScale: kTrafficMinScale,
      color: color,
      baselineRatio: 1,
    );
  }
}

/// 上传/下载磁贴（0.8.3.1）：FlClash SpeedCard 同构——底层 88 高实时曲线，
/// 上层标题（含 30 秒窗口峰值）、大号速率、累计与接口；桌面 top 行的 pair 卡、
/// flow/窄屏单卡共用（统一 208 高，与 FlClash 桌面卡同尺寸）。
class _SpeedInner extends StatelessWidget {
  final AppState state;
  final bool up;

  const _SpeedInner({required this.state, required this.up});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final accent = up ? cs.primary : cs.success;
    final meter = state.traffic;
    return AnimatedBuilder(
      animation: meter,
      builder: (context, _) {
        final caps = state.caps;
        final speed = (up ? meter.latestUp : meter.latestDown) ??
            (up ? state.netUpBps : state.netDownBps);
        final total = up ? caps?.netTxBytes : caps?.netRxBytes;
        final peak = up ? meter.peakUp : meter.peakDown;
        final iface = caps?.netIface ?? '';
        return Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 88,
              child: _SpeedChart(meter: meter, up: up, color: accent),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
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
                      Text(
                        '峰值 ${_fmtSpeed(peak)}',
                        maxLines: 1,
                        style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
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
                    '累计 ${_fmtBytes(total)} · 接口 ${iface.isEmpty ? '-' : iface}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant, fontSize: 12),
                  ),
                  // 给底层 88 高曲线留出呼吸空间（208 固定高的网格卡里为空白；flow 单卡撑起同等高度）。
                  const SizedBox(height: 58),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SpeedCard extends StatelessWidget {
  final AppState state;
  final bool up;

  const _SpeedCard({required this.state, required this.up});

  @override
  Widget build(BuildContext context) {
    return GrCard(
      radius: 28,
      padding: EdgeInsets.zero,
      clip: true,
      onDetail: () => state.showDetail(_speedDetailSpec(state, up: up)),
      child: SizedBox(
        height: 208,
        child: _SpeedInner(state: state, up: up),
      ),
    );
  }
}

/// 桌面 top 行右侧：上传/下载对半合体卡（FlClash networkSpeed 卡同构，span 2 × 208）。
class _SpeedPairCard extends StatelessWidget {
  final AppState state;

  const _SpeedPairCard({required this.state});

  @override
  Widget build(BuildContext context) {
    return GrCard(
      radius: 28,
      padding: EdgeInsets.zero,
      clip: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _SpeedInner(state: state, up: true),
          ),
          Container(
            width: 1,
            color: context.colorScheme.outline.withValues(alpha: 0.25),
          ),
          Expanded(
            child: _SpeedInner(state: state, up: false),
          ),
        ],
      ),
    );
  }
}

// ---------------- 控制行与状态卡：伪装状态 / 深澜开关 tile / 模式分段条（FlClash 同构） ----------------

/// 网络模式分段条（FlClash OutboundModeBar 同构：span 2 × 64，纯分段控件）。
/// 模式切换的确认弹窗与 180 秒回滚提示见 ui/guide_actions.dart 的 modeAction（0.9.0.1 起 Hero/体检共用）。
class _ModeBarCard extends StatelessWidget {
  final AppState state;

  const _ModeBarCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final isRouter = state.state?.isRouter == true;
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SegmentedControl<int>(
            segments: const [(0, 'AP 桥接'), (1, 'Router 路由')],
            value: isRouter ? 1 : 0,
            onChanged: (int v) {
              if (state.busy) return;
              if (v == 1 && isRouter) {
                modeAction(context, state, 'confirm');
              } else if (v == 1) {
                modeAction(context, state, 'on');
              } else if (!isRouter) {
                modeAction(context, state, 'off');
              }
            },
          ),
        ],
      ),
    );
  }
}

class _CamoStatusCard extends StatelessWidget {
  final AppState state;
  final RouterState st;

  const _CamoStatusCard({required this.state, required this.st});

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
    // 0.7.3：开关已去重（Hero 大圆是唯一伪装开关），本卡只展示状态与分项。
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
                Row(
                  children: [
                    Text(
                      '伪装层',
                      style: AppTextStyle.subheadline
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurface),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(
                      !installed ? '未安装' : (running ? '运行中' : '已关闭'),
                      tone: !installed ? GrTone.neutral : (running ? GrTone.ok : GrTone.warn),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  !installed ? '未安装' : (running ? '各伪装模块已生效' : '已关闭，点上方大圆开关开启'),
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
        ],
      ),
    );
  }
}

/// 深澜自动认证开关 tile（FlClash NetworkTakeoverTile 同构：控制行 64 高单行）。
class _SrunTile extends StatelessWidget {
  final AppState state;
  final RouterState st;

  const _SrunTile({required this.state, required this.st});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final cfgOk = st.srunCfgOk;
    // 0.9.0.1（C）：组件已装但账号没填好时整行可点 → 组件页深澜配置（自动展开）。
    final needFill = st.srunInstalled && !cfgOk;
    final on = cfgOk && st.srunAutoOn;
    final watch = st.watchRunning;
    final caption = !st.srunInstalled
        ? '组件未安装'
        : (!cfgOk ? '需先填账号' : (watch ? '守护运行中' : '守护未运行'));
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      onTap: needFill && !state.busy
          ? () {
              state.pendingComponentExpand = 'srun';
              state.onNavigateOf?.call(1);
            }
          : null,
      child: Row(
        children: [
          GrIconBox(AppGlyphs.sync, on ? (watch ? cs.success : cs.warning) : cs.outline, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '深澜自动认证',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.subheadline
                  .of(context, emphasized: true)
                  .copyWith(color: cs.onSurface),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            caption,
            style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant, fontSize: 12),
          ),
          if (needFill) ...[
            const SizedBox(width: 4),
            GlyphIcon(AppGlyphs.chevronForward, size: 14, color: cs.onSurfaceVariant),
          ],
          const SizedBox(width: 12),
          GrSwitch(
            value: on,
            semanticLabel: '深澜自动认证',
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

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    // 去重：模式切换统一由控制行 _ModeBarCard 提供（flow 布局下本卡曾重复渲染同一条
    // AP 桥接 | Router 路由 分段条）；内网 IP 与出口接口已在 Hero 卡展示，本卡只留网关/DNS/WAN。
    final rows = <(String, String)>[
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
            title: '网络信息',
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
        ],
      ),
    );
  }
}

// ---------------- 连接设备（0.7.7：Wi-Fi 关联站点 + ARP 邻居，span 2 × 176） ----------------

GrDetailSpec _devicesDetailSpec(AppState state) => GrDetailSpec(
      title: '连接设备 · 详情',
      build: () {
        final devs = state.devices;
        final wifi = devs.where((d) => d.isWifi).toList();
        final wired = devs.where((d) => !d.isWifi).toList();
        GrDetailRow row(LanDevice d) {
          // 0.9.0.1（F）：显示 0.8.5 路由器端 devices 已取到的连接时长（秒 → 人话；有线/邻居为 '-' 不显示）。
          final dur = connectedDurationCn(d.connected);
          return GrDetailRow(
            label: d.label,
            value: d.isWifi ? '${d.band} ${d.signal}dBm' : (d.band == '-' ? '有线/邻居' : d.band),
            note: '${d.mac} · 接口 ${d.iface}${d.hostname != '-' ? ' · 主机 ${d.hostname}' : ''}'
                '${dur != null ? ' · 已连接 $dur' : ''}',
          );
        }
        return [
          GrDetailSection(title: 'Wi-Fi 关联站点（${wifi.length}）', rows: [
            if (wifi.isEmpty)
              const GrDetailRow(label: '暂无设备关联到本路由器 Wi-Fi', value: '—')
            else
              for (final d in wifi) row(d),
          ]),
          GrDetailSection(title: '有线 / ARP 邻居（${wired.length}）', rows: [
            if (wired.isEmpty)
              const GrDetailRow(label: '暂无邻居记录', value: '—')
            else
              for (final d in wired) row(d),
          ]),
          const GrDetailSection(title: '', rows: [
            GrDetailRow(
              label: '数据范围',
              value: '',
              note: 'AP 模式显示关联到本路由器 Wi-Fi 的设备与同网段 ARP 邻居（DHCP 在上级，主机名仅 Router 模式可显示）。',
            ),
          ]),
        ];
      },
    );

class _DevicesCard extends StatelessWidget {
  final AppState state;

  const _DevicesCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final devs = state.devices;
    final wifi = devs.where((d) => d.isWifi).length;
    final wired = devs.length - wifi;
    final shown = devs.take(3).toList();
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      onDetail: () => state.showDetail(_devicesDetailSpec(state)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                '${devs.length}',
                style: AppTextStyle.largeTitle
                    .of(context, emphasized: true)
                    .copyWith(color: cs.onSurface, letterSpacing: -0.5),
              ),
              const SizedBox(width: 10),
              Text(
                '台连接设备',
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
              const Spacer(),
              StatusPill('Wi-Fi $wifi', tone: GrTone.info),
              const SizedBox(width: 6),
              StatusPill('有线邻居 $wired', tone: GrTone.neutral),
            ],
          ),
          const SizedBox(height: 10),
          if (shown.isEmpty)
            Text(
              '暂无设备记录（关联 Wi-Fi 或产生流量后出现）',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant, fontSize: 12, height: 1.4),
            )
          else
            for (final (i, d) in shown.indexed) ...[
              if (i > 0) const SizedBox(height: 5),
              Row(
                children: [
                  GlyphIcon(
                    d.isWifi ? AppGlyphs.wifi : AppGlyphs.target,
                    size: 14,
                    color: d.isWifi ? cs.primary : cs.outline,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      d.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: cs.onSurface, fontSize: 12.5),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    d.isWifi ? '${d.band} ${d.signal}dBm' : '有线/邻居',
                    style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant, fontSize: 11),
                  ),
                ],
              ),
            ],
          const SizedBox(height: 8),
          Text(
            'AP 模式：关联本机 Wi-Fi 的设备 + 同网段 ARP 邻居（DHCP 在上级）',
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.outline, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

/// 内网/网络摘要卡（FlClash IntranetIpCard 同构：summary 行 span 2 × 120，横排三项）。
class _IpSummaryCard extends StatelessWidget {
  final AppState state;
  final Capabilities? caps;

  const _IpSummaryCard({required this.state, required this.caps});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final rows = <(String, String)>[
      ('网关', caps?.gateway.isEmpty ?? true ? '-' : caps!.gateway),
      ('DNS', (caps?.dns.isEmpty ?? true) ? '-' : caps!.dns.take(2).join(' / ')),
      ('WAN IPv4', (caps?.wanIpv4.isEmpty ?? true) ? '—（AP 无）' : caps!.wanIpv4),
    ];
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DashHeader(accent: cs.primary, title: '网络信息'),
          const SizedBox(height: 10),
          // 单列卡宽度下横排三项会把 IP 挤成「192.168....」，改为纵排两列（标签 + 完整值）。
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: 6),
            Row(
              children: [
                SizedBox(
                  width: 62,
                  child: Text(
                    r.$1,
                    style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                Expanded(
                  child: Text(
                    r.$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.footnote
                        .of(context, emphasized: true)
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

/// 服务摘要卡（summary 行 span 2 × 120，横排：系统版本 + SSH/组件版本胶囊）。
class _ServiceSummaryCard extends StatelessWidget {
  final AppState state;
  final RouterState st;
  final Capabilities? caps;

  const _ServiceSummaryCard({required this.state, required this.st, required this.caps});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final os = (caps != null && caps!.osId.isNotEmpty)
        ? '${caps!.osId} ${caps!.osRelease}'
        : 'OpenWrt';
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(16),
      onDetail: () => state.showDetail(_serviceDetailSpec(state)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DashHeader(accent: cs.success, title: '服务状态'),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  os,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.subheadline
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurface, letterSpacing: -0.3),
                ),
              ),
              const SizedBox(width: 12),
              StatusPill('SSH 已连接', tone: GrTone.ok, glyph: AppGlyphs.checkCircle),
              const SizedBox(width: 8),
              StatusPill('组件 v${st.ver}', tone: GrTone.info, glyph: AppGlyphs.layers),
            ],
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
    // 0.9.1.1：强调色随主题派生（原写死 #FF9F0A），换主题不再露馅。
    final accent = cs.warning;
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
          // 0.7.3：型号/校验/运行时长已去重（Hero 卡），右上角只留「>」；体检入口挪进详情面板。
          _DashHeader(
            accent: cs.success,
            title: '服务状态',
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
              StatusPill('组件 v${st.ver}', tone: GrTone.info, glyph: AppGlyphs.layers),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '基础组件是这套软件运行的前提（总控脚本 / 开机规则 / ua2f / 配置），点击右上角「>」查看各项用途与体检入口。',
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
    // 0.9.1.1：强调色随主题派生（原写死 #BF5AF2），换主题不再露馅。
    final accent = cs.tertiary;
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
