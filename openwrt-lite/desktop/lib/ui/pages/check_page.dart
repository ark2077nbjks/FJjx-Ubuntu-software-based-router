// 体检页：12 项配置体检结果（来自路由器端 check-config --json，与安装包版本比对）。
import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../theme.dart';
import '../widgets.dart';

class CheckPage extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;

  const CheckPage({super.key, required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    if (!state.connected) {
      return const PageScroll(
        children: [
          EmptyHint(icon: Icons.wifi_off_rounded, title: '尚未连接路由器', desc: '连接成功后才会显示配置体检结果。'),
        ],
      );
    }
    if (state.state == null) {
      return PageScroll(
        children: [
          EmptyHint(
            icon: Icons.download_rounded,
            title: '基础组件未安装',
            desc: '请先到「概览」上传安装包并安装 OpenWrt Lite，再回来体检。',
            action: FilledButton(onPressed: () => onNavigate(0), child: const Text('去概览安装')),
          ),
        ],
      );
    }
    final chk = state.check;
    if (chk == null) {
      return PageScroll(
        children: [
          EmptyHint(
            icon: Icons.health_and_safety_outlined,
            title: '暂无体检结果',
            desc: '点击下面按钮在路由器上执行一次体检（grayrouter-owrt check-config --json）。',
            action: FilledButton.icon(
              onPressed: state.busy ? null : state.refresh,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('重新体检'),
            ),
          ),
        ],
      );
    }

    final color = chk.ok ? GrColors.ok : (chk.fail > 0 ? GrColors.fail : GrColors.warn);
    final title = chk.ok
        ? '配置足够，可以登录校园网'
        : (chk.fail > 0 ? '配置还不够，共 ${chk.fail} 项不足' : '有 ${chk.warn} 项提醒（不影响登录）');
    final sub = chk.ok
        ? (chk.warn > 0 ? '另有 ${chk.warn} 项提醒：不影响登录，但建议看一眼下面的建议。' : '所有检查项均通过。')
        : '请按每项下面的「修复建议」处理，改完后点右上角刷新重新体检。';

    return PageScroll(
      children: [
        GrCard(
          color: color.withValues(alpha: 0.08),
          borderColor: color.withValues(alpha: 0.35),
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              GrIconBox(
                chk.ok ? Icons.verified_rounded : Icons.report_problem_rounded,
                color,
                size: 48,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: color)),
                    const SizedBox(height: 5),
                    Text(sub, style: const TextStyle(fontSize: 12.5, color: GrColors.subtext, height: 1.5)),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        StatusPill('通过 ${chk.pass}', GrColors.ok, icon: Icons.check_rounded),
                        StatusPill('警告 ${chk.warn}', GrColors.warn, icon: Icons.warning_amber_rounded),
                        StatusPill('不足 ${chk.fail}', GrColors.fail, icon: Icons.cancel_rounded),
                        StatusPill('提示 ${chk.info}', GrColors.info, icon: Icons.info_rounded),
                        StatusPill('共 ${chk.items.length} 项', GrColors.faint),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: state.busy ? null : state.refresh,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('重新体检'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionTitle(
          '逐项结果',
          icon: Icons.fact_check_outlined,
          trailing: Text(
            '路由器端 v${chk.ver} · 安装包 v${chk.expect.isEmpty ? (state.packageVersion.isEmpty ? '未知' : state.packageVersion) : chk.expect}',
            style: const TextStyle(fontSize: 11.5, color: GrColors.faint),
          ),
        ),
        for (final it in chk.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _ItemCard(item: it),
          ),
        const SizedBox(height: 6),
        const Text(
          '体检由路由器端 grayrouter-owrt check-config 执行；「不足」项会让结论变成配置不够用，「警告」只做提醒。',
          style: TextStyle(fontSize: 11.5, color: GrColors.faint, height: 1.55),
        ),
      ],
    );
  }
}

class _ItemCard extends StatelessWidget {
  final CheckItem item;
  const _ItemCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final color = checkStatusColor(item.status);
    return GrCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(checkStatusIcon(item.status), color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(item.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: GrColors.text)),
                    StatusPill(checkStatusCn(item.status), color),
                  ],
                ),
                const SizedBox(height: 5),
                Text(item.text, style: const TextStyle(fontSize: 12.5, color: GrColors.subtext, height: 1.55)),
                if (item.hint.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.lightbulb_outline_rounded, size: 14, color: GrColors.warn.withValues(alpha: 0.9)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '修复建议：${item.hint}',
                          style: TextStyle(fontSize: 12, color: GrColors.warn.withValues(alpha: 0.92), height: 1.5),
                        ),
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
