// 系统页（M4）：系统信息 / 系统操作（重启网络、重启、关机、救援、重启服务）/
// 配置快照（snapshot-*）/ 配置备份（backup-*）/ 脚本更新回滚（旧机缺 → 置灰）。
//
// 所有操作走 ctl 白名单；破坏性操作（重启/关机/救援/恢复快照/重启服务）先 confirmDialog
// （danger: true → 红色在右、默认取消）。快照保存/备份保存为低风险，直接执行 + Banner。

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/app_version.dart';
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

String _resultMsg(CtlResult? r) {
  if (r == null) return '没有响应';
  final m = r.msg.trim();
  if (m.isEmpty) return '退出码 ${r.exit}';
  return m.split('\n').first;
}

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

String _sizeText(int bytes) {
  if (bytes <= 0) return '—';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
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

// ---------------------------------------------------------------------------
// 页面
// ---------------------------------------------------------------------------

class SystemPage extends StatefulWidget {
  final AppState state;
  const SystemPage({super.key, required this.state});

  @override
  State<SystemPage> createState() => _SystemPageState();
}

class _SystemPageState extends State<SystemPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.state.refreshSystem(quiet: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return PageScroll(
      children: [
        if (s.lastError.isNotEmpty) ...[
          InfoBanner(s.lastError, tone: GrTone.fail, glyph: AppGlyphs.error),
          const SizedBox(height: 12),
        ],
        _SystemInfoCard(state: s),
        const SizedBox(height: 14),
        _ActionsCard(state: s),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, c) {
            final snaps = _SnapshotsCard(state: s);
            final backups = _BackupsCard(state: s);
            if (c.maxWidth >= GrBreakpoints.wideTwoColumn) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  Expanded(flex: 3, child: snaps),
                  Expanded(flex: 2, child: backups),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [snaps, backups],
            );
          },
        ),
        const SizedBox(height: 14),
        _ScriptsCard(state: s),
        const SizedBox(height: 14),
        _TimeCard(state: s),
        const SizedBox(height: 14),
        _LogsCard(state: s),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 系统信息（玻璃卡）
// ---------------------------------------------------------------------------

class _SystemInfoCard extends StatelessWidget {
  final AppState state;
  const _SystemInfoCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final st = state.stats;
    final busy = state.busy || state.connecting;
    final osName = (st?.osName.isNotEmpty ?? false) ? st!.osName : (state.osName.isNotEmpty ? state.osName : '—');
    final ver = state.scriptVersion.isEmpty ? '未知' : state.scriptVersion;

    return GrCard(
      glass: true,
      radius: 32,
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
      child: Row(
        spacing: 14,
        children: [
          GrIconBox(AppGlyphs.settings, cs.primary, size: 56),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Text('系统', maxLines: 1, style: _titleStyle(context)),
                    const SizedBox(width: 2),
                    _Pill(st == null ? '等待数据' : '已连接', tone: st == null ? _PillTone.idle : _PillTone.ok, dot: st != null),
                  ],
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    osName,
                    maxLines: 1,
                    style: AppTextStyle.title2.of(context, emphasized: true).copyWith(color: cs.onSurface),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (st != null && st.hostname.isNotEmpty) _Pill('主机名 ${st.hostname}'),
                    if (st != null && st.kernel.isNotEmpty) _Pill('内核 ${st.kernel}'),
                    _Pill('运行时长 ${_fmtUptime(st?.uptimeSec ?? 0)}'),
                    if (st != null) _Pill('负载 ${st.load1.toStringAsFixed(2)} · ${st.cores} 核'),
                    if (st?.tempC != null) _Pill('${st!.tempC!.toStringAsFixed(0)} °C'),
                    _Pill('脚本版本 $ver', tone: state.scriptVersion.isEmpty ? _PillTone.warn : _PillTone.idle),
                    _Pill('客户端 v$kAppVersion'),
                  ],
                ),
              ],
            ),
          ),
          _MiniIconButton(
            glyph: AppGlyphs.refresh,
            tooltip: '刷新系统页',
            onPressed: busy ? null : () => state.refreshSystem(),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 系统操作（重启网络 / 重启 / 关机 / 救援 / 重启服务）
// ---------------------------------------------------------------------------

Future<void> _act(
  BuildContext context,
  AppState s, {
  required String title,
  required String message,
  required String cmd,
  required String okText,
  required String confirmLabel,
  Duration timeout = const Duration(seconds: 30),
  bool refreshAfter = true,
}) async {
  final ok = await confirmDialog(context, title: title, message: message, confirmLabel: confirmLabel, danger: true);
  if (!ok || !context.mounted) return;
  final r = await s.invoke(cmd, timeout: timeout);
  if (!context.mounted) return;
  if (r != null && r.ok) {
    showGrBanner(context, okText);
    if (refreshAfter) {
      await s.refreshOverview(quiet: true);
      await s.refreshSystem(quiet: true);
    }
  } else {
    showGrBanner(context, '操作失败：${_resultMsg(r)}', error: true);
  }
}

class _ActionsCard extends StatelessWidget {
  final AppState state;
  const _ActionsCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final s = state;
    final busy = s.busy || s.connecting;

    final tiles = <(Glyph, String, String, VoidCallback?)>[
      (
        AppGlyphs.wifi,
        '重启网络',
        '重启 NetworkManager，断网约 1–2 秒',
        busy
            ? null
            : () => _act(
                context,
                s,
                title: '重启网络？',
                message: '会重启 NetworkManager（断网约 1–2 秒）；本客户端与路由器的 SSH 连接可能短暂中断，稍后自动恢复。',
                cmd: 'sys-power net-restart',
                okText: '已排程：2 秒后重启网络',
                confirmLabel: '重启网络',
              ),
      ),
      (
        AppGlyphs.refresh,
        '重启设备',
        '3 秒后重启软路由（SSH 会断开）',
        busy
            ? null
            : () => _act(
                context,
                s,
                title: '重启设备？',
                message: '3 秒后软路由会重启，所有设备断网约 1 分钟；恢复后本客户端可能需要重新连接。',
                cmd: 'sys-power reboot',
                okText: '已排程：3 秒后重启设备',
                confirmLabel: '重启',
                refreshAfter: false,
              ),
      ),
      (
        AppGlyphs.close,
        '关机',
        '3 秒后关机，需手动上电恢复',
        busy
            ? null
            : () => _act(
                context,
                s,
                title: '关闭软路由？',
                message: '3 秒后软路由会关机，所有设备断网；需要到设备旁手动上电才能恢复。',
                cmd: 'sys-power shutdown',
                okText: '已排程：3 秒后关机',
                confirmLabel: '关机',
                refreshAfter: false,
              ),
      ),
      (
        AppGlyphs.bolt,
        '一键救援',
        '关自动切换、清自加路由、重连主 WAN、重新认证并自检',
        busy
            ? null
            : () => _act(
                context,
                s,
                title: '一键救援？',
                message: '会关闭 WAN 自动切换、删掉自加的 metric 50 默认路由、必要时重连主 WAN 并重新认证，最后从主 WAN 自检外网。可能短暂断网。',
                cmd: 'rescue',
                okText: '救援完成',
                confirmLabel: '执行救援',
                timeout: const Duration(seconds: 60),
              ),
      ),
    ];

    final units = <(String, String, String)>[
      ('NetworkManager.service', 'NetworkManager', '重启网络管理（断网 1–2 秒）'),
      ('ssh.service', 'SSH', '重启 SSH 服务（当前客户端连接会断开）'),
      ('docker.service', 'Docker', '重启 Docker（容器短暂中断）'),
    ];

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
                GlyphIcon(AppGlyphs.warning, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text('系统操作', maxLines: 1, style: _titleStyle(context))),
                const _Pill('危险操作 · 均需二次确认', tone: _PillTone.warn),
              ],
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, c) {
              final cols = c.maxWidth >= GrBreakpoints.wideTwoColumn ? 4 : (c.maxWidth >= GrBreakpoints.statsTwoColumn ? 2 : 1);
              const gap = 10.0;
              final w = (c.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final t in tiles)
                    SizedBox(
                      width: w,
                      child: _ActionTile(glyph: t.$1, title: t.$2, desc: t.$3, onTap: t.$4),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Container(height: 1, color: cs.outline.withValues(alpha: 0.12)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('重启服务（sys-restart）：', style: _capStyle(context)),
              for (final u in units)
                TonalButtonTheme(
                  size: TonalButtonSize.compact,
                  child: TonalButton(
                    size: TonalButtonSize.compact,
                    glyph: AppGlyphs.sync,
                    label: u.$2,
                    onPressed: busy
                        ? null
                        : () => _act(
                            context,
                            s,
                            title: '重启 ${u.$1}？',
                            message: '${u.$3}。重启白名单单元：只允许 grayrouter-*.service / ssh.service / NetworkManager.service / docker.service。',
                            cmd: 'sys-restart ${u.$1}',
                            okText: '已重启 ${u.$1}',
                            confirmLabel: '重启',
                            refreshAfter: false,
                          ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  final Glyph glyph;
  final String title;
  final String desc;
  final VoidCallback? onTap;

  const _ActionTile({required this.glyph, required this.title, required this.desc, this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return PressSurface(
      fill: SurfaceLevel.block.colorOf(cs),
      shape: AppShape.all(24),
      onPressed: onTap,
      childFills: true,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          spacing: 12,
          children: [
            GrIconBox(glyph, cs.error, size: 40),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _subStyle(context)),
                  const SizedBox(height: 2),
                  Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: _capStyle(context)),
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
// 配置快照
// ---------------------------------------------------------------------------

Future<void> _saveSnapshot(BuildContext context, AppState s) async {
  final r = await s.invoke('snapshot-save', timeout: const Duration(seconds: 30));
  if (!context.mounted) return;
  if (r != null && r.ok) {
    showGrBanner(context, _resultMsg(r));
    await s.refreshSystem(quiet: true);
  } else {
    showGrBanner(context, '保存快照失败：${_resultMsg(r)}', error: true);
  }
}

Future<void> _restoreSnapshot(BuildContext context, AppState s, SysSnapshot snap, {required bool soft}) async {
  final label = soft ? '软恢复' : '恢复';
  final msg = soft
      ? '软恢复：把 ${snap.name} 解包回去并重载 NetworkManager 配置（不断网）；恢复前会自动把当前配置存一份。'
      : '恢复：把 ${snap.name} 解包回去，随后重启 NetworkManager（连接可能短暂断开）；恢复前会自动把当前配置存一份 pre-restore。';
  final ok = await confirmDialog(context, title: '$label ${snap.name}？', message: msg, confirmLabel: label, danger: true);
  if (!ok || !context.mounted) return;
  final r = await s.invoke('snapshot-${soft ? 'restore-soft' : 'restore'} ${snap.name}', timeout: const Duration(seconds: 60));
  if (!context.mounted) return;
  if (r != null && r.ok) {
    showGrBanner(context, '已$label ${snap.name}');
    await s.refreshOverview(quiet: true);
    await s.refreshSystem(quiet: true);
  } else {
    showGrBanner(context, '$label失败：${_resultMsg(r)}', error: true);
  }
}

class _SnapshotsCard extends StatelessWidget {
  final AppState state;
  const _SnapshotsCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final s = state;
    final snaps = s.snapshots;
    final busy = s.busy || s.connecting;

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
                GlyphIcon(AppGlyphs.clock, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text('配置快照', maxLines: 1, style: _titleStyle(context))),
                _Pill('${snaps.length} 份'),
                TonalButtonTheme(
                  size: TonalButtonSize.compact,
                  child: TonalButton(
                    size: TonalButtonSize.compact,
                    glyph: AppGlyphs.add,
                    label: '保存快照',
                    onPressed: busy ? null : () => _saveSnapshot(context, s),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (snaps.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(child: Text('还没有配置快照；点「保存快照」会给当前配置存一份', style: _capStyle(context))),
            )
          else
            for (var i = 0; i < snaps.length; i++) ...[
              if (i > 0) Container(height: 1, color: cs.outline.withValues(alpha: 0.12)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            snaps[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.footnote.of(context, emphasized: true).toTabular.copyWith(color: cs.onSurface),
                          ),
                          const SizedBox(height: 2),
                          Text('${snaps[i].date} · ${_sizeText(snaps[i].size)}', maxLines: 1, style: _capStyle(context)),
                        ],
                      ),
                    ),
                    TonalButtonTheme(
                      size: TonalButtonSize.compact,
                      child: TonalButton(
                        size: TonalButtonSize.compact,
                        glyph: AppGlyphs.undo,
                        label: '软恢复',
                        onPressed: busy ? null : () => _restoreSnapshot(context, s, snaps[i], soft: true),
                      ),
                    ),
                    TonalButtonTheme(
                      size: TonalButtonSize.compact,
                      child: TonalButton(
                        size: TonalButtonSize.compact,
                        glyph: AppGlyphs.refresh,
                        label: '恢复',
                        onPressed: busy ? null : () => _restoreSnapshot(context, s, snaps[i], soft: false),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          const SizedBox(height: 8),
          Text(
            '保留最近 10 份；恢复前会自动存一份 pre-restore。软恢复只重载配置（不断网）；「恢复」会重启 NetworkManager（连接可能短暂断开）。',
            style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant, fontSize: 11.5, height: 1.45),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 配置备份
// ---------------------------------------------------------------------------

Future<void> _saveBackup(BuildContext context, AppState s) async {
  final r = await s.invoke('backup-save', timeout: const Duration(seconds: 30));
  if (!context.mounted) return;
  if (r != null && r.ok) {
    showGrBanner(context, '已保存配置备份：${_resultMsg(r)}');
    await s.refreshSystem(quiet: true);
  } else {
    showGrBanner(context, '保存备份失败：${_resultMsg(r)}', error: true);
  }
}

class _BackupsCard extends StatelessWidget {
  final AppState state;
  const _BackupsCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final s = state;
    final backups = s.backups;
    final busy = s.busy || s.connecting;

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
                GlyphIcon(AppGlyphs.layers, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text('配置备份', maxLines: 1, style: _titleStyle(context))),
                _Pill('${backups.length} 份'),
                TonalButtonTheme(
                  size: TonalButtonSize.compact,
                  child: TonalButton(
                    size: TonalButtonSize.compact,
                    glyph: AppGlyphs.add,
                    label: '保存备份',
                    onPressed: busy ? null : () => _saveBackup(context, s),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (backups.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(child: Text('还没有配置备份；点「保存备份」生成一份', style: _capStyle(context))),
            )
          else
            for (var i = 0; i < backups.length; i++) ...[
              if (i > 0) Container(height: 1, color: cs.outline.withValues(alpha: 0.12)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      backups[i].id,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.footnote.of(context, emphasized: true).toTabular.copyWith(color: cs.onSurface),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${backups[i].created.isEmpty ? '—' : backups[i].created} · ${backups[i].sizeText} · ${backups[i].files} 个文件${backups[i].note.isEmpty ? '' : ' · ${backups[i].note}'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _capStyle(context),
                    ),
                  ],
                ),
              ),
            ],
          const SizedBox(height: 8),
          Text(
            '配置备份是整包 tar.gz + 清单（含配置白名单）。这里只做查看与保存，还原请用上面的「配置快照」或命令行。',
            style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant, fontSize: 11.5, height: 1.45),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 脚本更新 / 回滚（旧机缺 → 置灰）
// ---------------------------------------------------------------------------

Future<void> _runScriptCmd(BuildContext context, AppState s, String title, String cmd, String okText) async {
  final ok = await confirmDialog(
    context,
    title: title,
    message: '将通过 ctl 执行：$cmd',
    confirmLabel: '执行',
    danger: true,
  );
  if (!ok || !context.mounted) return;
  final r = await s.invoke(cmd, timeout: const Duration(seconds: 60));
  if (!context.mounted) return;
  if (r != null) {
    await showFloatingDialog<void>(
      context: context,
      child: Builder(
        builder: (ctx) => AlertDialog(
          title: title,
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('好')),
          ],
          child: SingleChildScrollView(
            child: Text(
              r.msg.trim().isEmpty ? '（无输出，退出码 ${r.exit}）' : r.msg.trim(),
              style: AppTextStyle.footnote.of(ctx).copyWith(color: ctx.colorScheme.onSurface, height: 1.5),
            ),
          ),
        ),
      ),
    );
    await s.refreshSystem(quiet: true);
  }
  if (context.mounted) {
    if (r == null) showGrBanner(context, '没有响应', error: true);
  }
}

class _ScriptsCard extends StatelessWidget {
  final AppState state;
  const _ScriptsCard({required this.state});

  static const _watched = [
    'script-update',
    'script-rollback',
    'scriptpack-version-set',
    'panic',
    'restore-scripts',
  ];

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final s = state;
    final caps = s.ctlCaps;
    final probed = caps.isNotEmpty;
    final missing = _watched.where((c) => caps[c] != true).toList();
    final allOk = probed && missing.isEmpty;
    final busy = s.busy || s.connecting;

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
                GlyphIcon(AppGlyphs.cloudDownload, size: 18, color: cs.onSurfaceVariant),
                Expanded(child: Text('脚本更新 / 回滚', maxLines: 1, style: _titleStyle(context))),
                if (!probed)
                  const _Pill('正在探测…')
                else if (allOk)
                  const _Pill('可用', tone: _PillTone.ok, dot: true)
                else
                  const _Pill('需升级脚本后可用', tone: _PillTone.warn, dot: true),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            !probed
                ? '正在探测真机 ctl 脚本支持哪些命令…'
                : allOk
                ? '真机 ctl 脚本支持这些命令；脚本版本：${s.scriptVersion.isEmpty ? '未知' : s.scriptVersion}。'
                : '真机 ctl 脚本缺少：${missing.join(' / ')}。旧机脚本版本较早（1.52.x 才有），这些按钮先置灰；升级脚本后刷新本页会自动可用。',
            style: AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant, fontSize: 12.8, height: 1.5),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _btn(context, s, '检查更新', AppGlyphs.search, 'script-update', '检查脚本更新',
                  busy || !s.hasCtl('script-update') ? null : () => _runScriptCmd(context, s, '检查更新', 'script-update preview', '')),
              _btn(context, s, '预演更新', AppGlyphs.eye, 'script-update', '预演脚本更新（apply --dry-run）',
                  busy || !s.hasCtl('script-update') ? null : () => _runScriptCmd(context, s, '预演更新', 'script-update apply --dry-run', '')),
              _btn(context, s, '回滚上一版', AppGlyphs.undo, 'script-rollback', '回滚上一版脚本',
                  busy || !s.hasCtl('script-rollback') ? null : () => _runScriptCmd(context, s, '回滚上一版', 'script-rollback previous', '')),
              _btn(context, s, '恢复脚本', AppGlyphs.cloudSync, 'restore-scripts', '从备份恢复脚本',
                  busy || !s.hasCtl('restore-scripts') ? null : () => _runScriptCmd(context, s, '恢复脚本', 'restore-scripts', '')),
              _btn(context, s, '紧急回滚（panic）', AppGlyphs.warning, 'panic', '紧急回滚（panic）',
                  busy || !s.hasCtl('panic') ? null : () => _runScriptCmd(context, s, '紧急回滚', 'panic', '')),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '真机脚本版本：${s.scriptVersion.isEmpty ? '未知（无 /var/lib/grayrouter/VERSION）' : s.scriptVersion}',
            style: _capStyle(context),
          ),
        ],
      ),
    );
  }

  Widget _btn(BuildContext context, AppState s, String label, Glyph glyph, String cap, String title, VoidCallback? onPressed) {
    return TonalButtonTheme(
      size: TonalButtonSize.compact,
      child: TonalButton(
        size: TonalButtonSize.compact,
        glyph: glyph,
        label: label,
        onPressed: onPressed,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 时间校准（HTTP Date；UDP 123 被校园网封时用）
// ---------------------------------------------------------------------------

Future<void> _syncTime(BuildContext context, AppState s) async {
  final r = await s.invoke('time-sync', timeout: const Duration(seconds: 30));
  if (!context.mounted) return;
  if (r != null && r.ok) {
    showGrBanner(context, _resultMsg(r));
    await s.refreshSystem(quiet: true);
  } else {
    showGrBanner(context, '校准失败：${_resultMsg(r)}', error: true);
  }
}

Future<void> _setupTimeTimer(BuildContext context, AppState s) async {
  final r = await s.invoke('time-setup', timeout: const Duration(seconds: 30));
  if (!context.mounted) return;
  if (r != null && r.ok) {
    showGrBanner(context, _resultMsg(r));
    await s.refreshSystem(quiet: true);
  } else {
    showGrBanner(context, '启用自动对时失败：${_resultMsg(r)}', error: true);
  }
}

class _TimeCard extends StatelessWidget {
  final AppState state;
  const _TimeCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final s = state;
    final t = s.timeStatus;
    final busy = s.busy || s.connecting;
    final tone = t == null ? _PillTone.idle : (t.sync == 1 ? _PillTone.ok : (t.sync == 0 ? _PillTone.warn : _PillTone.idle));
    final label = t == null ? '未知' : (t.sync == 1 ? '已同步' : (t.sync == 0 ? '有偏差' : '取不到网络时间'));
    final detail = t == null
        ? '还没取到时间状态（脚本包 1.53.1+ 才有 time-status）。'
        : '设备时间 ${t.now.isEmpty ? '—' : t.now} · 偏差 ${t.offset}s · 来源 ${t.source.isEmpty ? '—' : t.source}'
            '${t.last.isEmpty ? '' : ' · 上次对时 ${t.last}'}';
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
      child: Row(
        spacing: 12,
        children: [
          GrIconBox(AppGlyphs.clock, cs.primary, size: 40),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Text('时间校准', maxLines: 1, style: _titleStyle(context)),
                    _Pill(label, tone: tone, dot: t?.sync == 1),
                  ],
                ),
                const SizedBox(height: 4),
                Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: _capStyle(context)),
              ],
            ),
          ),
          TonalButtonTheme(
            size: TonalButtonSize.compact,
            child: TonalButton(
              size: TonalButtonSize.compact,
              glyph: AppGlyphs.sync,
              label: '校准时间',
              onPressed: busy ? null : () => _syncTime(context, s),
            ),
          ),
          TonalButtonTheme(
            size: TonalButtonSize.compact,
            child: TonalButton(
              size: TonalButtonSize.compact,
              glyph: AppGlyphs.clock,
              label: '启用每小时对时',
              onPressed: busy ? null : () => _setupTimeTimer(context, s),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 日志与诊断（只读：ctl diag / log-sources / log-tail）
// ---------------------------------------------------------------------------

Future<void> _runDiag(BuildContext context, AppState s) async {
  final r = await s.invoke('diag', timeout: const Duration(seconds: 40));
  if (!context.mounted) return;
  if (r == null) return;
  final text = r.msg.trim().isEmpty ? '（无输出，退出码 ${r.exit}）' : r.msg.trim();
  await showFloatingDialog<void>(
    context: context,
    child: Builder(
      builder: (ctx) => AlertDialog(
        title: '一键体检',
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('好')),
        ],
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 460),
          child: SingleChildScrollView(
            child: SelectableText(
              text,
              style: AppTextStyle.footnote.of(ctx).copyWith(color: ctx.colorScheme.onSurface, height: 1.45),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _showLogs(BuildContext context, AppState s) async {
  await showGrDetailSheet(
    context: context,
    title: '日志',
    builder: (_) => _LogsSheet(state: s),
  );
}

class _LogsCard extends StatelessWidget {
  final AppState state;
  const _LogsCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final s = state;
    final busy = s.busy || s.connecting;
    final off = s.logsUnsupported;
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
      child: Row(
        spacing: 12,
        children: [
          GrIconBox(AppGlyphs.logs, cs.primary, size: 40),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Text('日志与诊断', maxLines: 1, style: _titleStyle(context)),
                    _Pill(off ? '需升级脚本包' : '只读', tone: off ? _PillTone.warn : _PillTone.idle, dot: !off),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  off
                      ? '当前脚本包还没有 diag / log-sources（需 1.53.2+）；到「脚本更新」升级后再用。'
                      : '只读：一键体检（版本/连接/单元/端口/规则/组件/时间/日志摘要）+ 查看 grayrouter 日志 / systemd journal（最后 200 行）。',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _capStyle(context),
                ),
              ],
            ),
          ),
          TonalButtonTheme(
            size: TonalButtonSize.compact,
            child: TonalButton(
              size: TonalButtonSize.compact,
              glyph: AppGlyphs.search,
              label: '一键体检',
              onPressed: busy || off ? null : () => _runDiag(context, s),
            ),
          ),
          TonalButtonTheme(
            size: TonalButtonSize.compact,
            child: TonalButton(
              size: TonalButtonSize.compact,
              glyph: AppGlyphs.logs,
              label: '查看日志',
              onPressed: busy || off ? null : () => _showLogs(context, s),
            ),
          ),
        ],
      ),
    );
  }
}

class _LogsSheet extends StatefulWidget {
  final AppState state;
  const _LogsSheet({required this.state});

  @override
  State<_LogsSheet> createState() => _LogsSheetState();
}

class _LogsSheetState extends State<_LogsSheet> {
  String? _sel;
  String? _text;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    widget.state.refreshLogSources();
  }

  Future<void> _pick(LogSource src) async {
    setState(() {
      _sel = src.id;
      _loading = true;
      _text = null;
    });
    final t = await widget.state.logTail(src.id);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _text = t ?? '（读取失败）';
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final sources = s.logSources;
    final cs = context.colorScheme;
    return AnimatedBuilder(
      animation: s,
      builder: (context, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('日志源 ${sources.length} 个（点一个看最后 200 行）', style: _capStyle(context))),
                TonalButtonTheme(
                  size: TonalButtonSize.compact,
                  child: TonalButton(
                    size: TonalButtonSize.compact,
                    glyph: AppGlyphs.refresh,
                    label: '刷新源',
                    onPressed: () => s.refreshLogSources(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final src in sources)
                  _LogSourceChip(
                    src: src,
                    selected: _sel == src.id,
                    onTap: () => _pick(src),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (_loading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Center(child: Text('读取中…', style: _capStyle(context))),
              )
            else if (_text != null) ...[
              Text(_sel ?? '', style: _capStyle(context)),
              const SizedBox(height: 6),
              MonoBox(_text!, maxHeight: 460),
            ] else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text('选一个日志源查看内容。', style: _capStyle(context)),
              ),
            const SizedBox(height: 8),
            Text('只读：tail / journalctl（最后 200 行），不会改动任何文件或网络。', style: _capStyle(context).copyWith(color: cs.outline)),
          ],
        );
      },
    );
  }
}

class _LogSourceChip extends StatelessWidget {
  final LogSource src;
  final bool selected;
  final VoidCallback onTap;
  const _LogSourceChip({required this.src, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return PressSurface(
      fill: selected ? cs.primaryContainer : SurfaceLevel.block.colorOf(cs),
      shape: AppShape.all(12),
      onPressed: onTap,
      childFills: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(
          src.id.length > 5 ? src.id.substring(5) : src.id,
          style: AppTextStyle.caption1.of(context).copyWith(
                color: selected ? cs.onPrimaryContainer : cs.onSurfaceVariant,
                fontSize: 11.5,
              ),
        ),
      ),
    );
  }
}
