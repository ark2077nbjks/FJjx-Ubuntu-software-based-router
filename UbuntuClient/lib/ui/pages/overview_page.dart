// 总览：FlClash v0.9.3 仪表盘同款布局（4 列 / 2 列 / 单列自适应 + standard / compact 密度）。
//
// 布局对照（FlClash lib/views/dashboard/dashboard.dart → Ubuntu 软路由数据）：
//   CurrentOutboundCard (2 列)      → 运行状态 hero（主机名 / 在线 / WAN / 运行时长 / 负载温度）
//   SpeedCard 上传 + SpeedCard 下载 → 实时速率（/proc/net/dev → 同款 prism_ui LineChart）
//   OutboundModeBar (2 列)          → 无线频段 5 GHz / 2.4 GHz（band.env，确认后 ctl wifi-2g/5g）
//   NetworkTakeoverTile ×2          → 自动刷新 / 实时速率（客户端本地开关）
//   IntranetIpCard                  → 内网地址（无线 AP / 有线 LAN，可复制）
//   ProfilesCard                    → 存储（已用/总量，进度条同 FlClash MemoryInfo）
//   ServiceStatusCard               → 服务状态（systemd 单元 2×2 + 全部）
//   MemoryInfo                      → 内存（已用/总量，进度条）
//   ConnectionsTable / ProxyGroups  → 物理网卡表 + 系统信息（窗口够高时出现）
//   ConnectionStats / ProxySummary  → 在线设备 / 物理网卡 / 服务正常 + 网卡摘要（窗口不够高时）
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/host_stats.dart';
import '../../core/models.dart';
import '../glyphs.dart';
import '../widgets.dart';
import '../breakpoints.dart';

// ---------------------------------------------------------------------------
// 断点与密度（与 FlClash layout.dart 一致）
// ---------------------------------------------------------------------------

enum _Density { standard, compact, mobile }

const double _kMinDesktopWidth = GrBreakpoints.overviewMinDesktop;
const double _kMinFourColumnWidth = GrBreakpoints.overviewMinFourColumn;
const double _kMinStandardFourColumnWidth = GrBreakpoints.overviewMinStandardFourColumn;
const double _kMinStandardHeight = 824;
const double _kMaxColumnWidth = 440;

int _columnsOf(double width) => width < _kMinFourColumnWidth ? 2 : 4;

_Density _densityOf(Size size) {
  if (size.width < _kMinDesktopWidth) return _Density.mobile;
  final narrow = _columnsOf(size.width) == 4 && size.width < _kMinStandardFourColumnWidth;
  return narrow || size.height < _kMinStandardHeight ? _Density.compact : _Density.standard;
}

class _DashScope extends InheritedWidget {
  final _Density density;
  final double scale;
  const _DashScope({required this.density, required this.scale, required super.child});

  static _DashScope of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<_DashScope>()!;

  @override
  bool updateShouldNotify(_DashScope oldWidget) => density != oldWidget.density || scale != oldWidget.scale;
}

EdgeInsets _cardPadding(_Density d) => switch (d) {
  _Density.standard => const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
  _Density.compact => const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
  _Density.mobile => const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
};

double _cardRadius(_Density d) => d == _Density.mobile ? 34 : 32;

/// 仪表盘文字角色（同 FlClash DashboardText）。
abstract final class _Dt {
  static TextStyle cardTitle(BuildContext c) =>
      AppTextStyle.footnote.of(c, emphasized: true).copyWith(color: c.colorScheme.onSurfaceVariant);

  static TextStyle label(BuildContext c, {Color? color}) =>
      AppTextStyle.caption1.of(c).toTabular.copyWith(color: color ?? c.colorScheme.onSurfaceVariant);

  static TextStyle figure(BuildContext c, AppTextStyle s, {Color? color}) =>
      s.of(c, emphasized: true).toTabular.copyWith(color: color, letterSpacing: -0.02 * s.size);

  static TextStyle unit(BuildContext c, [AppTextStyle s = AppTextStyle.subheadline]) =>
      s.of(c, emphasized: true).copyWith(color: c.colorScheme.onSurfaceVariant);

  static TextStyle rowTitle(BuildContext c) => AppTextStyle.subheadline.of(c, emphasized: true);
}

Color _series2(BuildContext c) =>
    Color.alphaBlend(c.colorScheme.primary.withValues(alpha: 0.45), SurfaceLevel.card.colorOf(c.colorScheme));

Color _blockColor(BuildContext c) => SurfaceLevel.block.colorOf(c.colorScheme);

Color _insetColor(BuildContext c) => SurfaceLevel.inset.colorOf(c.colorScheme);

// ---------------------------------------------------------------------------
// 数字格式化
// ---------------------------------------------------------------------------

({String value, String unit}) _human(num bytes, [String suffix = '']) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = bytes.isNegative ? 0.0 : bytes.toDouble();
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  final String s;
  if (i == 0 || v >= 100) {
    s = v.round().toString();
  } else {
    s = v.toStringAsFixed(1);
  }
  return (value: s, unit: '${units[i]}$suffix');
}

String _bytesText(num b) {
  final h = _human(b);
  return '${h.value} ${h.unit}';
}

String _rateText(num bps) {
  final h = _human(bps, '/s');
  return '${h.value} ${h.unit}';
}

String _pct(num used, num total) => total <= 0 ? '—' : '${(used * 100 / total).round()}%';

String _fmtUptime(double sec) {
  if (sec <= 0) return '—';
  final total = sec.round();
  final days = total ~/ 86400;
  final hours = (total % 86400) ~/ 3600;
  final mins = (total % 3600) ~/ 60;
  if (days > 0) return hours > 0 ? '$days 天 $hours 小时' : '$days 天';
  if (hours > 0) return '$hours 小时 $mins 分';
  return '$mins 分钟';
}

String _ipOnly(String addr) {
  final i = addr.indexOf('/');
  return i < 0 ? addr : addr.substring(0, i);
}

String _shortIfName(String name) => name.length > 12 ? '${name.substring(0, 9)}…' : name;

String _roleName(IfInfo n, RolesInfo? r) {
  if (r != null && n.name == r.wanIf) return 'WAN';
  if (n.isAp) return 'AP';
  if (n.addr.isNotEmpty) return 'LAN';
  return '—';
}

Future<void> _copyText(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showGrBanner(context, '已复制 $text');
}

// ---------------------------------------------------------------------------
// 页面
// ---------------------------------------------------------------------------

class OverviewPage extends StatefulWidget {
  final AppState state;
  final void Function(int index)? onNavigate;

