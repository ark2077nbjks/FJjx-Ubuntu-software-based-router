// 软件更新面板（0.7.7 并入日志页；0.8.0 加桌面端在线更新）：
//   1) 桌面端在线更新（GrayRouter Desk 自身，经 GitHub Releases，不依赖路由器连接）
//   2) 路由器端更新（版本对比 → 上传内置包 → component update，保留配置）
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/app_update.dart';
import '../../core/models.dart';
import '../glyphs.dart';
import '../widgets.dart';

/// 软件更新面板（0.7.7：并入日志页第四页签，不再单独一页）。
/// 内容与原更新页完全一致；返回 Column，可嵌入任意滚动容器。
class UpdatePanel extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;

  const UpdatePanel({super.key, required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    // 0.8.0：桌面端在线更新（本机）不依赖路由器连接，始终显示；路由器端更新排在它下面。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeskUpdateCard(state: state),
        const SizedBox(height: 24),
        _routerSection(context),
      ],
    );
  }

  /// 路由器端更新（依赖连接状态与路由器端已安装组件）。
  Widget _routerSection(BuildContext context) {
    if (!state.connected) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EmptyHint(
            glyph: AppGlyphs.cloudDownload,
            title: '尚未连接路由器',
            desc: state.connError ?? '请先连接路由器。',
            action: FilledButton.icon(
              onPressed: state.connecting ? null : () => state.connect(),
              icon: GlyphIcon(AppGlyphs.link, size: 18),
              label: const Text('连接路由器'),
            ),
          ),
        ],
      );
    }
    if (state.state == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EmptyHint(
            glyph: AppGlyphs.cloudDownload,
            title: '路由器端尚未安装 OpenWrt Lite',
            desc: '先到「仪表盘」安装基础组件。',
            action: FilledButton(onPressed: () => onNavigate(0), child: const Text('去仪表盘安装')),
          ),
        ],
      );
    }

    final cs = context.colorScheme;
    final st = state.state!;
    final routerVer = st.ver;
    final pkgVer = state.packageVersion;
    final busy = state.busy;

    String title;
    String desc;
    GrTone tone;
    if (pkgVer.isEmpty) {
      title = '未内置更新包';
      desc = '开发环境请先运行 python tool/build_pkg_asset.py 生成 assets/pkg/openwrt-lite.tar.gz，再重新构建或运行桌面端。';
      tone = GrTone.warn;
    } else if (routerVer == pkgVer) {
      title = '版本一致：v$pkgVer';
      desc = '';
      tone = GrTone.ok;
    } else if (routerVer.isEmpty || routerVer == 'unknown' || routerVer == 'na') {
      title = '路由器端版本未知 → v$pkgVer';
      desc = '';
      tone = GrTone.info;
    } else {
      final cmp = compareVersion(pkgVer, routerVer);
      if (cmp != null && cmp > 0) {
        title = '可更新：v$routerVer → v$pkgVer';
        desc = '';
        tone = GrTone.info;
      } else if (cmp != null && cmp < 0) {
        title = '安装包比路由器端旧：v$pkgVer < v$routerVer';
        desc = '桌面端比路由器端旧，可用「强制重装 / 修复」覆盖。';
        tone = GrTone.warn;
      } else {
        title = '版本不一致：路由器端 v$routerVer，安装包 v$pkgVer';
        desc = '';
        tone = GrTone.info;
      }
    }
    final accent = grToneFg(context, tone);
    final fill = Color.alphaBlend(accent.withValues(alpha: 0.14), SurfaceLevel.card.colorOf(cs));
    final canRun = !busy && pkgVer.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _VersionBox(
                label: '路由器端当前版本',
                value: 'v$routerVer',
                glyph: AppGlyphs.status,
                color: cs.primary,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: GlyphIcon(AppGlyphs.chevronForward, size: 22, color: cs.outline),
            ),
            Expanded(
              child: _VersionBox(
                label: '桌面端内置安装包',
                value: pkgVer.isEmpty ? '未找到' : 'v$pkgVer',
                glyph: AppGlyphs.puzzle,
                color: pkgVer.isEmpty ? cs.warning : cs.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        GrCard(
          radius: 30,
          padding: const EdgeInsets.all(20),
          fill: fill,
          child: Row(
            children: [
              GrIconBox(tone == GrTone.ok ? AppGlyphs.verified : AppGlyphs.cloudDownload, accent, size: 50),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyle.title3
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurface),
                    ),
                    if (desc.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        desc,
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 13),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        TonalButtonTheme(
          size: TonalButtonSize.section,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: canRun ? () => _confirmUpdate(context, false) : null,
                icon: GlyphIcon(AppGlyphs.cloudDownload, size: 18),
                label: const Text('上传并更新'),
              ),
              TonalButton(
                size: TonalButtonSize.section,
                glyph: AppGlyphs.wrench,
                label: '强制重装 / 修复',
                onPressed: canRun ? () => _confirmUpdate(context, true) : null,
              ),
            ],
          ),
        ),
        if (state.lastUpdate != null) ...[
          const SizedBox(height: 18),
          _ResultCard(outcome: state.lastUpdate!),
        ],
        if (state.lastUpdateError != null && state.lastUpdate == null) ...[
          const SizedBox(height: 16),
          InfoBanner(state.lastUpdateError!, tone: GrTone.fail, glyph: AppGlyphs.error),
        ],
      ],
    );
  }

  Future<void> _confirmUpdate(BuildContext context, bool force) async {
    final pkgVer = state.packageVersion;
    final ok = await confirmDialog(
      context,
      title: force ? '强制重装 / 修复' : '上传并更新',
      message: force
          ? '将用内置安装包 v$pkgVer 覆盖安装到路由器（保留配置与账号）。\n\n期间请不要断电或关闭程序。'
          : '将上传内置安装包 v$pkgVer 并更新：保留账号与配置，不改动网络设置，完成后自动恢复服务。\n\n期间请不要断电或关闭程序。',
      confirmLabel: force ? '开始修复' : '开始更新',
    );
    if (ok) await state.updatePackage(force: force);
  }
}

