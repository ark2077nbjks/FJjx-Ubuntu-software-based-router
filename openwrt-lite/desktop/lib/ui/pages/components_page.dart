// 组件页：基础 / 伪装 / 深澜 三个组件的安装、修复、卸载与开关。
import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../theme.dart';
import '../widgets.dart';

class ComponentsPage extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;

  const ComponentsPage({super.key, required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    if (!state.connected) {
      return const PageScroll(
        children: [
          EmptyHint(
            icon: Icons.wifi_off_rounded,
            title: '尚未连接路由器',
            desc: '连接成功后才会显示组件列表，请先到「设置」完成连接。',
          ),
        ],
      );
    }
    if (state.state == null) {
      return PageScroll(
        children: [
          EmptyHint(
            icon: Icons.download_rounded,
            title: '基础组件未安装',
            desc: '路由器上还没有 OpenWrt Lite 基础组件，先到「概览」点「上传安装包并安装」。',
            action: FilledButton(
              onPressed: () => onNavigate(0),
              child: const Text('去概览安装'),
            ),
          ),
        ],
      );
    }
    final list = state.components;
    return PageScroll(
      children: [
        const InfoBanner(
          '组件统一由路由器端管理：安装/修复时桌面端会把内置安装包上传到路由器 /tmp 临时目录，完成后自动清理；卸载某个组件不会影响其它组件与账号配置。',
          color: GrColors.info,
          icon: Icons.info_outline_rounded,
        ),
        const SizedBox(height: 14),
        if (list.isEmpty)
          const EmptyHint(
            icon: Icons.extension_outlined,
            title: '没有组件信息',
            desc: '路由器端未返回组件表（可能是旧版后端），请先到「更新」页升级到 0.5.0。',
          )
        else
          for (final c in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _ComponentCard(state: state, c: c, onNavigate: onNavigate),
            ),
        const SizedBox(height: 4),
        _MaintenanceCard(state: state),
      ],
    );
  }
}

class _IdChip extends StatelessWidget {
  final String text;
  const _IdChip(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: GrColors.bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: GrColors.border),
      ),
      child: Text(
        text,
        style: const TextStyle(fontFamily: 'Consolas', fontSize: 11.5, color: GrColors.subtext),
      ),
    );
  }
}

class _ComponentCard extends StatelessWidget {
  final AppState state;
  final ComponentInfo c;
  final void Function(int index) onNavigate;

  const _ComponentCard({required this.state, required this.c, required this.onNavigate});

  IconData get _icon {
    switch (c.id) {
      case 'base':
        return Icons.memory_rounded;
      case 'camo':
        return Icons.masks_rounded;
      case 'srun':
        return Icons.wifi_tethering_rounded;
      default:
        return Icons.extension_rounded;
    }
  }

  Color get _color {
    switch (c.id) {
      case 'base':
        return GrColors.primary;
      case 'camo':
        return c.installed && c.running ? GrColors.ok : (c.installed ? GrColors.warn : GrColors.faint);
      case 'srun':
        return c.installed ? (c.running ? GrColors.ok : GrColors.info) : GrColors.faint;
      default:
        return GrColors.primary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final blocked = state.busy || !c.supported;
    return GrCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GrIconBox(_icon, _color, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(c.name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: GrColors.text)),
                        _IdChip(c.id),
                        if (c.installed) StatusPill('已安装', GrColors.ok, icon: Icons.check_rounded) else StatusPill('未安装', GrColors.faint, icon: Icons.remove_rounded),
                        if (c.installed) _runningPill(),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(c.desc, style: const TextStyle(fontSize: 12.5, color: GrColors.subtext, height: 1.55)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(Icons.sd_storage_outlined, size: 14, color: GrColors.faint),
                        const SizedBox(width: 5),
                        Text(
                          '安装约需 ${formatKb(c.needKb)} 空间${c.id == 'base' ? ' · 程序版本 v${state.state?.ver ?? '?'}' : ''}',
                          style: const TextStyle(fontSize: 11.5, color: GrColors.faint),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!c.supported) ...[
            const SizedBox(height: 12),
            InfoBanner(
              '当前设备不支持：${c.reason.isEmpty ? '不满足该组件的运行条件' : c.reason}。基础组件及体检、更新等通用功能仍可正常使用。',
              color: GrColors.warn,
              icon: Icons.block_rounded,
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _actions(context, blocked),
          ),
        ],
      ),
    );
  }

  Widget _runningPill() {
    if (c.id == 'camo') {
      return c.running
          ? StatusPill('运行中', GrColors.ok, icon: Icons.play_arrow_rounded)
          : StatusPill('未开启', GrColors.warn, icon: Icons.pause_rounded);
    }
    if (c.id == 'srun') {
      return c.running
          ? StatusPill('守护运行中', GrColors.ok, icon: Icons.play_arrow_rounded)
          : StatusPill('未开启自动认证', GrColors.subtext, icon: Icons.pause_rounded);
    }
    return StatusPill('程序 v${state.state?.ver ?? '?'}', GrColors.info, icon: Icons.verified_rounded);
  }