  const OverviewPage({super.key, required this.state, this.onNavigate});

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  @override
  void initState() {
    super.initState();
    widget.state.startSampling();
    // 联调钩子：USR_OPEN_TREND=1 时自动打开「流量趋势」面板（截图/验收用，不影响正常使用）。
    if (Platform.environment['USR_OPEN_TREND'] == '1') {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        if (mounted) unawaited(_openTrafficTrend(context, widget.state));
      });
    }
  }

  @override
  void dispose() {
    widget.state.stopSampling();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
        final room = constraints.biggest / scale;
        final density = _densityOf(room);
        final columns = density == _Density.mobile ? 1 : _columnsOf(room.width);
        final gap = columns == 1 ? 8.0 : (room.width >= _kMinStandardFourColumnWidth ? 16.0 : 12.0);
        return _DashScope(
          density: density,
          scale: scale,
          child: columns == 1
              ? _buildSingle(context, constraints, s, gap, scale)
              : _buildGrid(context, constraints, s, density, columns, gap, scale),
        );
      },
    );
  }

  // 4 列 / 2 列：FlClash 桌面仪表盘骨架
  Widget _buildGrid(
    BuildContext context,
    BoxConstraints constraints,
    AppState s,
    _Density density,
    int columns,
    double gap,
    double scale,
  ) {
    final base = const EdgeInsets.fromLTRB(24, 6, 28, 24);
    final inner = constraints.maxWidth - base.horizontal - gap * (columns - 1);
    final column = math.min(inner / columns, _kMaxColumnWidth * scale);
    final inset = (inner - column * columns) / 2;
    final padding = base.copyWith(left: base.left + inset, right: base.right + inset);

    final compact = density != _Density.standard;
    final topH = (compact ? 176.0 : 208.0) * scale;
    final controlH = (compact ? 56.0 : 64.0) * scale;
    final middleH = (compact ? 152.0 : 176.0) * scale;
    final summaryH = (compact ? 112.0 : 120.0) * scale;
    final tableMinH = (compact ? 224.0 : 252.0) * scale;

    double span(int n) => column * n + gap * (n - 1);
    Widget row(List<(int, Widget)> cards) => Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: gap,
      children: [for (final (n, card) in cards) SizedBox(width: span(n), child: card)],
    );
    Widget sized(double h, Widget child) => SizedBox(height: h, child: child);

    final hero = _StatusHeroCard(state: s);
    final up = _SpeedCard(state: s, up: true);
    final down = _SpeedCard(state: s, up: false);
    final band = _BandBar(state: s, onMore: widget.onNavigate == null ? null : () => widget.onNavigate!(2));
    final tRefresh = _ToggleTile(
      glyph: AppGlyphs.refresh,
      title: '自动刷新',
      subtitle: s.autoRefresh ? '每 15 秒刷新' : '已关闭',
      value: s.autoRefresh,
      onChanged: s.setAutoRefresh,
    );
    final tSpeed = _ToggleTile(
      glyph: AppGlyphs.speed,
      title: '实时速率',
      subtitle: s.liveSpeed ? '每 2 秒采样' : '已暂停',
      value: s.liveSpeed,
      onChanged: s.setLiveSpeed,
    );
    final lan = _LanIpCard(state: s);
    final storage = _MeterCard.storage(s);
    final services = _ServiceStatusCard(state: s);
    final memory = _MeterCard.memory(s);

    if (columns == 2) {
      // FlClash 两列布局：hero 整行 → 速率一对 → 模式条 → 开关一对 → 中间两行 → 摘要整行
      return SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: [
            sized(topH, hero),
            sized(topH, row([(1, up), (1, down)])),
            sized(controlH, band),
            sized(controlH, row([(1, tRefresh), (1, tSpeed)])),
            sized(middleH, row([(1, lan), (1, storage)])),
            sized(middleH, row([(1, services), (1, memory)])),
            sized(
              summaryH,
              row([
                (1, _QuickStatsCard(state: s, onNavigate: widget.onNavigate)),
                (1, _NicSummaryCard(state: s)),
              ]),
            ),
          ],
        ),
      );
    }

    final rows = <Widget>[
      sized(topH, row([(2, hero), (1, up), (1, down)])),
      sized(controlH, row([(2, band), (1, tRefresh), (1, tSpeed)])),
      sized(middleH, row([(1, lan), (1, storage), (1, services), (1, memory)])),
    ];
    final rowsHeight = padding.vertical + topH + controlH + middleH + gap * 3;
    final tablesFit = constraints.maxHeight >= rowsHeight + tableMinH;
    final fills = constraints.maxHeight >= rowsHeight + summaryH;
    final summary = row([
      (2, _QuickStatsCard(state: s, onNavigate: widget.onNavigate)),
      (2, _NicSummaryCard(state: s)),
    ]);
    final Widget bottom;
    if (tablesFit) {
      bottom = Expanded(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: [
            Expanded(flex: 3, child: _NicTableCard(state: s)),
            Expanded(flex: 2, child: _SystemInfoCard(state: s)),
          ],
        ),
      );
    } else if (fills) {
      bottom = Expanded(child: summary);
    } else {
      bottom = sized(summaryH, summary);
    }

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: SizedBox(
        height: fills ? constraints.maxHeight : null,
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: gap,
            children: [...rows, bottom],
          ),
        ),
      ),
    );
  }

  // 单列（窗口很窄）：FlClash 手机端同样是单列卡片流；这里纵向堆叠，避免并排挤压文字。
  Widget _buildSingle(BuildContext context, BoxConstraints constraints, AppState s, double gap, double scale) {
    final side = math.max(16.0, (constraints.maxWidth - 560.0) / 2);
    final padding = EdgeInsets.fromLTRB(side, 6, side, 24);
    final topH = 176.0 * scale;
    final controlH = 56.0 * scale;
    final middleH = 152.0 * scale;
    final summaryH = 112.0 * scale;
    Widget sized(double h, Widget child) => SizedBox(height: h, child: child);

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: gap,
        children: [
          sized(topH, _StatusHeroCard(state: s)),
          sized(topH, _SpeedCard(state: s, up: true)),
          sized(topH, _SpeedCard(state: s, up: false)),
          sized(controlH, _BandBar(state: s, onMore: widget.onNavigate == null ? null : () => widget.onNavigate!(2))),
          sized(
            controlH,
            _ToggleTile(
              glyph: AppGlyphs.refresh,
              title: '自动刷新',
              subtitle: s.autoRefresh ? '每 15 秒刷新' : '已关闭',
              value: s.autoRefresh,
              onChanged: s.setAutoRefresh,
            ),
          ),
          sized(
            controlH,
            _ToggleTile(
              glyph: AppGlyphs.speed,
              title: '实时速率',
              subtitle: s.liveSpeed ? '每 2 秒采样' : '已暂停',
              value: s.liveSpeed,
              onChanged: s.setLiveSpeed,
            ),
          ),
          sized(middleH, _LanIpCard(state: s)),
          sized(middleH, _MeterCard.storage(s)),
          sized(middleH, _ServiceStatusCard(state: s)),
          sized(middleH, _MeterCard.memory(s)),
          sized(summaryH, _QuickStatsCard(state: s, onNavigate: widget.onNavigate)),
          sized(summaryH, _NicSummaryCard(state: s)),
          sized(224.0 * scale, _NicTableCard(state: s)),
          sized(252.0 * scale, _SystemInfoCard(state: s)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 小件：状态胶囊、卡片小图标按钮、图例
// ---------------------------------------------------------------------------

enum _ChipTone { idle, ok, warn }

class _Chip extends StatelessWidget {
  final String label;
  final _ChipTone tone;
  final bool dot;

  const _Chip(this.label, {this.tone = _ChipTone.idle, this.dot = false});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final (bg, fg) = switch (tone) {
      _ChipTone.idle => (_blockColor(context), cs.onSurfaceVariant),
      _ChipTone.ok => (cs.successContainer, cs.onSuccessContainer),
      _ChipTone.warn => (cs.warningContainer, cs.onWarningContainer),
    };
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: ShapeDecoration(color: bg, shape: AppShape.full),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          if (dot)
            DecoratedBox(
              decoration: ShapeDecoration(color: fg, shape: AppShape.circle),
              child: const SizedBox.square(dimension: 6),
            ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1.of(context, emphasized: true).copyWith(color: fg),
          ),
        ],
      ),
    );
  }
}

