// 无线页（M3）：无线组件单独一页管理 —— 热点概况 / 频段与信道切换 / Wi-Fi 客户端 / 说明。
//
// 数据（只读 SSH 探针，见 AppState.wirelessProbeCommand）：
//   band.env、iw dev <if> info、iw dev <if> station dump、iw reg get、grayrouter-guard status
// 操作：ctl `wifi-5g <ch>` / `wifi-2g <ch>` —— ctl 会先布 120 秒「变更守卫」（band），
//   再跑 set-band.sh（重启 AP，约 30 秒）；成功返回后 AppState.switchBand 会自动 `guard-ok`
//   确认保留，120 秒内不确认守卫会自动回滚到旧频段。
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../glyphs.dart';
import '../widgets.dart';
import '../breakpoints.dart';

const List<int> kChannels5g = [36, 40, 44, 48, 149, 153, 157, 161, 165];
const List<int> kChannels24g = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13];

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
    final cs = context.colorScheme;
    final (bg, fg) = switch (tone) {
      _PillTone.idle => (SurfaceLevel.block.colorOf(cs), cs.onSurfaceVariant),
      _PillTone.ok => (cs.successContainer, cs.onSuccessContainer),
      _PillTone.warn => (cs.warningContainer, cs.onWarningContainer),
      _PillTone.fail => (cs.errorContainer, cs.onErrorContainer),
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

class _MiniIconButton extends StatelessWidget {
  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onPressed;

  const _MiniIconButton({required this.glyph, required this.tooltip, this.onPressed});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return SizedBox(
      width: 30,
      height: 30,
      child: IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        iconSize: 17,
        style: ButtonStyle.from(
          minimumSize: const Size.square(30),
          fixedSize: const Size.square(30),
          tapTargetSize: TapTargetSize.shrinkWrap,
          foregroundColor: cs.onSurfaceVariant,
        ),
        onPressed: onPressed,
        icon: GlyphIcon(glyph, size: 17),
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.state.refreshWireless(quiet: true);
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
    final stations = _stationsCard(context, s, w);
    final notes = _notesCard(context, s, w);

    return PageScroll(
      children: [
        if (s.lastError.isNotEmpty) ...[
          InfoBanner(s.lastError, tone: GrTone.fail, glyph: AppGlyphs.error),
          const SizedBox(height: 12),
        ],
        LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth >= GrBreakpoints.wideTwoColumn) {
              return Row(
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
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [hero, bandCard, stations, notes],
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
      radius: 32,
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
          _MiniIconButton(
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
      radius: 32,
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

  // ---- Wi-Fi 客户端 ----

  Widget _stationsCard(BuildContext context, AppState s, WirelessInfo? w) {
    final cs = context.colorScheme;
    final stations = w?.stations ?? const <WifiStation>[];
    return GrCard(
      radius: 32,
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
              if (i > 0) Container(height: 1, color: cs.outline.withValues(alpha: 0.12)),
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

  Widget _notesCard(BuildContext context, AppState s, WirelessInfo? w) {
    final cs = context.colorScheme;
    final body = AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant, fontSize: 12.8, height: 1.55);
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final armed = w?.guardArmed ?? false;
    final left = (w?.guardDeadline ?? 0) - nowSec;
    return GrCard(
      radius: 32,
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
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text('• 切换会重启无线热点：Wi-Fi 客户端断开约 15–25 秒后自动重连；有线 LAN（192.168.60.x）不受影响。', style: body),
          const SizedBox(height: 4),
          Text('• 变更守卫：切换成功后客户端会自动确认保留（guard-ok）；120 秒内没确认会自动回滚到原频段。', style: body),
          const SizedBox(height: 4),
          Text('• 信道范围：5 GHz 为 36/40/44/48/149/153/157/161/165；2.4 GHz 为 1–13（脚本会再校验一次）。', style: body),
          if (armed) ...[
            const SizedBox(height: 6),
            Text('• 当前有未确认的变更守卫（kind=${w!.guardKind.isEmpty ? '—' : w.guardKind}）；若刚切换成功，请稍候刷新确认状态。', style: body),
          ],
        ],
      ),
    );
  }
}
