// GrayRouter Desk 入口：加载配置/凭据，进入 FlClash 同款 prism_ui 外壳（液态玻璃 + 深色侧栏）。
// 窗口为 FlClash 同款无边框样式（隐藏原生标题栏），最小尺寸由 Win32 runner 设置，
// 标题栏隐藏与窗口控制按钮由 window_manager 0.4.x 提供（顶栏可拖拽/双击最大化）。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'core/app_state.dart';
import 'ui/l10n.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
  final state = await AppState.create();
  runApp(GrayRouterApp(state: state));
}

class GrayRouterApp extends StatelessWidget {
  final AppState state;

  /// 预览/截图入口可覆盖首页（生产恒为 null → Shell）。
  final Widget? child;
  const GrayRouterApp({super.key, required this.state, this.child});

  @override
  Widget build(BuildContext context) {
    return PrismApp(
      title: 'GrayRouter Desk',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: buildGrTheme(Brightness.dark),
      darkTheme: buildGrTheme(Brightness.dark),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: const [
        GrUiLocalizations.delegate,
        DefaultWidgetsLocalizations.delegate,
      ],
      // FlClash 同款 iOS 27 液态玻璃：标题栏按钮、侧栏状态卡、确认框与通知横幅均走 liquid_glass.frag 着色器。
      liquidGlass: LiquidGlassQuality.ultra,
      builder: (context, child) {
        final size = MediaQuery.sizeOf(context);
        return ViewScope(
          size: size,
          isMobile: size.width < 600,
          // FlClash 同款：无边框窗口四周 6px 拖拽缩放热区（窗口管理器官方组件）。
          child: DragToResizeArea(resizeEdgeSize: 6, child: child!),
        );
      },
      home: child ?? Shell(state: state),
    );
  }
}