class _VersionBox extends StatelessWidget {
  final String label;
  final String value;
  final Glyph glyph;
  final Color color;

  const _VersionBox({required this.label, required this.value, required this.glyph, required this.color});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return GrCard(
      radius: 26,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Row(
        children: [
          GrIconBox(glyph, color, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.title2
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurface),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  final UpdateOutcome outcome;
  const _ResultCard({required this.outcome});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final accent = outcome.ok ? cs.success : cs.error;
    final rows = <(String, String)>[];
    if (outcome.from.isNotEmpty || outcome.to.isNotEmpty) {
      rows.add(('版本', 'v${outcome.from.isEmpty ? '?' : outcome.from} → v${outcome.to.isEmpty ? '?' : outcome.to}'));
    }
    if (outcome.components.isNotEmpty) rows.add(('更新组件', outcome.components.join(' + ')));
    if (outcome.verify.isNotEmpty) rows.add(('程序校验', outcome.verify));
    if (outcome.restored.isNotEmpty) rows.add(('恢复服务', outcome.restored));
    if (outcome.reason.isNotEmpty) rows.add(('原因', outcome.reason));
    final msg = outcome.message.isNotEmpty ? outcome.message : (outcome.ok ? (outcome.updated ? '更新完成' : '未做改动') : '更新失败');
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      border: accent.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GlyphIcon(outcome.ok ? AppGlyphs.checkCircle : AppGlyphs.error, size: 20, color: accent),
              const SizedBox(width: 8),
              Text(
                outcome.ok ? (outcome.updated ? '更新成功' : '未做改动') : '更新失败',
                style: AppTextStyle.subheadline
                    .of(context, emphasized: true)
                    .copyWith(color: accent),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            msg,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: cs.onSurface, height: 1.5, fontSize: 13),
          ),
          if (rows.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 76,
                      child: Text(
                        r.$1,
                        style: AppTextStyle.caption1.of(context).copyWith(color: cs.outline),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        r.$2,
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant, fontSize: 12.5, height: 1.45),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (!outcome.ok && outcome.raw['log'] != null && '${outcome.raw['log']}'.isNotEmpty) ...[
            const SizedBox(height: 6),
            MonoBox('${outcome.raw['log']}', maxHeight: 200),
          ],
        ],
      ),
    );
  }
}

// ---------------- 桌面端在线更新（0.8.0，FlClash 同款「安装版 + 静默接替」方案） ----------------

