// 外壳：FlClash 同款 prism_ui NavigationSidebar（展开/收起）+ 页面标题栏（液态玻璃按钮）+ 环境光背景 + iOS 通知横幅。
import 'dart:async';
import 'dart:io';
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../core/app_state.dart';
import '../core/config.dart';
import 'glyphs.dart';
import 'page_motion.dart';
import 'pages/check_page.dart';
import 'pages/components_page.dart';
import 'pages/overview_page.dart';
import 'pages/settings_page.dart';
import 'widgets.dart';

class NavItem {
  final Glyph glyph;
  final String label;
  final String desc;
  const NavItem(this.glyph, this.label, this.desc);
}

// 0.7.2：伪装页与深澜页并入组件页（8→6）；0.7.7：更新页并入日志页（6→5）；0.7.8：日志页并入设置页（5→4）。
const List<NavItem> kNavItems = [
  NavItem(AppGlyphs.dashboard, '仪表盘', '设备状态总览'),
  NavItem(AppGlyphs.puzzle, '组件', '安装与配置'),
  NavItem(AppGlyphs.verified, '体检', '配置检查'),
  NavItem(AppGlyphs.settings, '设置', '连接、日志与更新'),
];

class Shell extends StatefulWidget {
  final AppState state;
  final int initialIndex;

  /// 仅预览/截图用：设置页直接落到某个页签（0=连接与信任 … 4=软件更新，5=外观；生产恒为 0）。
  final int initialSettingsTab;

  const Shell({super.key, required this.state, this.initialIndex = 0, this.initialSettingsTab = 0});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _index = 0;

