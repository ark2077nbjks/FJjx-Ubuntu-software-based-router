// GrayRouter Desk 入口：加载配置/凭据，进入 FlClash 同款 prism_ui 外壳（液态玻璃 + 深色侧栏）。
// 窗口为 FlClash 同款无边框样式（隐藏原生标题栏），最小尺寸由 Win32 runner 设置，
// 标题栏隐藏与窗口控制按钮由 window_manager 0.4.x 提供（顶栏可拖拽/双击最大化）。
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'core/app_state.dart';
import 'core/config.dart';
import 'core/single_instance.dart';
import 'core/ui_prefs.dart';
import 'ui/l10n.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 0.9.1.3 单实例：已有实例在跑则唤醒它的窗口（最小化则还原）并退出，避免重复打开。
  // Android 上 SingleInstance.tryAcquire() 恒放行（true），不受影响。
  final singleInstance = SingleInstance();
  if (!await singleInstance.tryAcquire()) {
    exit(0);
  }
  if (Platform.isAndroid) {
    // Android：没有 %APPDATA%，配置/偏好/凭据一律放应用私有目录（AppConfig.dirPath 会用它）。
    final dir = await getApplicationSupportDirectory();
    AppConfig.dirOverride = dir.path;
    // Android 15+ 默认 edge-to-edge：系统栏透明 + 浅色图标（深色主题），内容由 SafeArea 避开（见 builder）。
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Color(0x00000000),
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Color(0x00000000),
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarDividerColor: Color(0x00000000),
    ));
  } else {
    // FlClash 同款：隐藏原生标题栏，最小化/最大化/关闭由界面自绘（见 ui/shell.dart 的 _WindowControls）。
    await windowManager.ensureInitialized();
    const WindowOptions windowOptions = WindowOptions(
      title: 'GrayRouter Desk',
      titleBarStyle: TitleBarStyle.hidden,
      minimumSize: Size(520, 640),
      center: false,
    );
    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }
  final state = await AppState.create();
  runApp(GrayRouterApp(state: state));
}

class GrayRouterApp extends StatefulWidget {
  final AppState state;

  /// 预览/截图入口可覆盖首页（生产恒为 null → Shell）。
  final Widget? child;
  const GrayRouterApp({super.key, required this.state, this.child});

  @override
  State<GrayRouterApp> createState() => _GrayRouterAppState();
}

class _GrayRouterAppState extends State<GrayRouterApp> {
  /// 0.8.4 起：设置 → 外观的偏好（液态玻璃档位 / 页面切换动画档位）。
  /// 0.8.4.1 默认 = 极致液态玻璃 + 平滑（手机/FlClash 滑动同款水平切页）；改动即时生效并写 ui_prefs.json。
  /// 0.9.1.1 起：主题预设 / 明暗（深色·浅色·跟随系统）/ 纯黑背景（OLED）也在这里，改动即时生效。
  UiPrefs get _prefs => widget.state.uiPrefs;

  @override
  void initState() {
    super.initState();
    _prefs.addListener(_onPrefsChanged);
  }

  @override
  void didUpdateWidget(covariant GrayRouterApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.state, widget.state)) {
      oldWidget.state.uiPrefs.removeListener(_onPrefsChanged);
      _prefs.addListener(_onPrefsChanged);
    }
  }

  @override
  void dispose() {
    _prefs.removeListener(_onPrefsChanged);
    super.dispose();
  }

  void _onPrefsChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final prefs = _prefs;
    final preset = prefs.themePreset;
    final app = PrismApp(
      title: 'GrayRouter Desk',
      debugShowCheckedModeBanner: false,
      // 0.9.1.1：主题/明暗来自 设置 → 外观（默认 = 海峡蓝 + 深色 + 极致玻璃 + 平滑，与 0.9.0.1 观感一致）。
      // theme 传浅色、darkTheme 传深色（纯黑背景 OLED 只作用深色）；themeMode 由偏好决定（跟随系统交给 PrismApp）。
      themeMode: prefs.prismThemeMode,
      theme: buildGrTheme(Brightness.light, preset: preset),
      darkTheme: buildGrTheme(Brightness.dark, preset: preset, pureBlack: prefs.pureBlack),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: const [
        GrUiLocalizations.delegate,
        DefaultWidgetsLocalizations.delegate,
      ],
      // FlClash 同款 iOS 27 液态玻璃：标题栏按钮、侧栏状态卡、确认框与通知横幅均走 liquid_glass.frag 着色器。
      // 0.8.4 起：档位来自 设置 → 外观（off → null 关闭玻璃；standard → 标准；ultra → 极致，默认）。
      liquidGlass: prefs.prismLiquidGlass,
      builder: (context, child) {
        final size = MediaQuery.sizeOf(context);
        Widget content = child!;
        if (!Platform.isAndroid) {
          // FlClash 同款：无边框窗口四周 6px 拖拽缩放热区（窗口管理器官方组件；手机无窗口边框）。
          content = DragToResizeArea(resizeEdgeSize: 6, child: content);
        }
        Widget out = ViewScope(
          size: size,
          isMobile: size.width < 600,
          child: content,
        );
        if (Platform.isAndroid) {
          // Android 15+ 强制 edge-to-edge：整页避开状态栏/手势条，系统栏区域用主题底色填充。
          out = ColoredBox(color: context.colorScheme.surface, child: SafeArea(child: out));
        }
        return out;
      },
      home: widget.child ?? Shell(state: widget.state),
    );
    // 「无」档：把 disableAnimations 注入到 PrismApp 外层（不再只在其 builder 内）。
    // 原因：PrismApp 自带的 ThemeCrossFade 读的是它自身上下文的 MediaQuery（在 builder 之上），
    // 只注入 builder 内挡不住切主题时的快照淡出；同时 prism_ui 内部的动效也一并归零。
    // 恒包一层 MediaQuery（结构不随档位变化，只换 data），切档位不会重建整棵树、不丢当前页签。
    final media = MediaQuery.maybeOf(context) ?? MediaQueryData.fromView(View.of(context));
    return MediaQuery(
      data: prefs.animationsDisabled ? media.copyWith(disableAnimations: true) : media,
      child: app,
    );
  }
}
