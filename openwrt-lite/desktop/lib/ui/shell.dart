// 外壳：FlClash 风格左侧导航 + 顶部标题栏 + 页面切换 + 全局提示。
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/config.dart';
import 'pages/camo_page.dart';
import 'pages/check_page.dart';
import 'pages/components_page.dart';
import 'pages/logs_page.dart';
import 'pages/overview_page.dart';
import 'pages/settings_page.dart';
import 'pages/srun_page.dart';
import 'pages/update_page.dart';
import 'theme.dart';
import 'widgets.dart';

class NavItem {
  final IconData icon;
  final String label;
  final String desc;
  const NavItem(this.icon, this.label, this.desc);
}

const List<NavItem> kNavItems = [
  NavItem(Icons.dashboard_rounded, '概览', '设备、组件与资源状态总览'),
  NavItem(Icons.extension_rounded, '组件', '安装、修复、卸载与开关组件'),
  NavItem(Icons.masks_rounded, '伪装', 'UA2F / TTL / IPID / NTP 劫持'),
  NavItem(Icons.wifi_tethering_rounded, '深澜', '校园网账号、测试登录与自动认证'),
  NavItem(Icons.health_and_safety_rounded, '体检', '配置是否够用（12 项逐项检查）'),
  NavItem(Icons.system_update_alt_rounded, '更新', '上传内置安装包并更新（保留配置）'),
  NavItem(Icons.article_rounded, '日志', '认证日志、诊断信息与深澜体检'),
  NavItem(Icons.settings_rounded, '设置', '连接、安全信任与 OpenWrt 原生功能'),
];

class Shell extends StatefulWidget {
  final AppState state;
  const Shell({super.key, required this.state});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _index = 0;
  StreamSubscription<Toast>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.state.toasts.listen(_showToast);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final s = widget.state;
      if (s.connected || s.connecting) return;
      final c = s.config;
      final canTry = c.host.trim().isNotEmpty && (c.useKey ? c.keyPath.trim().isNotEmpty : true);
      if (canTry) s.connect(silent: true);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _showToast(Toast t) {
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(
      SnackBar(
        width: 480,
        duration: Duration(seconds: t.error ? 4 : 2),
        content: Row(
          children: [
            Icon(
              t.error ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
              size: 18,
              color: t.error ? GrColors.fail : GrColors.ok,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(t.text)),
          ],
        ),
      ),
    );
  }

  void _go(int i) {
    if (i == _index) return;
    setState(() => _index = i);
  }

  Widget _page(AppState s) {
    switch (_index) {
      case 0:
        return OverviewPage(state: s, onNavigate: _go);
      case 1:
        return ComponentsPage(state: s, onNavigate: _go);
      case 2:
        return CamoPage(state: s, onNavigate: _go);
      case 3:
        return SrunPage(state: s, onNavigate: _go);
      case 4:
        return CheckPage(state: s, onNavigate: _go);
      case 5:
        return UpdatePage(state: s, onNavigate: _go);
      case 6:
        return LogsPage(state: s);
      default:
        return SettingsPage(state: s);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final item = kNavItems[_index];
    return Scaffold(
      body: AnimatedBuilder(
        animation: s,
        builder: (context, _) {
          final busy = s.busy || s.connecting;
          return Row(
            children: [
              _Sidebar(state: s, index: _index, onSelect: _go),
              Container(width: 1, color: GrColors.border),
              Expanded(
                child: Column(
                  children: [
                    _TopBar(item: item, state: s),
                    if (busy)
                      const SizedBox(
                        height: 2,
                        child: LinearProgressIndicator(
                          minHeight: 2,
                          backgroundColor: Colors.transparent,
                          color: GrColors.primary,
                        ),
                      ),
                    Expanded(child: _page(s)),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  final AppState state;
  final int index;
  final void Function(int) onSelect;

  const _Sidebar({required this.state, required this.index, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 214,
      color: GrColors.sidebar,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
            child: Row(
              children: [
                const GrIconBox(Icons.router_rounded, GrColors.primary, size: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'GrayRouter',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: GrColors.text, height: 1.2),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'OpenWrt Lite v$kAppVersion',
                        style: const TextStyle(fontSize: 10.5, color: GrColors.faint, height: 1.2),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                for (var i = 0; i < kNavItems.length; i++) _navTile(i),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 6),
              decoration: BoxDecoration(
                color: GrColors.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: GrColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: state.connected ? GrColors.ok : (state.connecting ? GrColors.warn : GrColors.fail),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          state.connected
                              ? state.config.host
                              : (state.connecting ? '正在连接…' : '未连接'),
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: GrColors.text),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: '刷新状态',
                        onPressed: state.busy || state.connecting ? null : state.refresh,
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            state.connected
                                ? (state.state == null ? '未安装基础组件' : 'OpenWrt · v${state.state!.ver}')
                                : 'v$kAppVersion · ${state.packageVersion.isEmpty ? '未内置安装包' : '安装包 v${state.packageVersion}'}',
                            style: const TextStyle(fontSize: 11, color: GrColors.faint),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          tooltip: '打开 OpenWrt 网页（LuCI）',
                          onPressed: state.openWeb,
                          icon: const Icon(Icons.open_in_browser_rounded, size: 17),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _navTile(int i) {
    final sel = index == i;
    final item = kNavItems[i];
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: sel ? GrColors.primary.withValues(alpha: 0.16) : Colors.transparent,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onSelect(i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Icon(item.icon, size: 18, color: sel ? GrColors.primary : GrColors.subtext),
                const SizedBox(width: 10),
                Text(
                  item.label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: sel ? FontWeight.w600 : FontWeight.w500,
                    color: sel ? GrColors.primary : GrColors.text,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final NavItem item;
  final AppState state;

  const _TopBar({required this.item, required this.state});

  String get _syncText {
    final t = state.lastSync;
    if (t == null) return '未刷新';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final busy = state.busy || state.connecting;
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 16, 14, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.label, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: GrColors.text, height: 1.2)),
                const SizedBox(height: 3),
                Text(item.desc, style: const TextStyle(fontSize: 12.5, color: GrColors.subtext)),
              ],
            ),
          ),
          if (busy) ...[
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: GrColors.primary),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: Text(
                state.busyLabel ?? (state.connecting ? '正在连接路由器…' : '处理中…'),
                style: const TextStyle(fontSize: 12.5, color: GrColors.subtext),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
          ],
          IconButton(
            tooltip: '刷新状态（上次：$_syncText）',
            onPressed: busy ? null : state.refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: '打开 OpenWrt 网页（LuCI）',
            onPressed: state.openWeb,
            icon: const Icon(Icons.open_in_browser_rounded),
          ),
        ],
      ),
    );
  }
}
