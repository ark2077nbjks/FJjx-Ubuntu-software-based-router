// 更新页：显示路由器端版本 vs 内置安装包版本，上传内置包并调用后端 component update（保留配置）。
import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../theme.dart';
import '../widgets.dart';

class UpdatePage extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;

  const UpdatePage({super.key, required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    if (!state.connected) {
      return PageScroll(
        children: [
          EmptyHint(
            icon: Icons.system_update_alt_rounded,
            title: '尚未连接路由器',
            desc: state.connError ?? '更新需要先连接路由器：请确认电脑已连到路由器网络，并在「设置」里填好地址与凭据。',
            action: FilledButton.icon(
              onPressed: state.connecting ? null : () => state.connect(),
              icon: const Icon(Icons.link_rounded, size: 18),
              label: const Text('连接路由器'),
            ),
          ),
        ],
      );
    }
    final st = state.state;
    if (st == null) {
      return PageScroll(
        children: [
          EmptyHint(
            icon: Icons.download_rounded,
            title: '路由器端尚未安装 OpenWrt Lite',
            desc: '先到「概览」点「上传安装包并安装」，把内置安装包装到路由器上；之后就可以在这里做版本更新。',
            action: FilledButton(onPressed: () => onNavigate(0), child: const Text('去概览安装')),
          ),
        ],
      );
    }

    final routerVer = st.ver;
    final pkgVer = state.packageVersion;
    final busy = state.busy;

    String title;
    String desc;
    Color color;
    if (pkgVer.isEmpty) {
      title = '未内置更新包';
      desc = '开发环境请先运行 python tool/build_pkg_asset.py 生成 assets/pkg/openwrt-lite.tar.gz，再重新构建或运行桌面端。';
      color = GrColors.warn;
    } else if (routerVer == pkgVer) {
      title = '版本一致：v$pkgVer';
      desc = '路由器端已经是最新版本，无需更新。若程序文件需要修复，可用「强制重装 / 修复」。';
      color = GrColors.ok;
    } else if (routerVer.isEmpty || routerVer == 'unknown' || routerVer == 'na') {
      title = '路由器端版本未知 → v$pkgVer';
      desc = '可直接上传内置安装包并安装。';
      color = GrColors.info;
    } else {
      final cmp = compareVersion(pkgVer, routerVer);
      if (cmp != null && cmp > 0) {
        title = '可更新：v$routerVer → v$pkgVer';
        desc = '上传内置安装包并更新，深澜账号与基础配置全部保留。';
        color = GrColors.primary;
      } else if (cmp != null && cmp < 0) {
        title = '安装包比路由器端旧：v$pkgVer < v$routerVer';
        desc = '通常说明桌面端比路由器端旧。确认要降级覆盖请用「强制重装 / 修复」。';
        color = GrColors.warn;
      } else {
        title = '版本不一致：路由器端 v$routerVer，安装包 v$pkgVer';
        desc = '可直接上传更新（版本守卫会校验安装包版本）。';
        color = GrColors.info;
      }
    }

    final canRun = !busy && pkgVer.isNotEmpty;

    return PageScroll(
      children: [
        // 版本对比
        Row(
          children: [
            Expanded(child: _VersionBox(label: '路由器端当前版本', value: 'v$routerVer', icon: Icons.router_rounded, color: GrColors.info)),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Icon(Icons.arrow_forward_rounded, color: GrColors.faint),
            ),
            Expanded(
              child: _VersionBox(
                label: '桌面端内置安装包',
                value: pkgVer.isEmpty ? '未找到' : 'v$pkgVer',
                icon: Icons.inventory_2_rounded,
                color: pkgVer.isEmpty ? GrColors.warn : GrColors.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        GrCard(
          color: color.withValues(alpha: 0.08),
          borderColor: color.withValues(alpha: 0.35),
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              GrIconBox(color == GrColors.ok ? Icons.verified_rounded : Icons.system_update_alt_rounded, color, size: 46),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: color)),
                    const SizedBox(height: 4),
                    Text(desc, style: const TextStyle(fontSize: 12.5, color: GrColors.subtext, height: 1.55)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: canRun ? () => _confirmUpdate(context, false) : null,
              icon: const Icon(Icons.cloud_upload_rounded, size: 17),
              label: const Text('上传并更新'),
            ),
            OutlinedButton.icon(
              onPressed: canRun ? () => _confirmUpdate(context, true) : null,
              icon: const Icon(Icons.build_circle_outlined, size: 17),
              label: const Text('强制重装 / 修复'),
            ),
          ],
        ),
        if (state.lastUpdate != null) ...[
          const SizedBox(height: 16),
          _ResultCard(outcome: state.lastUpdate!),
        ],
        if (state.lastUpdateError != null && state.lastUpdate == null) ...[
          const SizedBox(height: 16),
          InfoBanner(state.lastUpdateError!, color: GrColors.fail, icon: Icons.error_outline_rounded),
        ],
        const SizedBox(height: 16),
        const SectionTitle('更新流程（全部由路由器端执行）', icon: Icons.route_rounded),
        const _FlowCard(
          steps: [
            (Icons.cloud_upload_outlined, '上传内置安装包', '桌面端把内置的 openwrt-lite.tar.gz 通过 SSH 传到 /tmp/gr-pkg 并解包，完成后自动清理。'),
            (Icons.verified_outlined, '版本守卫', 'component update 校验安装包 VERSION 与 --expect-version 是否一致；错误版本、降级会被拒绝（--force 可覆盖）。'),
            (Icons.sd_storage_outlined, 'overlay 空间预检', '按组件表估算所需空间，不足时直接拒绝，避免装到一半失败。'),
            (Icons.layers_outlined, '逐组件安装', '按已安装组件逐个执行 install.sh；保留 srun.yaml 账号配置与 config，旧程序备份到 backup-install-*。'),
            (Icons.restore_rounded, '恢复服务', '更新后自动恢复伪装层（camo on）与自动认证守护（grayrouter-srun 服务）。'),
            (Icons.fact_check_outlined, 'sha256 校验', '按 /etc/grayrouter-owrt/manifest.sha256 校验 6 个程序文件，结果随更新结果一起返回。'),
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
  final IconData icon;
  final Color color;

  const _VersionBox({required this.label, required this.value, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return GrCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        children: [
          GrIconBox(icon, color, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 11.5, color: GrColors.subtext)),
                const SizedBox(height: 3),
                Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: GrColors.text)),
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
    final okColor = outcome.ok ? GrColors.ok : GrColors.fail;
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
      borderColor: okColor.withValues(alpha: 0.4),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(outcome.ok ? Icons.check_circle_rounded : Icons.error_rounded, color: okColor, size: 20),
              const SizedBox(width: 8),
              Text(
                outcome.ok ? (outcome.updated ? '更新成功' : '未做改动') : '更新失败',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: okColor),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(msg, style: const TextStyle(fontSize: 12.5, color: GrColors.text, height: 1.55)),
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
                      child: Text(r.$1, style: const TextStyle(fontSize: 12, color: GrColors.faint)),
                    ),
                    Expanded(
                      child: Text(r.$2, style: const TextStyle(fontSize: 12, color: GrColors.subtext, height: 1.45)),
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
  final List<(IconData, String, String)> steps;
  const _FlowCard({required this.steps});

  @override
  Widget build(BuildContext context) {
    return GrCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      child: Column(
        children: [
          for (var i = 0; i < steps.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: GrColors.primary.withValues(alpha: 0.16), shape: BoxShape.circle),
                    child: Text('${i + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: GrColors.primary)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(steps[i].$2, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: GrColors.text)),
                        const SizedBox(height: 3),
                        Text(steps[i].$3, style: const TextStyle(fontSize: 12, color: GrColors.subtext, height: 1.55)),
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
