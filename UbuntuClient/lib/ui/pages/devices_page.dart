// 设备页（M2）：设备表 + DHCP 租约 + 静态租约。
//
// 数据（只读 ctl）：dev-list（JSON）、dhcp-leases（制表符）、lease-list（文本表）。
// 操作（全部走 ctl 白名单，写操作前都有确认框，危险动作用 danger:true → 默认取消）：
//   dev-block <MAC> / dev-unblock <MAC> / dev-unblock-all
//   lease-set <MAC> <IP> [备注] / lease-del <MAC> / lease-apply（重启共享连接，断几秒）
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/ctl_client.dart';
import '../../core/models.dart';
import '../glyphs.dart';
import '../widgets.dart';
import '../breakpoints.dart';

// ---------------------------------------------------------------------------
// 小工具 / 小件
// ---------------------------------------------------------------------------

TextStyle _titleStyle(BuildContext c) =>
    AppTextStyle.footnote.of(c, emphasized: true).copyWith(color: c.colorScheme.onSurfaceVariant);

TextStyle _subStyle(BuildContext c) => AppTextStyle.footnote.of(c, emphasized: true).copyWith(color: c.colorScheme.onSurface);

TextStyle _capStyle(BuildContext c) =>
    AppTextStyle.caption1.of(c).toTabular.copyWith(color: c.colorScheme.onSurfaceVariant);

({String value, String unit}) _human(num bytes) {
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
  return (value: s, unit: units[i]);
}

String _bytesText(num b) {
  final h = _human(b);
  return '${h.value} ${h.unit}';
}

String _kindCn(DeviceInfo d) {
  switch (d.kind) {
    case 'wifi':
      return '无线';
    case 'wired':
      return '有线';
    default:
      return '—';
  }
}

String _resultMsg(CtlResult? r) {
  if (r == null) return '没有响应';
  final m = r.msg.trim();
  if (m.isEmpty) return '退出码 ${r.exit}';
  return m.split('\n').first;
}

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

// ---------------------------------------------------------------------------
// 页面
// ---------------------------------------------------------------------------