  List<Widget> _actions(BuildContext context, bool blocked) {
    final busy = state.busy;
    switch (c.id) {
      case 'base':
        return [
          FilledButton.icon(
            onPressed: blocked ? null : () => state.installComponent('base'),
            icon: const Icon(Icons.build_rounded, size: 17),
            label: const Text('重装基础组件（保留配置）'),
          ),
        ];
      case 'camo':
        if (!c.installed) {
          return [
            FilledButton.icon(
              onPressed: blocked ? null : () => state.installComponent('camo'),
              icon: const Icon(Icons.download_rounded, size: 17),
              label: const Text('安装伪装组件'),
            ),
          ];
        }
        return [
          if (c.running)
            OutlinedButton.icon(
              onPressed: busy ? null : state.camoOff,
              icon: const Icon(Icons.pause_rounded, size: 17),
              label: const Text('关闭伪装'),
            )
          else
            FilledButton.icon(
              onPressed: busy ? null : state.camoOn,
              icon: const Icon(Icons.play_arrow_rounded, size: 17),
              label: const Text('开启伪装'),
            ),
          OutlinedButton.icon(
            onPressed: busy ? null : () => state.installComponent('camo'),
            icon: const Icon(Icons.build_rounded, size: 17),
            label: const Text('修复安装'),
          ),
          TextButton.icon(
            onPressed: busy ? null : () => _removeCamo(context),
            style: TextButton.styleFrom(foregroundColor: GrColors.fail),
            icon: const Icon(Icons.delete_outline_rounded, size: 17),
            label: const Text('卸载'),
          ),
        ];
      case 'srun':
        if (!c.installed) {
          return [
            FilledButton.icon(
              onPressed: blocked ? null : () => state.installComponent('srun'),
              icon: const Icon(Icons.download_rounded, size: 17),
              label: const Text('安装深澜认证组件'),
            ),
          ];
        }
        return [
          FilledButton.icon(
            onPressed: () => onNavigate(3),
            icon: const Icon(Icons.edit_rounded, size: 17),
            label: const Text('配置账号'),
          ),
          OutlinedButton.icon(
            onPressed: busy ? null : () => state.installComponent('srun'),
            icon: const Icon(Icons.build_rounded, size: 17),
            label: const Text('修复安装'),
          ),
          TextButton.icon(
            onPressed: busy ? null : () => _removeSrun(context),
            style: TextButton.styleFrom(foregroundColor: GrColors.fail),
            icon: const Icon(Icons.delete_outline_rounded, size: 17),
            label: const Text('卸载'),
          ),
        ];
      default:
        return const <Widget>[];
    }
  }

  Future<void> _removeCamo(BuildContext context) async {
    final ok = await confirmDialog(
      context,
      title: '卸载伪装组件',
      message: '将移除 UA2F 程序、服务、配置及 4 张伪装 nft 表，并恢复 NTP 服务开关。\n\n基础组件与深澜认证组件保留，srun 账号配置不受影响。',
      confirmLabel: '卸载',
      danger: true,
    );
    if (ok) await state.removeComponent('camo');
  }

  Future<void> _removeSrun(BuildContext context) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('卸载深澜认证组件'),
        content: const Text('将移除 bitsrun 程序、值守服务与运行时日志，并关闭自动认证。\n\n账号配置 /etc/grayrouter-owrt/srun.yaml 默认保留，重装组件后可直接使用；如不再使用，可选择一并删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消', style: TextStyle(color: GrColors.subtext)),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: GrColors.fail),
            onPressed: () => Navigator.pop(ctx, 'purge'),
            child: const Text('卸载并删除账号配置'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: GrColors.fail),
            onPressed: () => Navigator.pop(ctx, 'keep'),
            child: const Text('仅卸载（保留账号）'),
          ),
        ],
      ),
    );
    if (choice == null) return;
    await state.removeComponent('srun', purge: choice == 'purge');
  }
}

class _MaintenanceCard extends StatelessWidget {
  final AppState state;
  const _MaintenanceCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final st = state.state;
    if (st == null) return const SizedBox.shrink();
    return GrCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('校验与维护', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: GrColors.text)),
          const SizedBox(height: 6),
          Text(
            '已安装程序文件按 /etc/grayrouter-owrt/manifest.sha256 校验：${st.verifyOk ? '全部一致（ok）' : '存在差异（${st.verify}）'}。'
            '固件升级（sysupgrade）会按 /lib/upgrade/keep.d/grayrouter-owrt 保留 /etc/grayrouter-owrt/ 与 /etc/config/ua2f。',
            style: const TextStyle(fontSize: 12.5, color: GrColors.subtext, height: 1.6),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: state.busy ? null : state.refresh,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('重新校验状态'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
