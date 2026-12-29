// 外壳：FlClash 同款 prism_ui NavigationSidebar（展开/收起）+ 顶栏 + 环境光背景。
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../core/app_state.dart';
import 'glyphs.dart';
import 'theme.dart';
import 'pages/components_page.dart';
import 'pages/connect_page.dart';
import 'pages/devices_page.dart';
import 'pages/docker_page.dart';
import 'pages/overview_page.dart';
import 'pages/speedtest_page.dart';
import 'pages/system_page.dart';
import 'pages/wireless_page.dart';
import 'widgets.dart';
import 'breakpoints.dart';

class NavItem {
  final Glyph glyph;
  final String label;
  final String desc;
  const NavItem(this.glyph, this.label, this.desc);
}

const List<NavItem> kNavItems = [
  NavItem(AppGlyphs.dashboard, '总览', '外网、网口与运行状态'),
  NavItem(AppGlyphs.devices, '设备', '在线设备、黑名单与静态租约'),
  NavItem(AppGlyphs.wifi, '无线', '当前频段与 2.4G / 5G 切换'),
  NavItem(AppGlyphs.puzzle, '组件', '基础 / 认证 / 伪装 / 自定义组件的开关与卸载重装'),
  NavItem(AppGlyphs.settings, '系统', '系统操作、配置存档、脚本与诊断'),
  NavItem(AppGlyphs.speed, '测速', '网速、网站连通性与游戏延迟（在路由器上测）'),
  NavItem(AppGlyphs.resources, 'Docker', '容器、镜像与启停管理（不重启 dockerd / 不自动 prune）'),
  NavItem(AppGlyphs.link, '连接', '连接配置与 SSH 状态'),
];