class DevicesPage extends StatefulWidget {
  final AppState state;
  const DevicesPage({super.key, required this.state});

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  // 三张表归并成一个区：设备 / DHCP 租约 / 静态租约（段控切换）+ 搜索框（名称 / MAC / IP）。
  String _tab = 'dev';
  final TextEditingController _q = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.state.refreshDevices(quiet: true);
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final query = _q.text;
    return PageScroll(
      storageKey: 'scroll-devices',
      children: [
        if (s.lastError.isNotEmpty) ...[
          InfoBanner(s.lastError, tone: GrTone.fail, glyph: AppGlyphs.error),
          const SizedBox(height: 12),
        ],
        _DeviceSummary(state: s),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, c) {
            final seg = SegmentedControl<String>(
              segments: const [('dev', '设备'), ('dhcp', 'DHCP 租约'), ('static', '静态租约')],
              value: _tab,
              onChanged: (v) => setState(() => _tab = v),
            );
            final search = TextField(
              controller: _q,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: '搜索 名称 / MAC / IP'),
            );
            if (c.maxWidth >= 760) {
              return Row(
                children: [
                  SizedBox(width: 380, child: seg),
                  const SizedBox(width: 12),
                  Expanded(child: search),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [seg, const SizedBox(height: 10), search],
            );
          },
        ),
        const SizedBox(height: 14),
        switch (_tab) {
          'dhcp' => _DhcpLeaseCard(state: s, query: query),
          'static' => _StaticLeaseCard(state: s, query: query),
          _ => _DeviceListCard(state: s, query: query),
        },
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 顶部统计条
// ---------------------------------------------------------------------------

class _DeviceSummary extends StatelessWidget {
  final AppState state;
  const _DeviceSummary({required this.state});

  Widget _tile(BuildContext context, String value, String label, {Color? color}) {
    final cs = context.colorScheme;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              maxLines: 1,
              style: AppTextStyle.title2
                  .of(context, emphasized: true)
                  .toTabular
                  .copyWith(color: color ?? cs.onSurface, letterSpacing: -0.3),
            ),
            const SizedBox(height: 2),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _capStyle(context)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final s = state;
    final online = s.devices.where((d) => d.online).length;
    final blocked = s.devices.where((d) => d.blocked).length;
    return GrCard(
      radius: 32,
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          _tile(context, '$online', '在线设备', color: online > 0 ? cs.success : null),
          _tile(context, '${s.devices.length}', '设备总数'),
          _tile(context, '$blocked', '已拉黑', color: blocked > 0 ? cs.error : null),
          _tile(context, '${s.dhcpLeases.length}', 'DHCP 租约'),
          _tile(context, '${s.staticLeases.length}', '静态租约'),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 设备列表卡（宽 = 表格行；窄 = 两行卡片式）
// ---------------------------------------------------------------------------

class _DeviceListCard extends StatelessWidget {
  final AppState state;
  final String query;
  const _DeviceListCard({required this.state, this.query = ''});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final s = state;
    final all = s.devices;
    final needle = query.trim().toLowerCase();
    final devices = needle.isEmpty
        ? all
        : all.where((d) => '${d.displayName} ${d.mac} ${d.ip}'.toLowerCase().contains(needle)).toList();
    final online = all.where((d) => d.online).length;
    final blocked = all.where((d) => d.blocked).length;
    final busy = s.busy || s.connecting;

    return GrCard(
      radius: 32,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(AppGlyphs.devices, size: 18, color: cs.onSurfaceVariant),
                Text('设备', maxLines: 1, style: _titleStyle(context)),
                _Pill('在线 $online / ${all.length}', tone: online > 0 ? _PillTone.ok : _PillTone.idle, dot: online > 0),
                const Spacer(),
                if (blocked > 0)
                  TonalButtonTheme(
                    size: TonalButtonSize.compact,
                    child: TonalButton(
                      size: TonalButtonSize.compact,
                      glyph: AppGlyphs.lockOpen,
                      label: '解黑全部',
                      onPressed: busy ? null : () => _unblockAll(context, s),
                    ),
                  ),
                GrMiniIconButton(
                  glyph: AppGlyphs.refresh,
                  tooltip: '刷新设备',
                  onPressed: busy ? null : () => s.refreshDevices(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (devices.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 22),
              child: Center(
                child: busy
                    ? const ActivityIndicator(size: 18)
                    : Text(all.isEmpty ? '还没有设备数据，点右上角刷新' : '没有匹配「${query.trim()}」的设备', style: _capStyle(context)),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, c) {
                final wide = c.maxWidth >= GrBreakpoints.deviceTable;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (wide) ...[_headerRow(context), const SizedBox(height: 2)],
                    for (var i = 0; i < devices.length; i++) ...[
                      if (i > 0) Container(height: 1, color: cs.outline.withValues(alpha: 0.12)),
                      wide ? _wideRow(context, s, devices[i]) : _narrowRow(context, s, devices[i]),
                    ],
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _headerRow(BuildContext context) {
    final st = _capStyle(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          Expanded(flex: 4, child: Text('设备', style: st)),
          Expanded(flex: 3, child: Text('IP 地址', style: st)),
          Expanded(flex: 2, child: Text('接入', style: st)),
          Expanded(flex: 3, child: Text('流量 上 / 下', style: st)),
          Expanded(flex: 2, child: Text('状态', style: st)),
          SizedBox(width: 150, child: Text('操作', textAlign: TextAlign.end, style: st)),
        ],
      ),
    );
  }

  Widget _buttons(BuildContext context, AppState s, DeviceInfo d) {
    final cs = context.colorScheme;
    final busy = s.busy || s.connecting;
    final isV4 = RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(d.ip);
    final hasLease = s.staticLeases.any((l) => l.mac == d.mac);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        if (isV4 && !hasLease)
          GrMiniIconButton(
            glyph: AppGlyphs.pin,
            tooltip: '固定 IP（静态租约）',
            onPressed: busy ? null : () => _showLeaseDialog(context, s, mac: d.mac, ip: d.ip, name: d.name),
          ),
        if (d.blocked)
          TonalButtonTheme(
            size: TonalButtonSize.compact,
            child: TonalButton(
              size: TonalButtonSize.compact,
              glyph: AppGlyphs.lockOpen,
              label: '解黑',
              onPressed: busy ? null : () => _unblock(context, s, d),
            ),
          )
        else
          TextButton.icon(
            onPressed: busy ? null : () => _block(context, s, d),
            style: ButtonStyle.from(foregroundColor: cs.destructive),
            icon: GlyphIcon(AppGlyphs.block, size: 16),
            label: const Text('拉黑'),
          ),
      ],
    );
  }

  Widget _wideRow(BuildContext context, AppState s, DeviceInfo d) {
    final cs = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Tooltip(message: d.displayName, child: Text(d.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: _subStyle(context))),
                const SizedBox(height: 2),
                Text(d.mac, maxLines: 1, style: _capStyle(context)),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              d.ip.isEmpty ? '—' : d.ip,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.footnote.of(context, emphasized: true).toTabular.copyWith(color: cs.onSurface),
            ),
          ),
          Expanded(
            flex: 2,
            child: Row(
              spacing: 6,
              children: [
                GlyphIcon(
                  d.kind == 'wifi' ? AppGlyphs.wifi : (d.kind == 'wired' ? AppGlyphs.link : AppGlyphs.info),
                  size: 16,
                  color: cs.onSurfaceVariant,
                ),
                Flexible(
                  child: Text(
                    _kindCn(d),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('↑ ${_bytesText(d.up)}', maxLines: 1, style: _capStyle(context)),
                Text('↓ ${_bytesText(d.down)}', maxLines: 1, style: _capStyle(context)),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                _Pill(d.online ? '在线' : '离线', tone: d.online ? _PillTone.ok : _PillTone.idle, dot: d.online),
                if (d.blocked) const _Pill('已拉黑', tone: _PillTone.fail),
              ],
            ),
          ),
          SizedBox(
            width: 150,
            child: Align(alignment: AlignmentDirectional.centerEnd, child: _buttons(context, s, d)),
          ),
        ],
      ),
    );
  }

  Widget _narrowRow(BuildContext context, AppState s, DeviceInfo d) {
    final cs = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Tooltip(message: d.displayName, child: Text(d.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: _subStyle(context))),
                    const SizedBox(height: 2),
                    Text(d.mac, maxLines: 1, style: _capStyle(context)),
                  ],
                ),
              ),
              _buttons(context, s, d),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Pill(d.online ? '在线' : '离线', tone: d.online ? _PillTone.ok : _PillTone.idle, dot: d.online),
              if (d.blocked) const _Pill('已拉黑', tone: _PillTone.fail),
              Text(d.ip.isEmpty ? 'IP —' : 'IP ${d.ip}', style: _capStyle(context)),
              Text('${_kindCn(d)} · ↑ ${_bytesText(d.up)} · ↓ ${_bytesText(d.down)}', style: _capStyle(context).copyWith(color: cs.onSurfaceVariant)),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// DHCP 租约卡
