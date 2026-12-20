// GrayRouter Desk 入口：加载配置/凭据，进入 FlClash 同款 prism_ui 外壳（液态玻璃 + 深色侧栏）。
// 窗口标题、尺寸、居中与最小尺寸由 windows/runner（Win32）负责，不引入额外原生依赖。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import 'core/app_state.dart';
import 'ui/l10n.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = await AppState.create();
  runApp(GrayRouterApp(state: state));
}

class GrayRouterApp extends StatelessWidget {
  final AppState state;
  const GrayRouterApp({super.key, required this.state});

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
          child: child!,
        );
      },
      home: Shell(state: state),
    );
  }
}