  /// 「平滑」档滑动方向：+1 = 去往导航中更靠后的页签（新页从右进、旧页向左出），-1 = 反之。
  /// 与 FlClash / 手机 PageView 翻页方向一致，由 _go 在切页前记录。
  int _dir = 1;
  bool _sidebarExpanded = true;
  StreamSubscription<Toast>? _sub;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, kNavItems.length - 1);
    // 外观档位变化时外壳立即按新时长重建（页面切换 / 侧栏展开）。
    widget.state.uiPrefs.addListener(_onPrefs);
    _sub = widget.state.toasts.listen((t) {
      if (!mounted) return;
      showGrBanner(context, t.text, error: t.error);
    });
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
    widget.state.uiPrefs.removeListener(_onPrefs);
    super.dispose();
  }

  void _onPrefs() {
    if (mounted) setState(() {});
  }

  void _go(int i) {
    if (i == _index) return;
    setState(() {
      _dir = i > _index ? 1 : -1;
      _index = i;
    });
  }

  Widget _page(AppState s, {required bool mobile}) {
    // 页面切换动效跟随 设置 → 外观 的档位（0.8.4.1，FlClash 同款三档）：
    //   none   时长为 0，瞬间换页；
    //   smooth 平滑——手机/FlClash「滑动」同款（300ms easeOut）：窄窗底部导航时左右滑，
    //          桌面侧栏布局时上下滑（沿侧栏顺序，新页从下/上进入）；
    //   fade   淡出——FlClash「淡入」同款：旧页淡出、新页淡入交叉淡化（220ms easeInOut）。
    // 具体位移/透明度由 GrPageMotion 按档位与滑动轴计算（控件结构恒定，切换档位不重建当前页子树）。
    // 侧栏自身的 48/220 展开动画由 NavigationSidebar 在内部以 250ms Easing.standard 完成，
    // 「无」档时按 scale 归零。
    late final Widget page;
    switch (_index) {
      case 0:
        page = OverviewPage(state: s, onNavigate: _go);
      case 1:
        page = ComponentsPage(state: s, onNavigate: _go);
      case 2:
        page = CheckPage(state: s, onNavigate: _go);
      default:
        page = SettingsPage(state: s, onNavigate: _go, initialTab: widget.initialSettingsTab);
    }
    final prefs = s.uiPrefs;
    return AnimatedSwitcher(
      duration: prefs.pageDuration,
      // 曲线由 GrPageMotion 内部按档位应用（平滑 easeOut / 淡出 easeInOut），这里保持线性，
      // 好让进场页与退场页共用同一条正向进度 t（FlClash PageView 同款：两页同步移动）。
      switchInCurve: Curves.linear,
      switchOutCurve: Curves.linear,
      transitionBuilder: (child, animation) {
        final key = child is KeyedSubtree ? child.key : null;
        final childIndex = key is ValueKey<int> ? key.value : _index;
        return GrPageMotion(
          animation: animation,
          incoming: childIndex == _index,
          mode: prefs.motion,
          // 只有底部导航的窄窗（手机布局）左右滑；侧栏桌面布局按上下列表方向上下滑。
          axis: mobile ? Axis.horizontal : Axis.vertical,
          direction: _dir,
          child: child,
        );
      },
      layoutBuilder: (currentChild, previousChildren) => Stack(
        children: [
          for (final child in previousChildren) Positioned.fill(child: child),
          if (currentChild != null) Positioned.fill(child: currentChild),
        ],
      ),
      child: KeyedSubtree(key: ValueKey<int>(_index), child: page),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final item = kNavItems[_index];
    return AnimatedBuilder(
      animation: s,
      builder: (context, _) {
        final cs = context.colorScheme;
        final busy = s.busy || s.connecting;
        // FlClash 同款响应式导航：窄窗口（<600px）隐藏侧栏，底部导航条出现。
        final mobile = ViewScope.isMobileOf(context);
        final busyBar = Padding(
          padding: const EdgeInsets.fromLTRB(24, 2, 28, 0),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              // 上传安装包时为确定性进度（0..1），其余操作为不定进度。
              value: s.busyProgress,
              minHeight: 3,
              backgroundColor: Color(0x00000000),
            ),
          ),
        );
        return Surface(
          color: cs.surface,
          child: Stack(
            children: [
              const Positioned.fill(child: _GrAmbient()),
              mobile
                  // 0.7.9：FlClash 同款窄窗底部液态玻璃浮动 dock（prism_ui NavigationDock）——
                  // 悬浮在内容之上，内容从玻璃下方滚过被折射（页面底部留白见 grPageBottomInset）。
                  // 玻璃档位由 main.dart 的 PrismApp(liquidGlass: …) 按 设置 → 外观 提供（0.8.4）。
                  ? Stack(
                      children: [
                        Positioned.fill(
                          child: Column(
                            children: [
                              _TopBar(item: item, state: s),
                              if (busy) busyBar,
                              Expanded(child: _page(s, mobile: true)),
                            ],
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: NavigationDock(
                            destinations: [
                              for (final nav in kNavItems)
                                NavigationDockDestination(glyph: nav.glyph, label: nav.label),
                            ],
                            selectedIndex: _index,
                            onSelected: _go,
                          ),
                        ),
                      ],
                    )
                  : Row(
                children: [
                  _Sidebar(
                    state: s,
                    index: _index,
                    expanded: _sidebarExpanded,
                    onToggle: () => setState(() => _sidebarExpanded = !_sidebarExpanded),
                    onSelect: _go,
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        _TopBar(item: item, state: s),
                        if (busy) busyBar,
                        Expanded(child: _page(s, mobile: false)),
                      ],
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

/// 环境光背景：主色/第三色/第二色低透明光晕（随 设置 → 外观 的主题变化），液态玻璃面板会在上面产生折射与高光。
class _GrAmbient extends StatelessWidget {
  const _GrAmbient();

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [cs.surface, Color.alphaBlend(cs.primary.withValues(alpha: 0.06), cs.surface)],
              ),
            ),
          ),
          Positioned(left: -160, top: -150, child: _blob(cs.primary.withValues(alpha: 0.13), 460)),
          // 0.9.1.1：原写死的紫/靛两团光晕改走主题角色色（第三色/第二色），换主题不再残留固定色。
          Positioned(right: -120, bottom: -170, child: _blob(cs.tertiary.withValues(alpha: 0.08), 480)),
          Positioned(right: 280, top: -180, child: _blob(cs.secondary.withValues(alpha: 0.07), 400)),
        ],
      ),
    );
  }

  Widget _blob(Color color, double size) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
        ),
      );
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
    final cs = context.colorScheme;
    return Surface(
      color: cs.chromeSurface,
      shape: BorderDirectional(end: Divider.createBorderSide(context)),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: expanded ? 1.0 : 0.0),
        // 0.8.4.1：跟随 设置 → 外观 的动画档位（none → 0ms；平滑/淡出保持 250ms 基准）。
        duration: state.uiPrefs.scale(const Duration(milliseconds: 250)),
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

  String get _title {
    if (state.connected) return state.config.host;
    return state.connecting ? '正在连接…' : '未连接';
  }

  String get _sub {
    if (state.connected) {
      final st = state.state;
      return st == null ? '未安装基础组件' : 'OpenWrt · v${st.ver}';
    }
    final pkg = state.packageVersion.isEmpty ? '无内置包' : '包 v${state.packageVersion}';
    return 'v$kAppVersion · $pkg';
  }

  Color _dotColor(BuildContext context) {
    final cs = context.colorScheme;
    if (state.connected) return cs.success;
    return state.connecting ? cs.warning : cs.error;
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    if (!expanded) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: _dotColor(context), shape: BoxShape.circle),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
      child: GrCard(
        glass: true,
        radius: 22,
        padding: const EdgeInsets.fromLTRB(12, 9, 6, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: _dotColor(context), shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.subheadline
                        .of(context, emphasized: true)
                        .copyWith(color: cs.onSurface),
                  ),
                ),
                // 0.8.5.1：侧栏底部不再重复放「刷新状态」——顶栏「刷新」是全局唯一刷新入口
                // （与 Ubuntu Soft Router 客户端 U1 去重同一约定）。
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                MinIconButtonTheme(
                  child: IconButton(
                    tooltip: '打开 OpenWrt 网页（LuCI）',
                    onPressed: state.openWeb,
                    padding: EdgeInsets.zero,
                    icon: GlyphIcon(AppGlyphs.openExternal, size: 16),
                  ),
                ),
              ],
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

  const _TopBar({required this.item, required this.state});

  String get _syncText {
    final t = state.lastSync;
    if (t == null) return '未刷新';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final busy = state.busy || state.connecting;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 18, 8),
      child: Row(
        children: [
          // 标题区 = 窗口拖拽区（FlClash 同款：按住标题拖动、双击最大化/还原）。
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: Platform.isAndroid ? null : (_) => windowManager.startDragging(),
              onDoubleTap: () async {
                if (Platform.isAndroid) return;
                if (await windowManager.isMaximized()) {
                  await windowManager.unmaximize();
                } else {
                  await windowManager.maximize();
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.label,
                    style: AppTextStyle.pageTitle
                        .of(context, emphasized: true)
                        .copyWith(color: cs.onSurface),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.desc,
                    style: AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          if (busy) ...[
            ActivityIndicator(size: 16, color: cs.primary),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: Text(
                state.busyLabel ?? (state.connecting ? '正在连接路由器…' : '处理中…'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant),
              ),
            ),
            if (state.busyProgress != null) ...[
              const SizedBox(width: 6),
              Text(
                '${(state.busyProgress!.clamp(0.0, 1.0) * 100).round()}%',
                style: AppTextStyle.footnote
                    .of(context, emphasized: true)
                    .copyWith(color: cs.onSurface),
              ),
            ],
            const SizedBox(width: 6),
          ],
          TonalButtonTheme(
            glass: true,
            size: TonalButtonSize.bar,
            child: TonalButtonGroup(
              size: TonalButtonSize.bar,
              children: [
                IconButton(
                  tooltip: '刷新状态（上次：$_syncText）',
                  onPressed: busy ? null : state.refresh,
                  icon: const GlyphIcon(AppGlyphs.refresh),
                ),
                IconButton(
                  tooltip: '打开 OpenWrt 网页（LuCI）',
                  onPressed: state.openWeb,
                  icon: const GlyphIcon(AppGlyphs.openExternal),
                ),
              ],
            ),
          ),
          // FlClash 同款自绘窗口控制：最小化 / 最大化·还原 / 关闭（原生 Windows 风格；Android 无窗口边框，不显示）。
          if (!Platform.isAndroid) ...[
            const SizedBox(width: 10),
            const _WindowControls(),
          ],
        ],
      ),
    );
  }
}