class Shell extends StatefulWidget {
  final AppState state;
  final int initialIndex;
  const Shell({super.key, required this.state, this.initialIndex = 0});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WindowListener {
  /// 窗口比这个窄时侧栏自动收起（重新变宽时自动展开）。
  static const double kSidebarAutoCollapseWidth = GrBreakpoints.sidebarAutoCollapse;

  int _index = 0;
  bool _sidebarExpanded = true;
  bool? _lastNarrow;
  bool _autoToggleScheduled = false;
  StreamSubscription<String>? _sub;
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, kNavItems.length - 1);
    // 首次按窗口逻辑宽度决定侧栏展开/收起。
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final logicalWidth = view.physicalSize.width / view.devicePixelRatio;
    _lastNarrow = logicalWidth < kSidebarAutoCollapseWidth;
    _sidebarExpanded = !(_lastNarrow ?? false);
    _sub = widget.state.messages.listen((text) {
      if (!mounted) return;
      showGrBanner(context, text, error: true);
    });
    // 最小化 / 还原 → 暂停 / 恢复采样（与 _GrTitleBarState 的 listener 并存）。
    windowManager.addListener(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (await windowManager.isMinimized()) widget.state.setWindowHidden(true);
      } catch (_) {}
      if (mounted && Platform.environment['USR_OPEN_APPEARANCE'] == '1') {
        await showFloatingDialog<void>(
          context: context,
          child: _GrAppearanceDialog(state: widget.state),
        );
      }
    });
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycleState);
  }

  /// 窗口越过窄/宽阈值时自动收起/展开侧栏（只在越线时动一次，不跟手动切换打架）。
  void _syncAutoSidebar(double width) {
    final narrow = width < kSidebarAutoCollapseWidth;
    if (_lastNarrow == narrow) return;
    _lastNarrow = narrow;
    if (_autoToggleScheduled) return;
    _autoToggleScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _autoToggleScheduled = false;
      if (!mounted) return;
      setState(() => _sidebarExpanded = !narrow);
    });
  }

  /// 每页自己的「上次刷新」时间（顶栏 tooltip 用）。
  DateTime? _syncTimeOf(int i) {
    final s = widget.state;
    switch (i) {
      case 0:
        return s.lastSync;
      case 1:
        return s.devicesSync;
      case 2:
        return s.wirelessSync;
      case 3:
        return s.componentsSync;
      case 4:
        return s.systemSync;
      case 6:
        return s.dockerSync;
      default:
        return null;
    }
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    _lifecycle?.dispose();
    _sub?.cancel();
    super.dispose();
  }

  // ---- 窗口最小化 / 隐藏 / 锁屏 → 暂停采样（PLAN-锁屏与最小化暂停采样-v1.md） ----
  @override
  void onWindowMinimize() => widget.state.setWindowHidden(true);

  @override
  void onWindowRestore() => widget.state.setWindowHidden(false);

  /// 只认 hidden / paused（最小化 / 锁屏 / 睡眠）；inactive 只是失焦（切到别的窗口），不暂停。
  void _onLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.hidden || s == AppLifecycleState.paused) {
      widget.state.setWindowHidden(true);
    } else if (s == AppLifecycleState.resumed) {
      widget.state.setWindowHidden(false);
    }
  }

  void _go(int i) {
    if (i == _index) return;
    setState(() => _index = i);
  }

  /// 顶栏刷新：按当前页刷新对应数据（总览 / 设备 / 无线 / 组件 / 系统 / Docker）。
  Future<void> _refresh() async {
    final s = widget.state;
    if (s.busy || s.connecting || s.dockerPullBusy) return;
    if (_index == 1) {
      await s.refreshDevices();
    } else if (_index == 2) {
      await s.refreshWireless();
    } else if (_index == 3) {
      await s.refreshComponents();
    } else if (_index == 4) {
      await s.refreshSystem();
    } else if (_index == 6) {
      await s.refreshDocker();
    } else {
      await s.refreshOverview();
    }
  }

  Widget _page(AppState s) {
    switch (_index) {
      case 0:
        return OverviewPage(state: s, onNavigate: _go);
      case 1:
        return DevicesPage(state: s);
      case 2:
        return WirelessPage(state: s);
      case 3:
        return ComponentsPage(state: s);
      case 4:
        return SystemPage(state: s);
      case 5:
        return SpeedtestPage(state: s, onNavigate: _go);
      case 6:
        return DockerPage(state: s);
      default:
        return ConnectPage(state: s, embedded: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return AnimatedBuilder(
      animation: s,
      builder: (context, _) {
        final tk = GrTokens.of(context);
        if (!s.connected) {
          return Surface(
            color: tk.page,
            child: Stack(
              children: [
                const Positioned.fill(child: _GrAmbient()),
                Column(
                  children: [
                    _GrTitleBar(state: s),
                    Expanded(child: ConnectPage(state: s)),
                  ],
                ),
              ],
            ),
          );
        }
        final item = kNavItems[_index];
        final busy = s.busy || s.connecting;
        return Surface(
          color: tk.page,
          child: Stack(
            children: [
              const Positioned.fill(child: _GrAmbient()),
              Column(
                children: [
                  _GrTitleBar(state: s),
                  Expanded(
                    child: LayoutBuilder(
                builder: (context, constraints) {
                  _syncAutoSidebar(constraints.maxWidth);
                  return Row(
                    children: [
                      _Sidebar(
                        state: s,
                        index: _index,
                        expanded: _sidebarExpanded,
                        onToggle: () => setState(() => _sidebarExpanded = !_sidebarExpanded),
                        onSelect: _go,
                      ),
                      Expanded(
                        child: SideSheetHost(
                          key: ValueKey<int>(_index),
                          child: Column(
                            children: [
                              _TopBar(
                                item: item,
                                state: s,
                                onRefresh: _refresh,
                                syncTime: _syncTimeOf(_index),
                              ),
                              if (busy)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(24, 2, 24, 0),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(999),
                                    child: const LinearProgressIndicator(
                                      minHeight: 3,
                                      backgroundColor: Color(0x00000000),
                                    ),
                                  ),
                                ),
                              Expanded(child: _page(s)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 背景：统一的主题实色页面底 + 极轻的单主色顶部渐变（不再使用多色 ambient 光斑）。
class _GrAmbient extends StatelessWidget {
  const _GrAmbient();

  @override
  Widget build(BuildContext context) {
    final tk = GrTokens.of(context);
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [tk.page, tk.ambientTint],
          ),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  final AppState state;
  final int index;
  final bool expanded;
  final VoidCallback onToggle;
  final void Function(int) onSelect;

  const _Sidebar({
    required this.state,
    required this.index,
    required this.expanded,
    required this.onToggle,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final tk = GrTokens.of(context);
    return Surface(
      color: tk.card,
      shape: BorderDirectional(end: BorderSide(color: tk.divider)),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: expanded ? 1.0 : 0.0),
        duration: const Duration(milliseconds: 250),
        curve: Easing.standard,
        builder: (context, p, _) => SizedBox(
          width: lerpDouble(48, 220, p),
          child: Column(
            children: [
              Expanded(
                child: NavigationSidebar(
                  destinations: [
                    for (final it in kNavItems) SidebarDestination(glyph: it.glyph, label: it.label),
                  ],
                  selectedIndex: index,
                  expanded: expanded,
                  onSelected: onSelect,
                  onToggle: onToggle,
                ),
              ),
              _SidebarStatus(state: state, expanded: expanded),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarStatus extends StatelessWidget {
  final AppState state;
  final bool expanded;

  const _SidebarStatus({required this.state, required this.expanded});

  String get _title => state.hostname.isNotEmpty ? state.hostname : state.config.host;

  String get _sub => state.osName.isNotEmpty ? state.osName : 'Ubuntu 软路由';

  @override
  Widget build(BuildContext context) {
    final tk = GrTokens.of(context);
    if (!expanded) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: tk.ok, shape: BoxShape.circle),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
      child: GrCard(
        glass: true,
        radius: 14,
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: tk.ok, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Tooltip(
                    message: _title,
                    child: Text(
                      _title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.subheadline
                          .of(context, emphasized: true)
                          .copyWith(color: tk.textPrimary),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text(
                _sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1.of(context).copyWith(color: tk.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final NavItem item;
  final AppState state;
  final VoidCallback onRefresh;
  final DateTime? syncTime;

  const _TopBar({required this.item, required this.state, required this.onRefresh, this.syncTime});

  String get _syncText {
    final t = syncTime;
    if (t == null) return '未刷新';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final tk = GrTokens.of(context);
    final busy = state.busy || state.connecting;
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tk.divider)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                GlyphIcon(item.glyph, size: 18, color: tk.textTertiary),
                const SizedBox(width: 8),
                Text(
                  item.label,
                  style: AppTextStyle.caption1.of(context, emphasized: true).copyWith(color: tk.textSecondary),
                ),
              ],
            ),
          ),
          if (busy) ...[
            ActivityIndicator(size: 16, color: tk.primary),
            const SizedBox(width: 8),
            Text(
              state.connecting ? '正在连接软路由…' : '处理中…',
              style: AppTextStyle.footnote.of(context).copyWith(color: tk.textSecondary),
            ),
            const SizedBox(width: 6),
          ],
          TonalButtonTheme(
            glass: true,
            size: TonalButtonSize.bar,
            child: TonalButtonGroup(
              size: TonalButtonSize.bar,
              children: [
                IconButton(
                  tooltip: '刷新本页（上次：$_syncText）',
                  onPressed: busy ? null : onRefresh,
                  icon: const GlyphIcon(AppGlyphs.refresh),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


/// 自绘标题栏（F4 / B6 无边框窗口）：高 40；左=标题，空白处按住拖动 / 双击最大化；右=主题·最小化·最大化/还原·关闭。
class _GrTitleBar extends StatefulWidget {
  final AppState state;
  const _GrTitleBar({required this.state});

  @override
  State<_GrTitleBar> createState() => _GrTitleBarState();
}

class _GrTitleBarState extends State<_GrTitleBar> with WindowListener {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _syncMaximized();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  Future<void> _syncMaximized() async {
    try {
      final v = await windowManager.isMaximized();
      if (mounted && v != _maximized) setState(() => _maximized = v);
    } catch (_) {}
  }

  Future<void> _toggleMaximize() async {
    try {
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
    } catch (_) {}
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _maximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _maximized = false);
  }

  @override
  Widget build(BuildContext context) {
    final tk = GrTokens.of(context);
    final brightness = tk.brightness;
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: tk.card,
        border: Border(bottom: BorderSide(color: tk.divider)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 14),
          GlyphIcon(AppGlyphs.link, size: 14, color: tk.textSecondary),
          const SizedBox(width: 6),
          Text(
            'Ubuntu Soft Router',
            style: AppTextStyle.footnote.of(context, emphasized: true).copyWith(color: tk.textSecondary),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => windowManager.startDragging(),
              onDoubleTap: _toggleMaximize,
              child: const SizedBox.expand(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: GrThemeMenuButton(state: widget.state),
          ),
          WindowCaptionButton.minimize(brightness: brightness, onPressed: windowManager.minimize),
          _maximized
              ? WindowCaptionButton.unmaximize(brightness: brightness, onPressed: _toggleMaximize)
              : WindowCaptionButton.maximize(brightness: brightness, onPressed: _toggleMaximize),
          WindowCaptionButton.close(brightness: brightness, onPressed: windowManager.close),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

/// 标题栏「外观」面板：6 套内置主题 + 深色/浅色/跟随系统，实时生效并写入 config.json。
class GrThemeMenuButton extends StatelessWidget {
  final AppState state;
  const GrThemeMenuButton({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final tk = GrTokens.of(context);
    final preset = state.themePreset;
    final mode = state.themeMode;
    return IconButton(
      tooltip: '主题外观（当前：${preset.label}·${mode.label}）',
      padding: EdgeInsets.zero,
      iconSize: 17,
      style: ButtonStyle.from(
        minimumSize: const Size.square(32),
        fixedSize: const Size.square(32),
        tapTargetSize: TapTargetSize.shrinkWrap,
        foregroundColor: tk.textSecondary,
      ),
      onPressed: () => showFloatingDialog<void>(
        context: context,
        child: _GrAppearanceDialog(state: state),
      ),
      icon: const GlyphIcon(AppGlyphs.palette, size: 17),
    );
  }
}

class _GrAppearanceDialog extends StatelessWidget {
  final AppState state;
  const _GrAppearanceDialog({required this.state});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final tk = GrTokens.of(context);
        final currentPreset = state.themePreset;
        final currentMode = state.themeMode;
        return Container(
          width: 640,
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
          decoration: BoxDecoration(
            color: tk.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tk.border),
            boxShadow: grShadow(context),
          ),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const GlyphIcon(AppGlyphs.palette, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '外观',
                        style: AppTextStyle.title2
                            .of(context, emphasized: true)
                            .copyWith(color: tk.textPrimary),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: GlyphIcon(AppGlyphs.close, size: 18, color: tk.textSecondary),
                    ),
                  ],
                ),
                Text(
                  '6 套内置主题 · 实时预览并写入本机配置',
                  style: AppTextStyle.footnote.of(context).copyWith(color: tk.textSecondary),
                ),
                const SizedBox(height: 14),
                Text(
                  '主题',
                  style: AppTextStyle.footnote.of(context, emphasized: true).copyWith(color: tk.textSecondary),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final p in kGrThemePresets)
                      _ThemeCard(
                        preset: p,
                        selected: p == currentPreset,
                        dark: currentMode == GrThemeMode.dark ||
                            (currentMode == GrThemeMode.system &&
                                tk.brightness == Brightness.dark),
                        onTap: () => state.setThemePreset(p),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  '显示模式',
                  style: AppTextStyle.footnote.of(context, emphasized: true).copyWith(color: tk.textSecondary),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final m in GrThemeMode.values) ...[
                      Expanded(
                        child: _ModeCard(
                          mode: m,
                          selected: m == currentMode,
                          onTap: () => state.setThemeMode(m),
                        ),
                      ),
                      if (m != GrThemeMode.values.last) const SizedBox(width: 10),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '当前：${currentPreset.label} · ${currentMode.label}',
                        style: AppTextStyle.caption1.of(context).copyWith(color: tk.textSecondary),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('完成'),
                    ),
                  ],
                ),
              ],
            ),
          );
      },
    );
  }
}

class _ThemeCard extends StatelessWidget {
  final GrThemePreset preset;
  final bool selected;
  final bool dark;
  final VoidCallback onTap;
  const _ThemeCard({required this.preset, required this.selected, required this.dark, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tk = GrTokens.of(context);
    final palette = grPaletteFor(preset, dark ? Brightness.dark : Brightness.light);
    return Semantics(
      button: true,
      selected: selected,
      label: '主题 ${preset.label}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 188,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: selected ? palette.page : tk.page,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? palette.primary : tk.border, width: selected ? 2 : 1),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: palette.page,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: palette.border),
                ),
                child: Center(
                  child: Container(
                    width: 22,
                    height: 14,
                    decoration: BoxDecoration(
                      color: palette.primary,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      preset.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.footnote
                          .of(context, emphasized: true)
                          .copyWith(color: tk.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preset.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1.of(context).copyWith(color: tk.textSecondary, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (selected)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: GlyphIcon(AppGlyphs.checkCircle, size: 16, color: palette.primary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  final GrThemeMode mode;
  final bool selected;
  final VoidCallback onTap;
  const _ModeCard({required this.mode, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tk = GrTokens.of(context);
    final subtitle = switch (mode) {
      GrThemeMode.dark => '深色界面',
      GrThemeMode.light => '明亮浅色',
      GrThemeMode.system => '跟随 Windows',
    };
    return Semantics(
      button: true,
      selected: selected,
      label: '显示模式 ${mode.label}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? tk.primaryContainer : tk.page,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? tk.primary : tk.border, width: selected ? 2 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                mode.label,
                style: AppTextStyle.footnote
                    .of(context, emphasized: true)
                    .copyWith(color: selected ? tk.onPrimaryContainer : tk.textPrimary),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: AppTextStyle.caption1.of(context).copyWith(
                  color: selected ? tk.onPrimaryContainer : tk.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
