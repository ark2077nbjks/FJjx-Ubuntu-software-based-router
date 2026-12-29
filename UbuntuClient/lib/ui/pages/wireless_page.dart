// 无线页（M3）：无线组件单独一页管理 —— 热点概况 / 频段与信道切换 / Wi-Fi 客户端 / 说明。
//
// 数据（只读 SSH 探针，见 AppState.wirelessProbeCommand）：
//   band.env、iw dev <if> info、iw dev <if> station dump、iw reg get、grayrouter-guard status
// 操作：ctl `wifi-5g <ch>` / `wifi-2g <ch>` —— ctl 会先布 120 秒「变更守卫」（band），
//   再跑 set-band.sh（重启 AP，约 30 秒）；成功返回后 AppState.switchBand 会自动 `guard-ok`
//   确认保留，120 秒内不确认守卫会自动回滚到旧频段。
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/wifi_spectrum.dart';
import '../glyphs.dart';
import '../widgets.dart';
import '../breakpoints.dart';

TextStyle _titleStyle(BuildContext c) =>
    AppTextStyle.footnote.of(c, emphasized: true).copyWith(color: c.colorScheme.onSurfaceVariant);

TextStyle _capStyle(BuildContext c) =>
    AppTextStyle.caption1.of(c).toTabular.copyWith(color: c.colorScheme.onSurfaceVariant);

enum _PillTone { idle, ok, warn, fail }

class _Pill extends StatelessWidget {
  final String label;
  final _PillTone tone;
  final bool dot;

  const _Pill(this.label, {this.tone = _PillTone.idle, this.dot = false});

  @override
  Widget build(BuildContext context) {
    final tk = GrTokens.of(context);
    final (bg, fg) = switch (tone) {
      _PillTone.idle => (tk.block, tk.textSecondary),
      _PillTone.ok => (tk.okContainer, tk.onOkContainer),
      _PillTone.warn => (tk.warnContainer, tk.onWarnContainer),
      _PillTone.fail => (tk.failContainer, tk.onFailContainer),
    };
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: ShapeDecoration(color: bg, shape: AppShape.full),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          if (dot)
            DecoratedBox(
              decoration: ShapeDecoration(color: fg, shape: AppShape.circle),
              child: const SizedBox.square(dimension: 6),
            ),
          Text(
            label,
            maxLines: 1,
            style: AppTextStyle.caption1.of(context, emphasized: true).copyWith(color: fg),
          ),
        ],
      ),
    );
  }
}

String _normBand(String b) {
  if (b == 'a') return 'a';
  if (b == 'bg' || b == 'g') return 'bg';
  return '';
}

int _defaultChannel(String band) => band == 'a' ? 36 : 6;

String _ipOnly(String addr) {
  final i = addr.indexOf('/');
  return i < 0 ? addr : addr.substring(0, i);
}

String _addrOf(AppState s, String iface) {
  for (final e in s.roles?.ifaces ?? const <IfInfo>[]) {
    if (e.name == iface) return e.addr;
  }
  return '';
}

String _fmtDuration(int? sec) {
  if (sec == null) return '—';
  if (sec < 60) return '$sec 秒';
  if (sec < 3600) return '${sec ~/ 60} 分';
  return '${sec ~/ 3600} 小时 ${(sec % 3600) ~/ 60} 分';
}

String _fmtClock(DateTime t) {
  String p(int n) => n.toString().padLeft(2, '0');
  return '${p(t.hour)}:${p(t.minute)}:${p(t.second)}';
}

String _scanSourceNote(String source) {
  switch (source) {
    case 'iw-managed':
      return '仅本机扫描（单接口网卡：扫描时短暂停 AP 约 3–8 秒，已自动恢复；有线不受影响）';
    case 'nmcli':
      return '系统扫描缓存（可能不含全部周边网络）';
    case 'iw':
      return '仅本机只读扫描（AP 不中断）';
    default:
      return '仅本机只读扫描';
  }
}

// ---------------------------------------------------------------------------
// 页面
// ---------------------------------------------------------------------------

class WirelessPage extends StatefulWidget {
  final AppState state;
  const WirelessPage({super.key, required this.state});

