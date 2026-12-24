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
            desc: state.connError ?? '更新需要先连接路由器：请确认电脑已连到路由器网络，并在「设置」里填好地址与凭据。',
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
            desc: '先到「仪表盘」点「上传安装包并安装」，把内置安装包装到路由器上；之后就可以在这里做版本更新。',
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
      desc = '路由器端已经是最新版本，无需更新。若程序文件需要修复，可用「强制重装 / 修复」。';
      tone = GrTone.ok;
    } else if (routerVer.isEmpty || routerVer == 'unknown' || routerVer == 'na') {
      title = '路由器端版本未知 → v$pkgVer';
      desc = '可直接上传内置安装包并安装。';
      tone = GrTone.info;
    } else {
      final cmp = compareVersion(pkgVer, routerVer);
      if (cmp != null && cmp > 0) {
        title = '可更新：v$routerVer → v$pkgVer';
        desc = '上传内置安装包并更新，深澜账号与基础配置全部保留。';
        tone = GrTone.info;
      } else if (cmp != null && cmp < 0) {
        title = '安装包比路由器端旧：v$pkgVer < v$routerVer';
        desc = '通常说明桌面端比路由器端旧。确认要降级覆盖请用「强制重装 / 修复」。';
        tone = GrTone.warn;
      } else {
        title = '版本不一致：路由器端 v$routerVer，安装包 v$pkgVer';
        desc = '可直接上传更新（版本守卫会校验安装包版本）。';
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
                    const SizedBox(height: 4),
                    Text(
                      desc,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 13),
                    ),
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
        const SizedBox(height: 18),
        const SectionTitle('更新流程（全部由路由器端执行）', glyph: AppGlyphs.layers),
        const _FlowCard(
          steps: [
            (AppGlyphs.cloudDownload, '上传内置安装包', '桌面端把内置的 openwrt-lite.tar.gz 通过 SSH 传到 /tmp/gr-pkg 并解包，完成后自动清理。'),
            (AppGlyphs.verified, '版本守卫', 'component update 校验安装包 VERSION 与 --expect-version 是否一致；错误版本、降级会被拒绝（--force 可覆盖）。'),
            (AppGlyphs.memory, 'overlay 空间预检', '按组件表估算所需空间，不足时直接拒绝，避免装到一半失败。'),
            (AppGlyphs.layers, '逐组件安装', '按已安装组件逐个执行 install.sh；保留 srun.yaml 账号配置与 config，旧程序备份到 backup-install-*。'),
            (AppGlyphs.sync, '恢复服务', '更新后自动恢复伪装层（camo on）与自动认证守护（grayrouter-srun 服务）。'),
            (AppGlyphs.checkCircle, 'sha256 校验', '按 /etc/grayrouter-owrt/manifest.sha256 校验 6 个程序文件，结果随更新结果一起返回。'),
          ],
        ),
      ],
    );
  }

  Future<void> _confirmUpdate(BuildContext context, bool force) async {
    final pkgVer = state.packageVersion;
    final ok = await confirmDialog(
      context,
      title: force ? '强制重装 / 修复' : '上传并更新',
      message: force
          ? '将把内置安装包 v$pkgVer 重新覆盖安装到路由器（保留配置与账号），用于修复程序文件损坏或同版本重装。\n\n过程中请不要断电或关闭程序。'
          : '将把内置安装包 v$pkgVer 上传到路由器并执行 component update：\n\n· 保留深澜账号配置 srun.yaml 与基础配置 config\n· 旧程序文件备份到 /etc/grayrouter-owrt/backup-install-*\n· 不修改网络 / IP / Wi-Fi / 运行模式\n· 更新后自动恢复伪装层与自动认证守护\n\n过程中请不要断电或关闭程序。',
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

class _FlowCard extends StatelessWidget {
  final List<(Glyph, String, String)> steps;
  const _FlowCard({required this.steps});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Column(
        children: [
          for (var i = 0; i < steps.length; i++) ...[
            if (i > 0) Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 13),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${i + 1}',
                      style: AppTextStyle.caption1
                          .of(context, emphasized: true)
                          .copyWith(color: cs.primary),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          steps[i].$2,
                          style: AppTextStyle.subheadline
                              .of(context, emphasized: true)
                              .copyWith(color: cs.onSurface),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          steps[i].$3,
                          style: AppTextStyle.footnote
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 12.8),
                        ),
                      ],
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
        const SectionTitle('桌面端在线更新（GrayRouter Desk 本机）', glyph: AppGlyphs.cloudDownload),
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'GrayRouter Desk v${d.currentVersion}',
                          style: AppTextStyle.title3
                              .of(context, emphasized: true)
                              .copyWith(color: cs.onSurface),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '从 GitHub Releases 检查最新正式版：安装版下载并校验 sha256 后一键静默更新、自动重启；便携版改为打开发布页。',
                          style: AppTextStyle.footnote
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  StatusPill(
                    d.canSelfUpdate
                        ? '安装版 · 可一键更新'
                        : (Platform.isAndroid ? '安卓版 · 打开发布页' : '便携版 · 打开发布页'),
                    tone: d.canSelfUpdate ? GrTone.ok : GrTone.info,
                    glyph: d.canSelfUpdate ? AppGlyphs.checkCircle : AppGlyphs.info,
                  ),
                  const StatusPill('手动检查（启动不联网）', tone: GrTone.neutral, glyph: AppGlyphs.cloudDownload),
                  const StatusPill('更新包 sha256 校验', tone: GrTone.ok, glyph: AppGlyphs.verified),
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
          Text('点击「检查更新」查询 GitHub 上的最新正式版（需要能访问外网）。', style: bodyStyle),
          const SizedBox(height: 12),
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
          Text('正在查询 GitHub 最新版本…', style: bodyStyle),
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
          const SizedBox(height: 4),
          Text(
            rel == null
                ? 'GitHub 上暂无可在线更新的正式版（需要带安装包资产的 openwrt-lite-v* 发布）。'
                : 'GitHub 最新正式版为 v${rel.version}（${rel.tag}），没有比本机更新的版本。',
            style: bodyStyle,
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
                  ? '安卓版不自动替换 APK：点「打开发布页下载」获取新版安装包。'
                  : '当前是便携版（exe 旁没有 unins000.exe，没经过安装器），不会自动替换文件：点「打开发布页下载」获取新版 zip。'
                      '用一次安装版（setup.exe）装好后，以后就能一键静默更新。',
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
            '${_fmtBytes(d.received)} / ${d.total > 0 ? _fmtBytes(d.total) : '大小未知'} · 下载完成后自动做 sha256 校验，再启动安装器',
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
                  '安装器已启动：应用即将退出，安装完成后会自动重启为新版本。',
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
