// Ubuntu Soft Router 入口：加载配置 → prism_ui（FlClash 同款液态玻璃）外壳。
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'core/app_state.dart';
import 'core/window_state.dart';
import 'ui/l10n.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // F4（B6）：无边框窗口 + 恢复上次窗口几何（失败自退系统标题栏）。
  await initGrWindow();
  final state = await AppState.create();
  // 启动自动连接：config.json 的 autoConnect=true，或联调 USR_AUTOCONNECT=1（且已存用户名）。
  final auto = state.config.autoConnect || Platform.environment['USR_AUTOCONNECT'] == '1';
  if (auto && state.config.user.trim().isNotEmpty) {
    unawaited(state.connect(silent: true));
  }
  final startPage = int.tryParse(Platform.environment['USR_START_PAGE'] ?? '') ?? 0;
  runApp(UsrApp(state: state, initialPage: startPage));
}

class UsrApp extends StatelessWidget {
  final AppState state;
  final int initialPage;
  const UsrApp({super.key, required this.state, this.initialPage = 0});

  @override
  Widget build(BuildContext context) {
    return PrismApp(
      title: 'Ubuntu Soft Router',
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
      // FlClash 同款液态玻璃（高质量折射/模糊着色器）。
      liquidGlass: LiquidGlassQuality.ultra,
      builder: (context, child) {
        final size = MediaQuery.sizeOf(context);
        return ViewScope(
          size: size,
          isMobile: size.width < 600,
          // FlClash 同款：无边框窗口四周 6px 拖拽缩放热区。
          child: DragToResizeArea(resizeEdgeSize: 6, child: child!),
        );
      },
      home: Shell(state: state, initialIndex: initialPage),
    );
  }
}