  @override
  State<WirelessPage> createState() => _WirelessPageState();
}

class _WirelessPageState extends State<WirelessPage> {
  // 用户尚未应用的「频段/信道」选择；为空 = 跟随当前值。
  String? _pickBand;
  int? _pickChannel;
  // 周边频谱图的频段页签（独立于上面的「待应用切换」选择）；为空 = 跟随当前 AP 频段。
  String? _chartBand;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await widget.state.refreshWireless(quiet: true);
      if (!mounted) return;
      await widget.state.scanWifi();
    });
  }

  void _selectBand(String v, String curBand, int? curCh) {
    if (widget.state.busy) return;
    setState(() {
      _pickBand = v;
      _pickChannel = (v == curBand && curCh != null) ? curCh : _defaultChannel(v);
    });
  }

  Future<void> _apply(AppState s, String band, int channel) async {
    final label = band == 'a' ? '5 GHz' : '2.4 GHz';
    final ok = await confirmDialog(
      context,
      title: '切换到 $label · 信道 $channel？',
      message: '无线热点会重启：Wi-Fi 断开约 15–25 秒后自动恢复，120 秒内未确认会自动回滚；有线 LAN（192.168.60.x）不受影响。',
      confirmLabel: '切换',
      danger: true,
    );
    if (!ok || !mounted) return;
    final r = await s.switchBand(band: band, channel: channel);
    if (!mounted) return;
    if (r != null && r.ok) {
      setState(() {
        _pickBand = null;
        _pickChannel = null;
      });
      showGrBanner(context, '已切换到 $label · 信道 $channel，并已确认保留');
      unawaited(s.scanWifi(force: true));
    } else {
      final msg = r == null
          ? '没有响应'
          : (r.msg.trim().isEmpty ? '退出码 ${r.exit}' : r.msg.trim().split('\n').first);
      showGrBanner(context, '切换失败：$msg', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final w = s.wireless;
    final curBand = _normBand(w?.band ?? '');
    final curCh = w?.channelNow;
    // 数据还没读到时先不选中任何频段（不再默认显示 5 GHz）。
    final band = _pickBand ?? curBand;
    final channel = _pickChannel ?? (band == curBand && curCh != null ? curCh : _defaultChannel(band));

    final hero = _heroCard(context, s, w);
    final bandCard = _bandCard(context, s, w, curBand, curCh, band, channel);
    final spectrum = _spectrumCard(context, s, w, curBand);
    final stations = _stationsCard(context, s, w);
    final notes = _NotesCard(state: s, info: w);

    return PageScroll(
      storageKey: 'scroll-wireless',
      children: [
        const GrPageHeader(
          title: '无线网络',
          subtitle: '当前频段、2.4G / 5G 切换与频谱',
        ),
        const SizedBox(height: 14),
        if (s.lastError.isNotEmpty) ...[
          InfoBanner(s.lastError, tone: GrTone.fail, glyph: AppGlyphs.error),
          const SizedBox(height: 12),
        ],
        LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth >= GrBreakpoints.wideTwoColumn) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 14,
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 14,
                          children: [hero, bandCard],
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 14,
                          children: [stations, notes],
                        ),
                      ),
                    ],
                  ),
                  spectrum,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [hero, bandCard, spectrum, stations, notes],
            );
          },
        ),
      ],
    );
  }

  // ---- 无线热点 hero ----

  Widget _heroCard(BuildContext context, AppState s, WirelessInfo? w) {
    final cs = context.colorScheme;
    final busy = s.busy || s.connecting;
    final ssid = (w?.ssid ?? '').isNotEmpty ? w!.ssid : '—';
    final apIp = _ipOnly(_addrOf(s, w?.iface ?? ''));
    final ap = w?.isAp ?? false;
    return GrCard(
      glass: true,
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
      child: Row(
        spacing: 14,
        children: [
          GrIconBox(AppGlyphs.wifi, cs.primary, size: 56),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Text('无线热点', maxLines: 1, style: _titleStyle(context)),
                    const SizedBox(width: 2),
                    _Pill(
                      w == null ? '等待数据' : (ap ? 'AP 运行中' : (w.type.isEmpty ? '未知类型' : w.type)),
                      tone: ap ? _PillTone.ok : _PillTone.idle,
                      dot: ap,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    ssid,
                    maxLines: 1,
                    style: AppTextStyle.title2.of(context, emphasized: true).copyWith(color: cs.onSurface),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (w != null)
                      _Pill('${w.bandLabel} · 信道 ${w.channelNow ?? '—'}', tone: ap ? _PillTone.ok : _PillTone.idle, dot: ap),
                    if (w != null && w.width.isNotEmpty) _Pill(w.width),
                    if (w?.txPowerDbm != null) _Pill('${w!.txPowerDbm!.toStringAsFixed(0)} dBm'),
                    if (w != null && w.country.isNotEmpty) _Pill(w.country),
                    if (w != null && w.freqMhz != null) _Pill('${w.freqMhz} MHz'),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  w == null
                      ? '正在读取无线状态…'
                      : '接口 ${w.iface}${apIp.isEmpty ? '' : ' · 热点地址 $apIp'} · Wi-Fi 客户端 ${w.stations.length} 台',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _capStyle(context),
                ),
              ],
            ),
          ),
          GrMiniIconButton(
            glyph: AppGlyphs.refresh,
            tooltip: '刷新无线状态',
            onPressed: busy ? null : () => s.refreshWireless(),
          ),
        ],
      ),
    );
  }

  // ---- 频段与信道 ----

  Widget _bandCard(BuildContext context, AppState s, WirelessInfo? w, String curBand, int? curCh, String band, int channel) {
    final cs = context.colorScheme;
    final busy = s.busy || s.connecting;
    final channels = band == 'a' ? kChannels5g : (band == 'bg' ? kChannels24g : const <int>[]);
    final canApply = !busy && w != null && band.isNotEmpty && (band != curBand || channel != curCh);
    final curLabel = w == null ? '未读取' : '当前 ${w.bandLabel} · 信道 ${w.channelNow ?? '—'}';

    return GrCard(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(AppGlyphs.wifi, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text('频段与信道', maxLines: 1, style: _titleStyle(context))),
                _Pill(curLabel, tone: w == null ? _PillTone.idle : _PillTone.ok, dot: w != null),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text('频段', style: _capStyle(context)),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, c) => Align(
              alignment: AlignmentDirectional.centerStart,
              child: SizedBox(
                width: math.min(c.maxWidth, 420.0),
                child: SegmentedControl<String>(
                  segments: const [('a', '5 GHz'), ('bg', '2.4 GHz')],
                  value: band,
                  onChanged: (v) => _selectBand(v, curBand, curCh),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text('信道', style: _capStyle(context)),
          const SizedBox(height: 6),
          if (channels.isEmpty)
            Text('正在读取当前频段…', style: _capStyle(context))
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final ch in channels)
                  Chip(
                    label: '$ch',
                    selected: channel == ch,
                    onPressed: busy ? null : () => setState(() {
                      _pickBand = band;
                      _pickChannel = ch;
                    }),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          Text(
            band.isEmpty
                ? '正在读取当前频段与信道…'
                : (band == 'a'
                    ? '5 GHz 可选信道：36/40/44/48/149/153/157/161/165。切换会重启无线热点：Wi-Fi 断开约 15–25 秒后自动恢复，120 秒内未确认会自动回滚；有线 LAN 不受影响。'
                    : '2.4 GHz 可选信道：1–13。切换会重启无线热点：Wi-Fi 断开约 15–25 秒后自动恢复，120 秒内未确认会自动回滚；有线 LAN 不受影响。'),
            style: AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant, fontSize: 12.8, height: 1.5),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TonalButtonTheme(
                size: TonalButtonSize.section,
                child: FilledButton.icon(
                  onPressed: canApply ? () => _apply(s, band, channel) : null,
                  icon: GlyphIcon(AppGlyphs.sync, size: 18),
                  label: Text(
                    canApply ? '应用切换（${band == 'a' ? '5 GHz' : '2.4 GHz'} · 信道 $channel）' : '应用切换',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---- 周边 Wi-Fi 频段图 ----

  Widget _spectrumCard(BuildContext context, AppState s, WirelessInfo? w, String curBand) {
    final cs = context.colorScheme;
    final snap = s.wifiScan;
    final unsupported = s.wifiScanUnsupported || (s.ctlCaps.isNotEmpty && !s.hasCtl('wifi-scan'));
    final scanning = s.wifiScanning;
    final blocked = s.busy || s.connecting;
    final chartBand = _chartBand ?? (curBand == 'bg' ? 'bg' : 'a');
    final chartLabel = chartBand == 'bg' ? '2.4 GHz' : '5 GHz';
    final points = wifiSpectrumPoints(chartBand: chartBand, snapshot: snap);
    final staleInBand = points.where((p) => p.stale).length;
    final canScan = s.connected && !scanning && !blocked && !unsupported;
    final localCh = wifiLocalApChannel(chartBand: chartBand, currentBand: curBand, channel: w?.channelNow);
    final apLabel = w == null ? '本机 AP：等待数据' : '本机 AP：${w.bandLabel} · 信道 ${w.channelNow ?? '—'}';
    final smallNote = AppTextStyle.footnote
        .of(context)
        .copyWith(color: cs.onSurfaceVariant, fontSize: 12.8, height: 1.5);
    return GrCard(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(AppGlyphs.wifi, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text('周边 Wi-Fi 频段', maxLines: 1, style: _titleStyle(context))),
                if (scanning)
                  const _Pill('扫描中…', tone: _PillTone.warn, dot: true)
                else if (unsupported)
                  const _Pill('需脚本包 1.57.0', tone: _PillTone.warn)
                else if (snap != null)
                  _Pill('$chartLabel · ${points.length} 个', tone: points.isEmpty ? _PillTone.idle : _PillTone.ok),
                GrMiniIconButton(
                  glyph: AppGlyphs.refresh,
                  tooltip: '重新扫描周边 Wi-Fi',
                  onPressed: canScan ? () => s.scanWifi(force: true) : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(apLabel, style: _capStyle(context)),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, c) => Align(
              alignment: AlignmentDirectional.centerStart,
              child: SizedBox(
                width: math.min(c.maxWidth, 320.0),
                child: SegmentedControl<String>(
                  segments: const [('bg', '2.4 GHz'), ('a', '5 GHz')],
                  value: chartBand,
                  onChanged: (v) => setState(() => _chartBand = v),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (unsupported) ...[
            Text(
              '周边扫描需要脚本包 1.57.0；当前${s.scriptVersion.isEmpty ? '脚本包' : '脚本包 ${s.scriptVersion}'}未提供 wifi-scan，升级后即可查看频段图。',
              style: smallNote,
            ),
          ] else ...[
            if (s.wifiScanError.isNotEmpty) ...[
              InfoBanner('扫描失败：${s.wifiScanError}', tone: GrTone.fail, glyph: AppGlyphs.error),
              const SizedBox(height: 8),
            ],
            if (scanning) ...[
              ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(999)),
                child: LinearProgressIndicator(
                  minHeight: 3,
                  backgroundColor: GrTokens.of(context).divider,
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (snap != null) ...[
              Text(
                '上次扫描 ${_fmtClock(snap.scannedAt)} · ${_scanSourceNote(snap.source)}${staleInBand > 0 ? ' · 淡化点为上次遗留 $staleInBand 个' : ''}',
                style: _capStyle(context),
              ),
              const SizedBox(height: 8),
              _spectrumChart(context, chartBand, points, localCh),
              const SizedBox(height: 6),
              Text(
                '点：周边网络（颜色按 BSSID 区分，越靠上信号越强）· 竖带：本机 AP · 淡化：上次遗留',
                style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant, fontSize: 11),
              ),
              const SizedBox(height: 10),
              Text('网络明细', style: _titleStyle(context)),
              const SizedBox(height: 4),
              if (points.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Center(child: Text('$chartLabel 暂无周边网络（本机 AP 仍显示在图中）', style: _capStyle(context))),
                )
              else
                _spectrumDetails(context, points),
            ] else if (scanning) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text('正在扫描 $chartLabel 周边 Wi-Fi…（约 3–12 秒；单接口网卡会短暂停 AP，随后自动恢复）', style: _capStyle(context))),
              ),
            ] else ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Column(
                  spacing: 10,
                  children: [
                    Text('尚无扫描结果；扫描只读，不修改路由器配置（单接口网卡会短暂停 AP 约 3–8 秒，有线不受影响）。', style: _capStyle(context)),
                    TonalButtonTheme(
                      size: TonalButtonSize.section,
                      child: FilledButton.icon(
                        onPressed: canScan ? () => s.scanWifi(force: true) : null,
                        icon: GlyphIcon(AppGlyphs.refresh, size: 18),
                        label: const Text('扫描周边 Wi-Fi'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _spectrumChart(BuildContext context, String chartBand, List<WifiSpectrumPoint> points, int? localCh) {
    final tk = GrTokens.of(context);
    return Container(
      height: 232,
      decoration: BoxDecoration(
        color: tk.block,
        borderRadius: BorderRadius.all(Radius.circular(tk.radiusCard)),
        border: Border.all(color: tk.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        painter: _WifiSpectrumPainter(
          chartBand: chartBand,
          points: points,
          localApChannel: localCh,
          primary: tk.primary,
          grid: tk.border,
          text: tk.textSecondary,
          surface: tk.block,
          onSurface: tk.textPrimary,
          palette: tk.chart,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }

  Widget _spectrumDetails(BuildContext context, List<WifiSpectrumPoint> points) {
    final cs = context.colorScheme;
    return Column(
      children: [
        for (var i = 0; i < points.length; i++) ...[
          if (i > 0) Container(height: 1, color: GrTokens.of(context).divider),
          Opacity(
            opacity: points[i].stale ? 0.55 : 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          spacing: 6,
                          children: [
                            Flexible(
                              child: Text(
                                points[i].entry.hidden ? '隐藏 SSID' : points[i].entry.ssid,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.footnote.of(context, emphasized: true).copyWith(
                                      color: cs.onSurface,
                                      fontStyle: points[i].entry.hidden ? FontStyle.italic : null,
                                    ),
                              ),
                            ),
                            if (points[i].stale) const _Pill('上次遗留'),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${points[i].entry.bssid} · ${points[i].entry.security.isEmpty ? '—' : points[i].entry.security}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _capStyle(context),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${points[i].entry.signalDbm} dBm',
                        maxLines: 1,
                        style: AppTextStyle.footnote.of(context, emphasized: true).toTabular.copyWith(color: cs.onSurface),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '信道 ${points[i].entry.channel} · ${points[i].entry.freqMhz} MHz',
                        maxLines: 1,
                        style: _capStyle(context),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ---- Wi-Fi 客户端 ----

  Widget _stationsCard(BuildContext context, AppState s, WirelessInfo? w) {
    final cs = context.colorScheme;
    final stations = w?.stations ?? const <WifiStation>[];
    return GrCard(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(AppGlyphs.devices, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text('Wi-Fi 客户端', maxLines: 1, style: _titleStyle(context))),
                _Pill('${stations.length} 台', tone: stations.isEmpty ? _PillTone.idle : _PillTone.ok),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (stations.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(child: Text('当前没有 Wi-Fi 客户端关联', style: _capStyle(context))),
            )
          else
            for (var i = 0; i < stations.length; i++) ...[
              if (i > 0) Container(height: 1, color: GrTokens.of(context).divider),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            stations[i].mac,
                            maxLines: 1,
                            style: AppTextStyle.footnote.of(context, emphasized: true).toTabular.copyWith(color: cs.onSurface),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '信号 ${stations[i].signal == null ? '—' : '${stations[i].signal} dBm'} · 在线 ${_fmtDuration(stations[i].connectedSec)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _capStyle(context),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('收 ${stations[i].rxRate.isEmpty ? '—' : stations[i].rxRate}', maxLines: 1, style: _capStyle(context)),
                        const SizedBox(height: 2),
                        Text('发 ${stations[i].txRate.isEmpty ? '—' : stations[i].txRate}', maxLines: 1, style: _capStyle(context)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }

  // ---- 说明 / 守卫状态 ----

}

/// 切换说明与守卫：默认折叠（点标题行右侧箭头展开）；守卫待确认时那条提示强制显示。
class _NotesCard extends StatefulWidget {
  final AppState state;
  final WirelessInfo? info;
  const _NotesCard({required this.state, required this.info});

  @override
  State<_NotesCard> createState() => _NotesCardState();
}

class _NotesCardState extends State<_NotesCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final w = widget.info;
    final body = AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant, fontSize: 12.8, height: 1.55);
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final armed = w?.guardArmed ?? false;
    final left = (w?.guardDeadline ?? 0) - nowSec;
    return GrCard(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(AppGlyphs.info, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text('切换说明与守卫', maxLines: 1, style: _titleStyle(context))),
                if (armed)
                  _Pill(
                    left > 0 ? '守卫待确认 · 剩 $left 秒' : '守卫待确认（已超时）',
                    tone: _PillTone.warn,
                    dot: true,
                  ),
                GrMiniIconButton(
                  glyph: _open ? AppGlyphs.chevronUp : AppGlyphs.chevronDown,
                  tooltip: _open ? '收起说明' : '展开说明',
                  onPressed: () => setState(() => _open = !_open),
                ),
              ],
            ),
          ),
          if (_open) ...[
            const SizedBox(height: 8),
            Text('• 切换会重启无线热点：Wi-Fi 客户端断开约 15–25 秒后自动重连；有线 LAN（192.168.60.x）不受影响。', style: body),
            const SizedBox(height: 4),
            Text('• 变更守卫：切换成功后客户端会自动确认保留（guard-ok）；120 秒内没确认会自动回滚到原频段。', style: body),
            const SizedBox(height: 4),
            Text('• 信道范围：5 GHz 为 36/40/44/48/149/153/157/161/165；2.4 GHz 为 1–13（脚本会再校验一次）。', style: body),
          ],
          if (armed) ...[
            if (!_open) const SizedBox(height: 6),
            Text('• 当前有未确认的变更守卫（kind=${w!.guardKind.isEmpty ? '—' : w.guardKind}）；若刚切换成功，请稍候刷新确认状态。', style: body),
          ],
        ],
      ),
    );
  }
}

class _WifiSpectrumPainter extends CustomPainter {
  final String chartBand;
  final List<WifiSpectrumPoint> points;
  final int? localApChannel;
  final Color primary;
  final Color grid;
  final Color text;
  final Color surface;
  final Color onSurface;
  final List<Color> palette;

  const _WifiSpectrumPainter({
    required this.chartBand,
    required this.points,
    required this.localApChannel,
    required this.primary,
    required this.grid,
    required this.text,
    required this.surface,
    required this.onSurface,
    required this.palette,
  });

  Color _bssColor(String bssid) {
    var h = 7;
    for (final c in bssid.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return palette.isEmpty ? primary : palette[h % palette.length];
  }

  TextPainter _tp(String s, TextStyle style, {double? maxWidth}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    );
    tp.layout(maxWidth: maxWidth ?? double.infinity);
    return tp;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(36, 22, size.width - 10, size.height - 24);
    if (plot.width <= 8 || plot.height <= 8) return;
    final channels = wifiSpectrumChannels(chartBand);
    final gridPaint = Paint()
      ..color = grid.withValues(alpha: 0.14)
      ..strokeWidth = 1;
    final textStyle = TextStyle(fontSize: 9, color: text.withValues(alpha: 0.82));

    for (var dbm = 0; dbm >= -100; dbm -= 20) {
      final y = plot.top + wifiSpectrumY(dbm) * plot.height;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      final tp = _tp('$dbm', textStyle);
      tp.paint(canvas, Offset(plot.left - 5 - tp.width, y - tp.height / 2));
    }
    final unit = _tp('dBm', textStyle);
    unit.paint(canvas, Offset(plot.left - 5 - unit.width, 3));

    for (var i = 0; i < channels.length; i++) {
      final frac = channels.length <= 1 ? 0.5 : i / (channels.length - 1);
      final x = plot.left + frac * plot.width;
      canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), gridPaint);
      final tp = _tp('${channels[i]}', textStyle);
      tp.paint(canvas, Offset(x - tp.width / 2, plot.bottom + 5));
    }

    if (localApChannel != null) {
      final frac = wifiSpectrumX(chartBand, localApChannel!);
      if (frac != null) {
        final x = plot.left + frac * plot.width;
        final halfW = math.max(8.0, plot.width / channels.length * 0.32);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(x - halfW, plot.top, x + halfW, plot.bottom),
            const Radius.circular(6),
          ),
          Paint()..color = primary.withValues(alpha: 0.10),
        );
        final linePaint = Paint()
          ..color = primary.withValues(alpha: 0.75)
          ..strokeWidth = 1.4;
        var y = plot.top;
        while (y < plot.bottom) {
          final y2 = math.min(y + 4.0, plot.bottom);
          canvas.drawLine(Offset(x, y), Offset(x, y2), linePaint);
          y += 8.0;
        }
        final label = _tp('本机 AP', TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: primary));
        final maxLx = math.max(plot.left + 2, plot.right - label.width - 2);
        final lx = (x - label.width / 2).clamp(plot.left + 2, maxLx).toDouble();
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(lx - 3, plot.top + 3, label.width + 6, label.height + 2),
            const Radius.circular(4),
          ),
          Paint()..color = primary.withValues(alpha: 0.14),
        );
        label.paint(canvas, Offset(lx, plot.top + 4));
      }
    }

    final axisPaint = Paint()
      ..color = grid.withValues(alpha: 0.4)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(plot.left, plot.top), Offset(plot.left, plot.bottom), axisPaint);
    canvas.drawLine(Offset(plot.left, plot.bottom), Offset(plot.right, plot.bottom), axisPaint);

    final sorted = [...points]..sort((a, b) {
        if (a.stale != b.stale) return a.stale ? -1 : 1;
        return b.entry.signalDbm.compareTo(a.entry.signalDbm);
      });
    final bestByChannel = <int, WifiSpectrumPoint>{};
    for (final p in sorted) {
      if (p.stale) continue;
      final cur = bestByChannel[p.entry.channel];
      if (cur == null || p.entry.signalDbm > cur.entry.signalDbm) {
        bestByChannel[p.entry.channel] = p;
      }
    }
    for (final p in sorted) {
      final x = plot.left + p.x * plot.width;
      final y = plot.top + p.y * plot.height;
      final base = _bssColor(p.entry.bssid);
      final color = p.stale ? base.withValues(alpha: 0.35) : base;
      final radius = p.stale ? 3.6 : 4.4;
      canvas.drawCircle(Offset(x, y), radius, Paint()..color = color);
      canvas.drawCircle(
        Offset(x, y),
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = surface.withValues(alpha: p.stale ? 0.5 : 0.95),
      );
    }
    final labelStyle = TextStyle(fontSize: 9, color: onSurface.withValues(alpha: 0.88));
    for (final p in bestByChannel.values) {
      final x = plot.left + p.x * plot.width;
      final y = plot.top + p.y * plot.height;
      final name = p.entry.hidden ? '隐藏' : p.entry.ssid;
      final tp = _tp(name, labelStyle, maxWidth: math.min(96.0, plot.width * 0.35));
      var lx = x + 7;
      if (lx + tp.width > plot.right - 2) lx = x - 7 - tp.width;
      final maxLx = math.max(plot.left + 2, plot.right - tp.width - 2);
      lx = lx.clamp(plot.left + 2, maxLx).toDouble();
      final maxLy = math.max(plot.top + 2, plot.bottom - tp.height - 2);
      final ly = (y - tp.height - 4).clamp(plot.top + 2, maxLy).toDouble();
      tp.paint(canvas, Offset(lx, ly));
    }
  }

  bool _samePalette(List<Color> a, List<Color> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  bool shouldRepaint(covariant _WifiSpectrumPainter old) =>
      old.chartBand != chartBand ||
      !identical(old.points, points) ||
      old.localApChannel != localApChannel ||
      old.primary != primary ||
      old.grid != grid ||
      old.text != text ||
      old.surface != surface ||
      old.onSurface != onSurface ||
      !_samePalette(old.palette, palette);
}