String _fmtBytes(int b) {
  if (b >= 1048576) return '${(b / 1048576).toStringAsFixed(1)} MB';
  if (b >= 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  return '$b B';
}

/// 桌面端在线更新卡：查 GitHub Releases → 下载 setup → sha256 校验 → 静默安装重启。
/// 状态机在 DeskUpdateController（core/app_update.dart）；本组件只负责呈现与触发。
class DeskUpdateCard extends StatelessWidget {
  final AppState state;

  const DeskUpdateCard({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final d = state.deskUpdate;
    return AnimatedBuilder(
      animation: d,
      builder: (context, _) => _buildCard(context, d),
    );
  }

  Widget _buildCard(BuildContext context, DeskUpdateController d) {
    final cs = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('桌面端更新', glyph: AppGlyphs.cloudDownload),
        GrCard(
          radius: 30,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  GrIconBox(AppGlyphs.cloudDownload, cs.primary, size: 50),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'GrayRouter Desk v${d.currentVersion}',
                      style: AppTextStyle.title3
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurface),
                    ),
                  ),
                  StatusPill(
                    d.canSelfUpdate
                        ? (Platform.isAndroid ? '安卓版 · 可一键更新' : '安装版 · 可一键更新')
                        : (Platform.isAndroid ? '安卓版 · 打开发布页' : '便携版 · 打开发布页'),
                    tone: d.canSelfUpdate ? GrTone.ok : GrTone.info,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ..._statusArea(context, d),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _statusArea(BuildContext context, DeskUpdateController d) {
    final cs = context.colorScheme;
    final rel = d.release;
    final bodyStyle = AppTextStyle.footnote
        .of(context)
        .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 13);
    switch (d.phase) {
      case DeskUpdatePhase.idle:
        return [
          _actionRow([
            FilledButton.icon(
              onPressed: d.check,
              icon: GlyphIcon(AppGlyphs.refresh, size: 18),
              label: const Text('检查更新'),
            ),
          ]),
        ];
      case DeskUpdatePhase.checking:
        return [
          const LinearProgressIndicator(),
          const SizedBox(height: 10),
          Text('正在检查更新…', style: bodyStyle),
        ];
      case DeskUpdatePhase.upToDate:
        return [
          Row(
            children: [
              GlyphIcon(AppGlyphs.checkCircle, size: 20, color: cs.success),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '已是最新版本 v${d.currentVersion}',
                  style: AppTextStyle.subheadline.of(context, emphasized: true).copyWith(color: cs.success),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _actionRow([
            TonalButton(size: TonalButtonSize.section, glyph: AppGlyphs.refresh, label: '重新检查', onPressed: d.check),
            TonalButton(size: TonalButtonSize.section, glyph: AppGlyphs.openExternal, label: '打开发布页', onPressed: d.openReleasePage),
          ]),
        ];
      case DeskUpdatePhase.available:
        final notes = (rel?.notes ?? '').trim();
        return [
          Row(
            children: [
              GlyphIcon(AppGlyphs.cloudDownload, size: 20, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '发现新版本：v${rel?.version ?? '?'}（当前 v${d.currentVersion}）',
                  style: AppTextStyle.subheadline.of(context, emphasized: true).copyWith(color: cs.onSurface),
                ),
              ),
            ],
          ),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(notes, maxLines: 8, overflow: TextOverflow.ellipsis, style: bodyStyle),
          ],
          if (!d.canSelfUpdate) ...[
            const SizedBox(height: 8),
            Text(
              Platform.isAndroid
                  ? '这个版本没有发布安卓安装包：点「打开发布页下载」手动安装。'
                  : '便携版需手动下载安装；使用安装版后即可一键更新。',
              style: bodyStyle,
            ),
          ],
          const SizedBox(height: 12),
          _actionRow([
            if (d.canSelfUpdate)
              FilledButton.icon(
                onPressed: d.downloadAndInstall,
                icon: GlyphIcon(AppGlyphs.cloudDownload, size: 18),
                label: const Text('下载并更新'),
              )
            else
              FilledButton.icon(
                onPressed: d.openReleasePage,
                icon: GlyphIcon(AppGlyphs.openExternal, size: 18),
                label: const Text('打开发布页下载'),
              ),
            if (d.canSelfUpdate)
              TonalButton(
                size: TonalButtonSize.section,
                glyph: AppGlyphs.openExternal,
                label: '打开发布页',
                onPressed: d.openReleasePage,
              ),
            TonalButton(size: TonalButtonSize.section, glyph: AppGlyphs.refresh, label: '重新检查', onPressed: d.check),
          ]),
        ];
      case DeskUpdatePhase.downloading:
        final pct = d.progress == null ? null : (d.progress! * 100).toStringAsFixed(0);
        return [
          Text(
            '正在下载 v${rel?.version ?? '?'} 安装包…${pct == null ? '' : ' $pct%'}',
            style: bodyStyle.copyWith(color: cs.onSurface),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(minHeight: 8, value: d.progress),
          ),
          const SizedBox(height: 8),
          Text(
            '${_fmtBytes(d.received)} / ${d.total > 0 ? _fmtBytes(d.total) : '大小未知'}',
            style: bodyStyle.copyWith(fontSize: 12.5),
          ),
        ];
      case DeskUpdatePhase.verifying:
        return [
          const LinearProgressIndicator(),
          const SizedBox(height: 10),
          Text('下载完成，正在校验 sha256…', style: bodyStyle),
        ];
      case DeskUpdatePhase.launching:
        return [
          Row(
            children: [
              GlyphIcon(AppGlyphs.checkCircle, size: 20, color: cs.success),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  Platform.isAndroid ? '已弹出系统安装界面：点「安装」完成更新。' : '正在安装，完成后会自动重启。',
                  style: AppTextStyle.subheadline.of(context, emphasized: true).copyWith(color: cs.onSurface),
                ),
              ),
            ],
          ),
        ];
      case DeskUpdatePhase.failed:
        return [
          InfoBanner(d.error ?? '检查更新失败', tone: GrTone.fail, glyph: AppGlyphs.error),
          const SizedBox(height: 12),
          _actionRow([
            FilledButton.icon(
              onPressed: d.retry,
              icon: GlyphIcon(AppGlyphs.refresh, size: 18),
              label: const Text('重试'),
            ),
            TonalButton(
              size: TonalButtonSize.section,
              glyph: AppGlyphs.openExternal,
              label: '打开发布页',
              onPressed: d.openReleasePage,
            ),
          ]),
        ];
    }
  }

  Widget _actionRow(List<Widget> children) {
    return TonalButtonTheme(
      size: TonalButtonSize.section,
      child: Wrap(spacing: 8, runSpacing: 8, children: children),
    );
  }
}