/// 卡片右上角小图标按钮（同 FlClash DashboardIconButton：32 见方，允许盖出 24 高的表头）。
class _CardIconButton extends StatelessWidget {
  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onPressed;

  const _CardIconButton({required this.glyph, required this.tooltip, this.onPressed});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return SizedBox(
      width: 32,
      child: OverflowBox(
        fit: OverflowBoxFit.deferToChild,
        minHeight: 32,
        maxHeight: 32,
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
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  final String value;

  const _Legend({required this.color, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(color: color, shape: AppShape.circle),
          child: const SizedBox.square(dimension: 8),
        ),
        Text(label, style: _Dt.label(context)),
        Text(value, style: AppTextStyle.footnote.of(context, emphasized: true).toTabular),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Row 1：运行状态 hero（FlClash CurrentOutboundCard 位）
// ---------------------------------------------------------------------------

class _StatusHeroCard extends StatelessWidget {
  final AppState state;
  const _StatusHeroCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final scope = _DashScope.of(context);
    final d = scope.density;
    final compact = d != _Density.standard;
    final st = state.stats;
    final host = (st?.hostname.isNotEmpty ?? false)
        ? st!.hostname
        : (state.hostname.isNotEmpty ? state.hostname : '—');
    final online = st?.pingOk ?? false;
    final tried = st?.pingTried ?? false;
    final pingLabel = !tried
        ? '外网未探测'
        : online
        ? '外网 ${st!.pingMs!.toStringAsFixed(0)} ms'
        : '外网不可达';
    final wan = state.roles?.wanIf ?? '';
    final os = (st?.osName.isNotEmpty ?? false) ? st!.osName : state.osName;

    final badge = compact ? 40.0 : 48.0;
    final figStyle = compact ? AppTextStyle.title2 : AppTextStyle.title1;
    final btnSize = compact ? 84.0 : 104.0;
    final btnSlot = compact ? 100.0 : 120.0;
    final cellGap = compact ? 22.0 : 28.0;

    final chips = <Widget>[
      _Chip(
        pingLabel,
        tone: online ? _ChipTone.ok : (tried ? _ChipTone.warn : _ChipTone.idle),
        dot: online,
      ),
      if (wan.isNotEmpty) _Chip('WAN $wan'),
      if (os.isNotEmpty) _Chip(os),
    ];

    final cells = Row(
      spacing: cellGap,
      children: [
        _Cell(label: '运行时长', value: _fmtUptime(st?.uptimeSec ?? 0)),
        Flexible(
          child: _Cell(
            label: '负载 · 温度',
            value: st == null
                ? '—'
                : '${st.load1.toStringAsFixed(2)} · ${st.tempC == null ? '—' : '${st.tempC!.toStringAsFixed(0)} °C'}',
          ),
        ),
      ],
    );

    return GrCard(
      glass: true,
      radius: _cardRadius(d),
      padding: _cardPadding(d),
      child: Row(
        spacing: 16,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 24,
                  child: Row(
                    spacing: 8,
                    children: [
                      GlyphIcon(AppGlyphs.status, size: 18, color: cs.onSurfaceVariant),
                      Text('运行状态', maxLines: 1, style: _Dt.cardTitle(context)),
                      const SizedBox(width: 2),
                      _Chip(
                        online ? '在线' : (tried ? '离线' : '等待数据'),
                        tone: online ? _ChipTone.ok : (tried ? _ChipTone.warn : _ChipTone.idle),
                        dot: online,
                      ),
                    ],
                  ),
                ),
                SizedBox(height: compact ? 8 : 10),
                Row(
                  spacing: 12,
                  children: [
                    GrIconBox(AppGlyphs.dashboard, cs.primary, size: badge),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: figStyle.leading * scope.scale,
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  host,
                                  maxLines: 1,
                                  style: _Dt.figure(context, figStyle, color: cs.onSurface).copyWith(letterSpacing: 0),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          SizedBox(
                            height: 24,
                            child: ClipRect(
                              child: Wrap(spacing: 6, runSpacing: 24, children: chips),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                cells,
              ],
            ),
          ),
          SizedBox(width: btnSlot, child: Center(child: _RoundRefreshButton(state: state, size: btnSize))),
        ],
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  final String label;
  final String value;
  const _Cell({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _Dt.label(context)),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.subheadline.of(context, emphasized: true).toTabular,
        ),
      ],
    );
  }
}

/// 大号玻璃圆按钮：刷新总览（忙碌时转圈）。
class _RoundRefreshButton extends StatelessWidget {
  final AppState state;
  final double size;

  const _RoundRefreshButton({required this.state, required this.size});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final busy = state.busy || state.connecting;
    return Tooltip(
      message: busy ? '正在刷新…' : '刷新总览',
      child: SizedBox(
        width: size,
        height: size,
        child: LiquidGlass(
          style: LiquidGlassStyle.regular(cs),
          borderRadius: BorderRadius.circular(size / 2),
          shadows: grShadow(context),
          child: PressSurface(
            fill: const Color(0x00000000),
            shape: AppShape.circle,
            onPressed: busy ? null : () => state.refreshOverview(),
            childFills: true,
            child: Center(
              child: busy
                  ? ActivityIndicator(size: size * 0.30, color: cs.primary)
                  : GlyphIcon(AppGlyphs.refresh, size: size * 0.34, color: cs.onSurface),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Row 1：上传 / 下载速率（FlClash SpeedCard）
// ---------------------------------------------------------------------------

class _SpeedCard extends StatelessWidget {
  final AppState state;
  final bool up;

  const _SpeedCard({required this.state, required this.up});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final scope = _DashScope.of(context);
    final d = scope.density;
    final compact = d != _Density.standard;
    final pad = _cardPadding(d);
    final tra = state.speed;
    final values = up ? tra.up : tra.down;
    final rev = up ? tra.upRev : tra.downRev;
    final cur = values.isEmpty ? 0.0 : values.last;
    final peak = up ? tra.upPeak : tra.downPeak;
    final total = up ? tra.upTotal : tra.downTotal;
    final color = up ? _series2(context) : cs.primary;
    final glyphColor = up ? cs.onSurfaceVariant : cs.primary;
    final show = _human(cur, '/s');
    final figure = compact ? AppTextStyle.largeTitle : AppTextStyle.display;

    return GrCard(
      radius: _cardRadius(d),
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(_cardRadius(d)),
        child: Stack(
          children: [
            Positioned(
              left: -3,
              right: -3,
              bottom: -3,
              height: (compact ? 62.0 : 88.0) * scope.scale,
              child: RepaintBoundary(
                child: LineChart(
                  values: values,
                  revision: rev,
                  capacity: SpeedTracker.capacity,
                  minScale: 8 * 1024.0,
                  color: color,
                  baselineRatio: 1,
                ),
              ),
            ),
            Padding(
              padding: pad,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 24 * scope.scale,
                    child: Row(
                      spacing: 8,
                      children: [
                        GlyphIcon(up ? AppGlyphs.arrowUp : AppGlyphs.arrowDown, size: 18, color: glyphColor),
                        Text(up ? '上传' : '下载', maxLines: 1, style: _Dt.cardTitle(context)),
                        Expanded(
                          child: Text(
                            '峰值 ${_rateText(peak)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: _Dt.label(context),
                          ),
                        ),
                        Transform.translate(
                          offset: const Offset(8, 0),
                          child: _CardIconButton(
                            glyph: AppGlyphs.dataUsage,
                            tooltip: '流量趋势',
                            onPressed: () => _openTrafficTrend(context, state),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: compact ? 6 : 10),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: show.value, style: _Dt.figure(context, figure)),
                          TextSpan(text: ' ${show.unit}', style: _Dt.unit(context, AppTextStyle.subheadline)),
                        ],
                      ),
                      maxLines: 1,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text('累计 ${_bytesText(total)}', maxLines: 1, style: _Dt.label(context)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Row 2：无线频段条（FlClash OutboundModeBar 位）+ 两个开关瓦片
// ---------------------------------------------------------------------------

class _BandBar extends StatelessWidget {
  final AppState state;
  final VoidCallback? onMore;
  const _BandBar({required this.state, this.onMore});

  Future<void> _switchTo(BuildContext context, String band) async {
    final s = state;
    final raw = s.stats?.band ?? '';
    final cur = raw == 'a' ? 'a' : ((raw == 'bg' || raw == 'g') ? 'bg' : '');
    if (band == cur || s.busy) return;
    final label = band == 'a' ? '5 GHz' : '2.4 GHz';
    final ch = band == 'a' ? 36 : 6;
    final ok = await confirmDialog(
      context,
      title: '切换到 $label？',
      message: '无线热点会重启：Wi-Fi 断开约 15–25 秒后自动恢复，120 秒内未确认会自动回滚；有线 LAN（192.168.60.x）不受影响。信道用默认 $ch（可在「无线」页改）。',
      confirmLabel: '切换',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    final r = await s.switchBand(band: band, channel: ch);
    if (!context.mounted) return;
    if (r != null && r.ok) {
      showGrBanner(context, '已切换到 $label · 信道 $ch，并已确认保留');
    } else {
      final msg = r?.msg.trim() ?? '';
      showGrBanner(context, '切换失败：${msg.isEmpty ? '请稍后再试' : msg.split('\n').first}', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final scope = _DashScope.of(context);
    final d = scope.density;
    final compact = d != _Density.standard;
    final pad = _cardPadding(d);
    final cur = state.stats?.band ?? '';
    final ch = state.stats?.channel;
    final h = (compact ? 40.0 : 48.0) * scope.scale;
    final enabled = !state.busy && cur.isNotEmpty;

    final is5g = cur == 'a';
    final is24g = cur == 'bg' || cur == 'g';

    Widget seg(String band, String label) {
      final selected = (band == 'a') ? is5g : is24g;
      return Expanded(
        child: PressSurface(
          fill: selected ? cs.primary : const Color(0x00000000),
          shape: AppShape.all(16),
          onPressed: enabled ? () => _switchTo(context, band) : null,
          childFills: true,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                if (selected) GlyphIcon(AppGlyphs.check, size: 16, color: cs.onPrimary),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.subheadline
                      .of(context, emphasized: true)
                      .copyWith(color: selected ? cs.onPrimary : cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return GrCard(
      radius: _cardRadius(d),
      padding: EdgeInsets.fromLTRB(pad.left, 8, 8, 8),
      child: LayoutBuilder(
        builder: (context, c) {
          final labelMax = math.max(64.0, c.maxWidth / 4);
          return Row(
            spacing: 16,
            children: [
              GlyphIcon(AppGlyphs.wifi, size: 18, color: cs.onSurfaceVariant),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: labelMax),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('无线频段', maxLines: 1, overflow: TextOverflow.ellipsis, style: _Dt.cardTitle(context)),
                    Text(
                      cur.isEmpty ? '未读取' : '信道 ${ch ?? '—'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _Dt.label(context),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Container(
                  height: h,
                  padding: const EdgeInsets.all(4),
                  decoration: ShapeDecoration(color: _blockColor(context), shape: AppShape.all(24)),
                  child: Row(
                    spacing: 4,
                    children: [seg('a', '5 GHz'), seg('bg', '2.4 GHz')],
                  ),
                ),
              ),
              if (onMore != null)
                _CardIconButton(glyph: AppGlyphs.chevronForward, tooltip: '无线管理', onPressed: onMore),
            ],
          );
        },
      ),
    );
  }
}

/// 开关瓦片（FlClash NetworkTakeoverTile 位）：整卡可点 + 右侧 GrSwitch。
class _ToggleTile extends StatelessWidget {
  final Glyph glyph;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _ToggleTile({
    required this.glyph,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final scope = _DashScope.of(context);
    final d = scope.density;
    final compact = d != _Density.standard;
    final icon = compact ? 36.0 : 40.0;
    final padding = compact ? const EdgeInsets.fromLTRB(10, 0, 12, 0) : const EdgeInsets.fromLTRB(12, 0, 16, 0);
    final change = onChanged;
    return GrCard(
      radius: _cardRadius(d),
      padding: EdgeInsets.zero,
      onTap: change == null ? null : () => change(!value),
      child: Padding(
        padding: padding,
        child: Row(
          spacing: 12,
          children: [
            GrIconBox(glyph, value ? cs.primary : cs.outline, size: icon),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _Dt.rowTitle(context)),
                  if (subtitle.isNotEmpty)
                    Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: _Dt.label(context)),
                ],
              ),
            ),
            GrSwitch(value: value, onChanged: change, semanticLabel: title),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Row 3：内网地址 / 存储 / 服务状态 / 内存
// ---------------------------------------------------------------------------

class _LanIpCard extends StatelessWidget {
  final AppState state;
  const _LanIpCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final scope = _DashScope.of(context);
    final d = scope.density;
    final compact = d != _Density.standard;
    final pad = _cardPadding(d);
    final nics = state.physicalIfaces;
    final r = state.roles;

    IfInfo? primary;
    if (r != null) {
      for (final n in nics) {
        if (n.name == r.lanIf) {
          primary = n;
          break;
        }
      }
    }
    if (primary == null) {
      for (final n in nics) {
        if (n.isAp) {
          primary = n;
          break;
        }
      }
    }
    final rest = <IfInfo>[
      for (final n in nics)
        if (n.name != primary?.name && n.name != r?.wanIf && n.addr.isNotEmpty) n,
    ];
    final primaryIp = primary == null ? '' : _ipOnly(primary.addr);
    final caption = primary == null
        ? '未发现局域网口'
        : '${primary.name} · ${primary.isAp ? '无线 AP' : '有线 LAN'}';
    final extra = rest.isEmpty ? null : rest.first;

    return GrCard(
      radius: _cardRadius(d),
      padding: pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 24,
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(AppGlyphs.devices, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text('内网地址', maxLines: 1, style: _Dt.cardTitle(context))),
                Transform.translate(
                  offset: const Offset(8, 0),
                  child: _CardIconButton(
                    glyph: AppGlyphs.copy,
                    tooltip: '复制内网地址',
                    onPressed: primaryIp.isEmpty ? null : () => _copyText(context, primaryIp),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: compact ? 8 : 10),
          SizedBox(
            height: AppTextStyle.title2.leading * scope.scale,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  primaryIp.isEmpty ? '—' : primaryIp,
                  maxLines: 1,
                  style: _Dt.figure(context, AppTextStyle.title2).copyWith(letterSpacing: 0),
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(caption, maxLines: 1, overflow: TextOverflow.ellipsis, style: _Dt.label(context)),
          if (extra != null) ...[
            const Spacer(),
            Container(
              height: (compact ? 34.0 : 40.0) * scope.scale,
              padding: const EdgeInsets.only(left: 10, right: 0),
              decoration: ShapeDecoration(color: _blockColor(context), shape: AppShape.all(16)),
              child: Row(
                spacing: 8,
                children: [
                  GlyphIcon(AppGlyphs.link, size: 16, color: cs.onSurfaceVariant),
                  Expanded(
                    child: Tooltip(
                      message: '有线 LAN ${_ipOnly(extra.addr)}',
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          'LAN ${_ipOnly(extra.addr)}',
                          maxLines: 1,
                          style: AppTextStyle.footnote.of(context, emphasized: true).toTabular,
                        ),
                      ),
                    ),
                  ),
                  _CardIconButton(
                    glyph: AppGlyphs.copy,
                    tooltip: '复制 ${_ipOnly(extra.addr)}',
                    onPressed: () => _copyText(context, _ipOnly(extra.addr)),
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

/// 内存 / 存储：FlClash MemoryInfo 同款（大数字 + 8px 分段进度条 + 图例 + 详情）。
class _MeterCard extends StatelessWidget {
  final Glyph glyph;
  final String title;
  final int used;
  final int total;
  final List<(String, String)> details;

  const _MeterCard({
    required this.glyph,
    required this.title,
    required this.used,
    required this.total,
    this.details = const [],
  });

  factory _MeterCard.memory(AppState s) {
    final st = s.stats;
    return _MeterCard(
      glyph: AppGlyphs.memory,
      title: '内存',
      used: st?.memUsed ?? 0,
      total: st?.memTotal ?? 0,
      details: st == null
          ? const []
          : [
              ('总量', _bytesText(st.memTotal)),
              ('已用', '${_bytesText(st.memUsed)}（${_pct(st.memUsed, st.memTotal)}）'),
              ('可用', _bytesText(st.memAvail)),
              ('空闲', _bytesText(st.memFree)),
              ('缓存 / 缓冲', _bytesText(st.memBuffCache)),
              ('共享', _bytesText(st.memShared)),
              ('交换', st.swapTotal > 0 ? '${_bytesText(st.swapUsed)} / ${_bytesText(st.swapTotal)}' : '—'),
            ],
    );
  }

  factory _MeterCard.storage(AppState s) {
    final st = s.stats;
    return _MeterCard(
      glyph: AppGlyphs.dataUsage,
      title: '存储',
      used: st?.diskUsed ?? 0,
      total: st?.diskTotal ?? 0,
      details: st == null
          ? const []
          : [
              ('挂载点', '/'),
              ('总量', _bytesText(st.diskTotal)),
              ('已用', '${_bytesText(st.diskUsed)}（${_pct(st.diskUsed, st.diskTotal)}）'),
              ('可用', _bytesText(st.diskAvail)),
            ],
    );
  }

  Future<void> _showDetails(BuildContext context) {
    return showGrDetailSheet(
      context: context,
      title: title,
      builder: (ctx) {
        final cs = ctx.colorScheme;
        return Column(
          children: [
            for (final r in details)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
                child: Row(
                  children: [
                    Text(r.$1, style: _Dt.label(ctx)),
                    const Spacer(),
                    Text(r.$2, style: AppTextStyle.footnote.of(ctx, emphasized: true).toTabular.copyWith(color: cs.onSurface)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final scope = _DashScope.of(context);
    final d = scope.density;
    final compact = d != _Density.standard;
    final mobile = d == _Density.mobile;
    final pad = _cardPadding(d);
    final usedShow = _human(used);
    final figStyle = mobile ? AppTextStyle.title1 : AppTextStyle.title2;
    final pct = _pct(used, total);
    final avail = math.max(0, total - used);

    return GrCard(
      radius: _cardRadius(d),
      padding: pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 24,
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(glyph, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _Dt.cardTitle(context))),
                Transform.translate(
                  offset: const Offset(8, 0),
                  child: _CardIconButton(
                    glyph: AppGlyphs.chevronForward,
                    tooltip: '$title详情',
                    onPressed: details.isEmpty ? null : () => _showDetails(context),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: compact ? 4 : 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '${usedShow.value} ${usedShow.unit}', style: _Dt.figure(context, figStyle)),
                  TextSpan(text: ' / ${_bytesText(total)} · $pct', style: _Dt.unit(context, AppTextStyle.footnote)),
                ],
              ),
              maxLines: 1,
            ),
          ),
          const Spacer(),
          _MeterBar(used: used, total: total),
          SizedBox(height: compact ? 8 : 10),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              _Legend(color: cs.primary, label: '已用', value: _bytesText(used)),
              _Legend(color: _series2(context), label: '可用', value: _bytesText(avail)),
            ],
          ),
        ],
      ),
    );
  }
}

/// FlClash _MemoryBar 同款：圆角 8px 分段条，段间 2px 缝。
class _MeterBar extends StatelessWidget {
  final int used;
  final int total;
  const _MeterBar({required this.used, required this.total});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final u = used < 0 ? 0 : (used > total ? total : used);
    final pct = total <= 0 ? 0.0 : (u * 100 / total);
    final usedFlex = math.max(1, (pct * 100).round());
    final freeFlex = math.max(1, ((100 - pct) * 100).round());
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 8,
        child: total <= 0
            ? ColoredBox(color: _insetColor(context))
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: usedFlex, child: ColoredBox(color: cs.primary)),
                  const SizedBox(width: 2),
                  Expanded(flex: freeFlex, child: ColoredBox(color: _series2(context))),
                ],
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Row 3：服务状态（FlClash ServiceStatusCard 位）
// ---------------------------------------------------------------------------

class _ServiceStatusCard extends StatelessWidget {
  final AppState state;
  const _ServiceStatusCard({required this.state});

  static const _shown = [
    ('ua3f', AppGlyphs.vpn),
    ('grayrouter-watch.timer', AppGlyphs.verified),
    ('grayrouter-wanfail.timer', AppGlyphs.swap),
    ('grayrouter-traffic.timer', AppGlyphs.speed),
  ];

  static String _short(String name) {
    if (name == 'ua3f') return 'ua3f';
    var s = name;
    if (s.startsWith('grayrouter-')) s = s.substring(11);
    if (s.endsWith('.timer')) s = s.substring(0, s.length - 6);
    if (s.endsWith('.path')) s = s.substring(0, s.length - 5);
    return s;
  }

  Widget _cell(BuildContext context, String unit, Map<String, String> units, bool compact) {
    final cs = context.colorScheme;
    final st = units[unit];
    final known = st != null;
    final ok = st == 'active';
    final tone = !known ? GrTone.neutral : (ok ? GrTone.ok : GrTone.fail);
    final t = grToneColors(context, tone);
    final scale = _DashScope.of(context).scale;
    return Container(
      height: (compact ? 40.0 : 46.0) * scale,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: ShapeDecoration(color: _blockColor(context), shape: AppShape.all(14)),
      child: Row(
        spacing: 6,
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: ShapeDecoration(color: t.bg, shape: AppShape.all(7)),
            child: Center(
              child: GlyphIcon(!known ? AppGlyphs.info : (ok ? AppGlyphs.checkCircle : AppGlyphs.error), size: 13, color: t.fg),
            ),
          ),
          Expanded(
            child: Text(
              _short(unit),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.footnote.of(context, emphasized: true).copyWith(color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final scope = _DashScope.of(context);
    final d = scope.density;
    final compact = d != _Density.standard;
    final pad = _cardPadding(d);
    final units = state.stats?.units ?? const <String, String>{};
    final total = units.length;
    final active = units.values.where((v) => v == 'active').length;
    final bad = total - active;

    return GrCard(
      radius: _cardRadius(d),
      padding: pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 24,
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(AppGlyphs.verified, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text('服务状态', maxLines: 1, overflow: TextOverflow.ellipsis, style: _Dt.cardTitle(context))),
                if (total > 0) _Chip('$active/$total', tone: bad > 0 ? _ChipTone.warn : _ChipTone.ok),
                Transform.translate(
                  offset: const Offset(8, 0),
                  child: _CardIconButton(
                    glyph: AppGlyphs.chevronForward,
                    tooltip: '全部服务',
                    onPressed: total == 0 ? null : () => _showServicesDialog(context, state),
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          for (var i = 0; i < _shown.length; i += 2) ...[
            if (i > 0) SizedBox(height: compact ? 6 : 8),
            Row(
              spacing: compact ? 6 : 8,
              children: [
                Expanded(child: _cell(context, _shown[i].$1, units, compact)),
                Expanded(child: _cell(context, _shown[i + 1].$1, units, compact)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> _showServicesDialog(BuildContext context, AppState state) {
  final units = state.stats?.units ?? const <String, String>{};
  return showGrDetailSheet(
    context: context,
    title: '服务状态',
    builder: (ctx) {
      final cs = ctx.colorScheme;
      return Column(
        children: [
          for (final e in units.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: ShapeDecoration(
                      color: e.value == 'active' ? cs.success : cs.error,
                      shape: AppShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      e.key,
                      style: AppTextStyle.footnote.of(ctx).copyWith(color: cs.onSurface),
                    ),
                  ),
                  Text(
                    e.value,
                    style: AppTextStyle.footnote.of(ctx, emphasized: true).copyWith(
                      color: e.value == 'active' ? cs.success : cs.error,
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

/// 物理网卡明细（右侧滑出面板，FlClash 同款 SideSheet）。
Future<void> _showPhysicalNicsSheet(BuildContext context, AppState state) {
  final nics = state.physicalIfaces;
  final hw = state.stats?.nicHw ?? const <String, NicHw>{};
  final r = state.roles;
  return showGrDetailSheet(
    context: context,
    title: '物理网卡',
    builder: (ctx) {
      final cs = ctx.colorScheme;
      if (nics.isEmpty) {
        return Text('没有读到物理网卡', style: AppTextStyle.footnote.of(ctx).copyWith(color: cs.onSurfaceVariant));
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < nics.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    nics[i].name,
                    style: AppTextStyle.footnote.of(ctx, emphasized: true).copyWith(color: cs.onSurface),
                  ),
                ),
                Text(
                  nics[i].isUp ? '已连接' : '未连接',
                  style: AppTextStyle.footnote.of(ctx, emphasized: true).copyWith(
                    color: nics[i].isUp ? cs.success : cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '角色 ${_roleName(nics[i], r)} · 速率 ${hw[nics[i].name]?.speedMbps == null ? '—' : '${hw[nics[i].name]!.speedMbps} Mb/s'} · 地址 ${nics[i].addr.isEmpty ? '—' : nics[i].addr}',
              style: AppTextStyle.footnote.of(ctx).copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ],
      );
    },
  );
}

// ---------------------------------------------------------------------------
// 窗口够高时的底部：物理网卡表（ConnectionsTable 位）+ 系统信息（ProxyGroups 位）
// ---------------------------------------------------------------------------

class _NicTableCard extends StatelessWidget {
  final AppState state;
  const _NicTableCard({required this.state});

  Widget _cellText(BuildContext context, String text, {bool emphasize = true, bool tabular = false}) {
    final cs = context.colorScheme;
    final style = emphasize
        ? AppTextStyle.footnote.of(context, emphasized: true).copyWith(color: cs.onSurface)
        : AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant);
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: tabular ? style.toTabular : style,
    );
  }

  Widget _row(BuildContext context, IfInfo n, NicHw? hw, RolesInfo? r) {
    final cs = context.colorScheme;
    final up = hw?.carrier ?? n.isUp;
    final speed = hw?.speedMbps;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Expanded(flex: 3, child: _cellText(context, n.name)),
          Expanded(flex: 2, child: _cellText(context, _roleName(n, r), emphasize: false)),
          Expanded(
            flex: 2,
            child: Row(
              spacing: 5,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: ShapeDecoration(color: up ? cs.success : cs.outline, shape: AppShape.circle),
                ),
                Flexible(
                  child: Text(
                    up ? '已连接' : '未连接',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.footnote.of(context, emphasized: true).copyWith(
                      color: up ? cs.success : cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(flex: 2, child: _cellText(context, speed == null ? '—' : '$speed Mb/s', tabular: true)),
          Expanded(flex: 4, child: _cellText(context, n.addr.isEmpty ? '—' : n.addr, tabular: true)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final scope = _DashScope.of(context);
    final d = scope.density;
    final compact = d != _Density.standard;
    final pad = _cardPadding(d);
    final nics = state.physicalIfaces;
    final hw = state.stats?.nicHw ?? const <String, NicHw>{};
    final r = state.roles;
    final rowH = (compact ? 36.0 : 44.0) * scope.scale;

    return GrCard(
      radius: _cardRadius(d),
      padding: pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 24,
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(AppGlyphs.devices, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text('物理网卡', maxLines: 1, style: _Dt.cardTitle(context))),
                _Chip('${nics.length} 张'),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Expanded(flex: 3, child: Text('网卡', style: _Dt.label(context))),
                Expanded(flex: 2, child: Text('角色', style: _Dt.label(context))),
                Expanded(flex: 2, child: Text('链路', style: _Dt.label(context))),
                Expanded(flex: 2, child: Text('速率', style: _Dt.label(context))),
                Expanded(flex: 4, child: Text('地址', style: _Dt.label(context))),
              ],
            ),
          ),
          const SizedBox(height: 4),
          if (nics.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(child: Text('尚未读取到网卡', style: _Dt.label(context))),
            )
          else
            for (var i = 0; i < nics.length; i++) ...[
              if (i > 0) Container(height: 1, color: cs.outline.withValues(alpha: 0.18)),
              SizedBox(height: rowH, child: _row(context, nics[i], hw[nics[i].name], r)),
            ],
        ],
      ),
    );
  }
}

class _SystemInfoCard extends StatelessWidget {
  final AppState state;
  const _SystemInfoCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final scope = _DashScope.of(context);
    final d = scope.density;
    final pad = _cardPadding(d);
    final st = state.stats;
    final r = state.roles;
    final w = state.wanfail;
    final rows = <(String, String)>[
      ('主机名', st == null || st.hostname.isEmpty ? '—' : st.hostname),
      ('系统', st == null || st.osName.isEmpty ? '—' : st.osName),
      ('内核', st == null || st.kernel.isEmpty ? '—' : st.kernel),
      ('运行时长', _fmtUptime(st?.uptimeSec ?? 0)),
      (
        '负载',
        st == null ? '—' : '${st.load1.toStringAsFixed(2)} · ${st.load5.toStringAsFixed(2)} · ${st.load15.toStringAsFixed(2)}（${st.cores} 核）',
      ),
      ('温度', st?.tempC == null ? '—' : '${st!.tempC!.toStringAsFixed(0)} °C'),
      ('网卡角色', r == null ? '—' : (r.mode == 'manual' ? '手动指定' : '自动识别（${r.mode}）')),
      ('WAN 故障切换', w == null ? '—' : (w.enabled ? '已开启 · 当前 ${w.active}' : '已关闭（${w.active.isEmpty ? '—' : w.active}）')),
    ];

    return GrCard(
      radius: _cardRadius(d),
      padding: pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 24,
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(AppGlyphs.settings, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text('系统信息', maxLines: 1, style: _Dt.cardTitle(context))),
              ],
            ),
          ),
          const SizedBox(height: 8),
          for (final (k, v) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                spacing: 12,
                children: [
                  Text(k, style: _Dt.label(context)),
                  Expanded(
                    child: Text(
                      v,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: AppTextStyle.footnote.of(context, emphasized: true).toTabular.copyWith(color: cs.onSurface),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 窗口不够高时的底部摘要（ConnectionStats / ProxyGroupsSummary 位）
// ---------------------------------------------------------------------------

class _QuickStatsCard extends StatelessWidget {
  final AppState state;
  final void Function(int index)? onNavigate;
  const _QuickStatsCard({required this.state, this.onNavigate});

  Widget _stat(BuildContext context, String count, String label, VoidCallback? onTap) {
    final scope = _DashScope.of(context);
    final shape = AppShape.all(_cardRadius(scope.density) - 8);
    final child = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 2,
      children: [
        Text(count, maxLines: 1, style: _Dt.figure(context, AppTextStyle.title2).copyWith(letterSpacing: 0)),
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _Dt.label(context)),
      ],
    );
    return Expanded(
      child: onTap == null
          ? child
          : PressSurface(
              fill: const Color(0x00000000),
              shape: shape,
              padding: const EdgeInsets.symmetric(vertical: 10),
              childFills: true,
              onPressed: onTap,
              child: child,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = _DashScope.of(context);
    final d = scope.density;
    final nics = state.physicalIfaces;
    final st = state.stats;
    final clients = st?.clients?.toString() ?? '—';
    final total = st?.units.length ?? 0;
    final active = st?.unitsActive ?? 0;
    final nav = onNavigate;
    return GrCard(
      radius: _cardRadius(d),
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          _stat(context, clients, '在线设备', nav == null ? null : () => nav(1)),
          _stat(context, '${nics.length}', '物理网卡', () => _showPhysicalNicsSheet(context, state)),
          _stat(context, total == 0 ? '—' : '$active/$total', '服务正常', total == 0 ? null : () => _showServicesDialog(context, state)),
        ],
      ),
    );
  }
}

class _NicSummaryCard extends StatelessWidget {
  final AppState state;
  const _NicSummaryCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final scope = _DashScope.of(context);
    final d = scope.density;
    final nics = state.physicalIfaces;
    final r = state.roles;
    return GrCard(
      onTap: () => _showPhysicalNicsSheet(context, state),
      radius: _cardRadius(d),
      padding: _cardPadding(d),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 24,
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(AppGlyphs.devices, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text('物理网卡', maxLines: 1, style: _Dt.cardTitle(context))),
                Text('${nics.length} 张', style: _Dt.label(context)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ClipRect(
              child: Align(
                alignment: AlignmentDirectional.topStart,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final n in nics)
                      _Chip(
                        '${_shortIfName(n.name)} · ${_roleName(n, r)}',
                        tone: n.isUp ? _ChipTone.ok : _ChipTone.warn,
                        dot: true,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 流量趋势（只读：ctl traffic-report <7|30> → grayrouter-usage.py 的日汇总）
// 入口：总览两张速率卡标题行的「流量趋势」按钮；打开面板才拉一次，不进总览轮询。
// ---------------------------------------------------------------------------

Future<void> _openTrafficTrend(BuildContext context, AppState state) {
  return showGrDetailSheet(
    context: context,
    title: '流量趋势',
    builder: (_) => _TrafficTrendSheet(state: state),
  );
}

TextStyle _trafficCap(BuildContext context) => AppTextStyle.caption1
    .of(context)
    .toTabular
    .copyWith(color: context.colorScheme.onSurfaceVariant);

String _trafficPeakLabel(TrafficReport r) {
  TrafficDay? peak;
  var best = -1;
  for (final d in r.days) {
    final t = d.up + d.down;
    if (t > best) {
      best = t;
      peak = d;
    }
  }
  if (peak == null || best <= 0) return '峰值 —';
  return '峰值 ${peak.label} · ${_bytesText(best)}';
}

class _TrafficTrendSheet extends StatefulWidget {
  final AppState state;
  const _TrafficTrendSheet({required this.state});

  @override
  State<_TrafficTrendSheet> createState() => _TrafficTrendSheetState();
}

class _TrafficTrendSheetState extends State<_TrafficTrendSheet> {
  @override
  void initState() {
    super.initState();
    // 打开面板才拉一次（不进总览轮询）；沿用上次选的天数。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.state.loadTrafficReport(widget.state.trafficRangeDays);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final cs = context.colorScheme;
    return AnimatedBuilder(
      animation: s,
      builder: (context, _) {
        final r = s.trafficReport;
        final downColor = cs.primary;
        final upColor = cs.success;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedControl<int>(
              segments: const [(7, '近 7 天'), (30, '近 30 天')],
              value: s.trafficRangeDays,
              onChanged: (days) {
                if (days != s.trafficRangeDays || r == null) s.loadTrafficReport(days);
              },
            ),
            const SizedBox(height: 14),
            if (s.trafficLoading) ...[
              const SizedBox(height: 20),
              Center(child: ActivityIndicator(size: 22, color: cs.primary)),
              const SizedBox(height: 12),
              Center(child: Text('正在读取流量汇总…', style: _trafficCap(context))),
              const SizedBox(height: 20),
            ],
            if (s.trafficError.isNotEmpty) ...[
              Text(
                '读取失败：${s.trafficError}',
                style: AppTextStyle.footnote.of(context).copyWith(color: cs.error, height: 1.5),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TonalButton(
                  size: TonalButtonSize.compact,
                  glyph: AppGlyphs.refresh,
                  label: '重试',
                  onPressed: s.trafficLoading ? null : () => s.loadTrafficReport(s.trafficRangeDays),
                ),
              ),
            ],
            if (s.trafficError.isEmpty && r != null && r.days.isEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '近 ${s.trafficRangeDays} 天暂无流量记录',
                style: AppTextStyle.subheadline.of(context).copyWith(color: cs.onSurface),
              ),
              const SizedBox(height: 6),
              Text('设备端 /var/lib/grayrouter/traffic/*.csv 还没有数据。', style: _trafficCap(context)),
            ],
            if (s.trafficError.isEmpty && r != null && r.days.isNotEmpty) ...[
              Row(
                children: [
                  Expanded(child: _TrafficStat(label: '下行合计', value: _bytesText(r.totalDown), color: downColor)),
                  const SizedBox(width: 10),
                  Expanded(child: _TrafficStat(label: '上行合计', value: _bytesText(r.totalUp), color: upColor)),
                ],
              ),
              const SizedBox(height: 16),
              _TrafficBars(days: r.days, downColor: downColor, upColor: upColor),
              const SizedBox(height: 10),
              Row(
                children: [
                  _TrafficLegend(color: downColor, label: '下行'),
                  const SizedBox(width: 14),
                  _TrafficLegend(color: upColor, label: '上行'),
                  const Spacer(),
                  Text(_trafficPeakLabel(r), style: _trafficCap(context)),
                ],
              ),
              const SizedBox(height: 8),
              Text('共 ${r.days.length} 天有记录（没有流量的日期不在里面）。', style: _trafficCap(context)),
            ],
          ],
        );
      },
    );
  }
}

class _TrafficStat extends StatelessWidget {
  final String label, value;
  final Color color;
  const _TrafficStat({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: ShapeDecoration(color: SurfaceLevel.inset.colorOf(cs), shape: AppShape.all(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(label, style: AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              maxLines: 1,
              style: AppTextStyle.title2
                  .of(context, emphasized: true)
                  .toTabular
                  .copyWith(color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrafficLegend extends StatelessWidget {
  final Color color;
  final String label;
  const _TrafficLegend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 5),
        Text(label, style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant)),
      ],
    );
  }
}

/// 堆叠柱：每天一根（下=下行在底、上=上行在顶）；悬停 Tooltip 显示当天数值。
class _TrafficBars extends StatelessWidget {
  final List<TrafficDay> days;
  final Color downColor, upColor;
  const _TrafficBars({required this.days, required this.downColor, required this.upColor});

  @override
  Widget build(BuildContext context) {
    const chartHeight = 150.0;
    const barSpace = 136.0; // 留 14 给最小柱高的余量，避免 Column 溢出
    var peak = 0;
    for (final d in days) {
      final t = d.up + d.down;
      if (t > peak) peak = t;
    }
    final scale = peak <= 0 ? 1 : peak;
    final dense = days.length > 16;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: chartHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final d in days)
                Expanded(
                  child: Tooltip(
                    message: '${d.label}  下行 ${_bytesText(d.down)} · 上行 ${_bytesText(d.up)}',
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: dense ? 1.5 : 3),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (d.up > 0)
                            Container(
                              height: math.max(2.0, barSpace * d.up / scale),
                              decoration: BoxDecoration(
                                color: upColor,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                              ),
                            ),
                          if (d.down > 0)
                            Container(
                              height: math.max(2.0, barSpace * d.down / scale),
                              decoration: BoxDecoration(
                                color: downColor,
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(d.up > 0 ? 0 : 3),
                                  bottom: const Radius.circular(2),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text(days.first.label, style: _trafficCap(context)),
            if (days.length > 2) ...[
              const Spacer(),
              Text(days[days.length ~/ 2].label, style: _trafficCap(context)),
            ],
            const Spacer(),
            if (days.length > 1) Text(days.last.label, style: _trafficCap(context)),
          ],
        ),
      ],
    );
  }
}