// ---------------------------------------------------------------------------

class _DhcpLeaseCard extends StatelessWidget {
  final AppState state;
  final String query;
  const _DhcpLeaseCard({required this.state, this.query = ''});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final all = state.dhcpLeases;
    final needle = query.trim().toLowerCase();
    final leases = needle.isEmpty
        ? all
        : all.where((l) => '${l.name} ${l.mac} ${l.ip}'.toLowerCase().contains(needle)).toList();
    return GrCard(
      radius: 32,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 8,
            children: [
              GlyphIcon(AppGlyphs.clock, size: 18, color: cs.onSurfaceVariant),
              Expanded(child: Text('DHCP 租约', maxLines: 1, style: _titleStyle(context))),
              _Pill('${all.length} 条'),
            ],
          ),
          const SizedBox(height: 8),
          if (leases.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(child: Text(all.isEmpty ? '暂无有效租约' : '没有匹配的租约', style: _capStyle(context))),
            )
          else
            for (var i = 0; i < leases.length; i++) ...[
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
                          Tooltip(message: leases[i].name.isEmpty ? '未知主机' : leases[i].name, child: Text(leases[i].name.isEmpty ? '未知主机' : leases[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _subStyle(context))),
                          const SizedBox(height: 2),
                          Text('${leases[i].mac} · 到期 ${leases[i].expire}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _capStyle(context)),
                        ],
                      ),
                    ),
                    Text(
                      leases[i].ip,
                      maxLines: 1,
                      style: AppTextStyle.footnote.of(context, emphasized: true).toTabular.copyWith(color: cs.onSurface),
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

// ---------------------------------------------------------------------------
// 静态租约卡
// ---------------------------------------------------------------------------

class _StaticLeaseCard extends StatelessWidget {
  final AppState state;
  final String query;
  const _StaticLeaseCard({required this.state, this.query = ''});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final all = state.staticLeases;
    final needle = query.trim().toLowerCase();
    final leases = needle.isEmpty
        ? all
        : all.where((l) => '${l.name} ${l.mac} ${l.ip}'.toLowerCase().contains(needle)).toList();
    final busy = state.busy || state.connecting;
    return GrCard(
      radius: 32,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 32,
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(AppGlyphs.pin, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text('静态租约', maxLines: 1, style: _titleStyle(context))),
                _Pill('${all.length} 条'),
                TonalButtonTheme(
                  size: TonalButtonSize.compact,
                  child: TonalButton(
                    size: TonalButtonSize.compact,
                    glyph: AppGlyphs.add,
                    label: '添加',
                    onPressed: busy ? null : () => _showLeaseDialog(context, state),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (leases.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(child: Text(all.isEmpty ? '暂无静态租约；点「添加」或设备行的图钉固定 IP' : '没有匹配的租约', style: _capStyle(context))),
            )
          else
            for (var i = 0; i < leases.length; i++) ...[
              if (i > 0) Container(height: 1, color: cs.outline.withValues(alpha: 0.12)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Tooltip(message: leases[i].name.isEmpty ? '未备注' : leases[i].name, child: Text(leases[i].name.isEmpty ? '未备注' : leases[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _subStyle(context))),
                          const SizedBox(height: 2),
                          Text('${leases[i].mac} → ${leases[i].ip}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _capStyle(context)),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: busy ? null : () => _deleteLease(context, state, leases[i]),
                      style: ButtonStyle.from(foregroundColor: cs.destructive),
                      icon: GlyphIcon(AppGlyphs.delete, size: 16),
                      label: const Text('删除'),
                    ),
                  ],
                ),
              ),
            ],
          const SizedBox(height: 8),
          Container(height: 1, color: cs.outline.withValues(alpha: 0.12)),
          const SizedBox(height: 10),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: Text(
                  '改完需点「立即生效」：会重启共享连接，网络断开几秒。',
                  maxLines: 2,
                  style: _capStyle(context),
                ),
              ),
              TonalButtonTheme(
                size: TonalButtonSize.section,
                child: TonalButton(
                  size: TonalButtonSize.section,
                  glyph: AppGlyphs.sync,
                  label: '立即生效',
                  onPressed: busy || leases.isEmpty ? null : () => _applyLeases(context, state),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 操作（确认框 + ctl 写入 + 刷新 + Banner）
// ---------------------------------------------------------------------------

Future<void> _block(BuildContext context, AppState s, DeviceInfo d) async {
  final ok = await confirmDialog(
    context,
    title: '拉黑 ${d.displayName}？',
    message: '拉黑后这台设备（${d.ip.isEmpty ? d.mac : d.ip}）会立即断网，Wi-Fi 与有线都拦；随时可以解黑。',
    confirmLabel: '拉黑',
    danger: true,
  );
  if (!ok || !context.mounted) return;
  final r = await s.invoke('dev-block ${d.mac}');
  if (!context.mounted) return;
  if (r != null && r.ok) {
    showGrBanner(context, '已拉黑 ${d.displayName}');
    await s.refreshDevices(quiet: true);
  } else {
    showGrBanner(context, '拉黑失败：${_resultMsg(r)}', error: true);
  }
}

Future<void> _unblock(BuildContext context, AppState s, DeviceInfo d) async {
  final r = await s.invoke('dev-unblock ${d.mac}');
  if (!context.mounted) return;
  if (r != null && r.ok) {
    showGrBanner(context, '已解黑 ${d.displayName}');
    await s.refreshDevices(quiet: true);
  } else {
    showGrBanner(context, '解黑失败：${_resultMsg(r)}', error: true);
  }
}

Future<void> _unblockAll(BuildContext context, AppState s) async {
  final n = s.devices.where((d) => d.blocked).length;
  final ok = await confirmDialog(
    context,
    title: '解除全部拉黑？',
    message: '当前有 $n 台设备被拉黑，确认后全部恢复联网。',
    confirmLabel: '全部解黑',
    danger: true,
  );
  if (!ok || !context.mounted) return;
  final r = await s.invoke('dev-unblock-all');
  if (!context.mounted) return;
  if (r != null && r.ok) {
    showGrBanner(context, _resultMsg(r));
    await s.refreshDevices(quiet: true);
  } else {
    showGrBanner(context, '解黑失败：${_resultMsg(r)}', error: true);
  }
}

Future<void> _deleteLease(BuildContext context, AppState s, StaticLease l) async {
  final label = l.name.isEmpty ? l.mac : '${l.name}（${l.mac} → ${l.ip}）';
  final ok = await confirmDialog(
    context,
    title: '删除静态租约？',
    message: '将删除 $label 的固定分配；需点「立即生效」后才会生效。',
    confirmLabel: '删除',
    danger: true,
  );
  if (!ok || !context.mounted) return;
  final r = await s.invoke('lease-del ${l.mac}');
  if (!context.mounted) return;
  if (r != null && r.ok) {
    showGrBanner(context, '已删除 ${l.mac} 的静态租约');
    await s.refreshDevices(quiet: true);
  } else {
    showGrBanner(context, '删除失败：${_resultMsg(r)}', error: true);
  }
}

Future<void> _applyLeases(BuildContext context, AppState s) async {
  final ok = await confirmDialog(
    context,
    title: '让静态租约立即生效？',
    message: '会重启共享连接（Gray-Router / LAN-USB），网络断开几秒；本客户端与路由器的连接也可能短暂中断，需要重新连接。',
    confirmLabel: '立即生效',
    danger: true,
  );
  if (!ok || !context.mounted) return;
  showGrBanner(context, '正在重新加载共享连接…');
  final r = await s.invoke('lease-apply', timeout: const Duration(seconds: 45));
  if (!context.mounted) return;
  if (r != null && r.ok) {
    showGrBanner(context, '已重新加载，静态租约生效');
    await s.refreshDevices(quiet: true);
  } else {
    showGrBanner(context, '生效失败：${_resultMsg(r)}', error: true);
  }
}

Widget _dlgField(BuildContext ctx, String label, TextEditingController c, String hint, {bool enabled = true}) {
  final cs = ctx.colorScheme;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: AppTextStyle.footnote.of(ctx, emphasized: true).copyWith(color: cs.onSurfaceVariant)),
      const SizedBox(height: 4),
      TextField(controller: c, enabled: enabled, decoration: InputDecoration(hintText: hint)),
    ],
  );
}

/// 静态租约对话框：MAC / IP / 备注（备注只能是字母数字 _ . + -，≤32 —— ctl 白名单校验）。
Future<void> _showLeaseDialog(BuildContext context, AppState s, {String mac = '', String ip = '', String name = ''}) async {
  final macC = TextEditingController(text: mac);
  final ipC = TextEditingController(text: ip);
  final nameC = TextEditingController(text: name);
  final macRe = RegExp(r'^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$');
  final ipRe = RegExp(r'^(\d{1,3}\.){3}\d{1,3}$');
  final nameRe = RegExp(r'^[A-Za-z0-9_.+-]{0,32}$');
  String? err;

  final ok = await showFloatingDialog<bool>(
    context: context,
    child: StatefulBuilder(
      builder: (ctx, setSt) {
        final cs = ctx.colorScheme;
        void submit() {
          final m = macC.text.trim().toLowerCase();
          final a = ipC.text.trim();
          final n = nameC.text.trim();
          String? e;
          if (!macRe.hasMatch(m)) {
            e = 'MAC 格式不对（如 aa:bb:cc:dd:ee:ff）';
          } else if (!ipRe.hasMatch(a) || a.split('.').any((x) => int.tryParse(x) == null || int.parse(x) > 255)) {
            e = 'IP 格式不对（如 192.168.50.100）';
          } else if (!nameRe.hasMatch(n)) {
            e = '备注只能用字母、数字、_ . + -（≤32 字符）';
          }
          if (e != null) {
            setSt(() => err = e);
            return;
          }
          Navigator.of(ctx).pop(true);
        }

        return AlertDialog(
          title: '静态租约（固定 IP）',
          hasFields: true,
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
            TextButton(onPressed: submit, child: const Text('保存')),
          ],
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _dlgField(ctx, 'MAC 地址', macC, 'aa:bb:cc:dd:ee:ff', enabled: mac.isEmpty),
                const SizedBox(height: 10),
                _dlgField(ctx, 'IP 地址', ipC, '192.168.50.100'),
                const SizedBox(height: 10),
                _dlgField(ctx, '备注（可选）', nameC, 'laptop / phone …'),
                const SizedBox(height: 8),
                Text(
                  '备注只能用字母、数字、_ . + -（≤32 字符）；IP 需在该设备所在网段。',
                  style: AppTextStyle.caption1.of(ctx).copyWith(color: cs.onSurfaceVariant),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    err!,
                    style: AppTextStyle.caption1.of(ctx, emphasized: true).copyWith(color: cs.destructive),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );

  final m = macC.text.trim().toLowerCase();
  final a = ipC.text.trim();
  final n = nameC.text.trim();
  macC.dispose();
  ipC.dispose();
  nameC.dispose();
  if (ok != true || !context.mounted) return;

  final r = await s.invoke('lease-set $m $a${n.isEmpty ? '' : ' $n'}');
  if (!context.mounted) return;
  if (r != null && r.ok) {
    showGrBanner(context, '已保存静态租约 $a（点「立即生效」后生效）');
    await s.refreshDevices(quiet: true);
  } else {
    showGrBanner(context, '保存失败：${_resultMsg(r)}', error: true);
  }
}