/// 无边框窗口的控制按钮：跟随窗口最大化状态切换图标，关闭即退出应用。
class _WindowControls extends StatefulWidget {
  const _WindowControls();

  @override
  State<_WindowControls> createState() => _WindowControlsState();
}

class _WindowControlsState extends State<_WindowControls> with WindowListener {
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
    final v = await windowManager.isMaximized();
    if (mounted && v != _maximized) {
      setState(() => _maximized = v);
    }
  }

  Future<void> _toggleMaximize() async {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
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
    // 0.9.1.1：标题栏按钮字形跟随当前明暗（浅色主题下用深色字形；原先写死 Brightness.dark，
    // 浅底上的白色图标几乎看不见）。
    final captionBrightness = Theme.of(context).brightness;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        WindowCaptionButton.minimize(
          brightness: captionBrightness,
          onPressed: windowManager.minimize,
        ),
        _maximized
            ? WindowCaptionButton.unmaximize(
                brightness: captionBrightness,
                onPressed: _toggleMaximize,
              )
            : WindowCaptionButton.maximize(
                brightness: captionBrightness,
                onPressed: _toggleMaximize,
              ),
        WindowCaptionButton.close(
          brightness: captionBrightness,
          onPressed: windowManager.close,
        ),
      ],
    );
  }
}
