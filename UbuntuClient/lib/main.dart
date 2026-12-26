// Ubuntu Soft Router 入口：加载配置 → prism_ui（FlClash 同款液态玻璃）外壳。
import 'dart:async';
import 'dart:io' show File, Platform, exit;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'core/app_state.dart';
import 'core/single_instance.dart';
import 'core/window_state.dart';
import 'ui/l10n.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 单实例：已在运行则唤醒已有窗口并退出，避免重复打开。
  final singleInstance = SingleInstance();
  if (!await singleInstance.tryAcquire()) {
    exit(0);
  }
  // F4（B6）：无边框窗口 + 恢复上次窗口几何（失败自退系统标题栏）。
  await initGrWindow();
  final state = await AppState.create();
  // 启动自动连接：config.json 的 autoConnect=true，或联调 USR_AUTOCONNECT=1（且已存用户名）。
  final auto = (state.config.autoConnect && Platform.environment['USR_NO_AUTOCONNECT'] != '1') ||
      Platform.environment['USR_AUTOCONNECT'] == '1';
  if (auto && state.config.user.trim().isNotEmpty) {
    unawaited(_autoConnect(state));
  }
  final startPage = int.tryParse(Platform.environment['USR_START_PAGE'] ?? '') ?? 0;
  runApp(UsrApp(state: state, initialPage: startPage));
  // 联调钩子：USR_TEST_MIN=1 → 最小化/还原窗口并写 min_probe.txt（验证「最小化暂停采样」，正常使用不触发）。
  if (Platform.environment['USR_TEST_MIN'] == '1') {
    unawaited(_minimizeProbe(state));
  }
}

/// 启动自动连接；失败且不是「指纹待确认 / 设备门禁」→ 自动跑一次轻量发现，把候选列出来。
Future<void> _autoConnect(AppState state) async {
  final ok = await state.connect(silent: true);
  if (ok || state.connected) return;
  if (state.hostKeyPrompt != null || state.deviceGate != null) return;
  if (!state.discoveryRan && !state.discoveryBusy) await state.runLightDiscovery();
}

/// 联调探针：记下 connected / samplingActive / windowHidden 在「最小化前 → 最小化后 → 还原后」的变化。
/// 结果写到进程当前目录 min_probe.txt（只在 USR_TEST_MIN=1 时跑）。
Future<void> _minimizeProbe(AppState state) async {
  final out = StringBuffer();
  void log(String tag) => out.writeln(
      '$tag connected=${state.connected} sampling=${state.samplingActive} hidden=${state.windowHidden}');
  log('boot');
  await Future<void>.delayed(const Duration(seconds: 6));
  log('t6-before-minimize');
  try {
    await windowManager.minimize();
  } catch (_) {}
  await Future<void>.delayed(const Duration(seconds: 2));
  log('minimized+2s');
  try {
    await windowManager.restore();
  } catch (_) {}
  await Future<void>.delayed(const Duration(seconds: 2));
  log('restored+2s');
  try {
    await File('min_probe.txt').writeAsString(out.toString());
  } catch (_) {}
}

ThemeMode _flutterThemeMode(GrThemeMode mode) => switch (mode) {
      GrThemeMode.dark => ThemeMode.dark,
      GrThemeMode.light => ThemeMode.light,
      GrThemeMode.system => ThemeMode.system,
    };

class UsrApp extends StatefulWidget {
  final AppState state;
  final int initialPage;
  const UsrApp({super.key, required this.state, this.initialPage = 0});

  @override
  State<UsrApp> createState() => _UsrAppState();
}

class _UsrAppState extends State<UsrApp> {
  static final ThemeData _lightTheme = buildGrTheme(Brightness.light);
  static final ThemeData _darkTheme = buildGrTheme(Brightness.dark);

  late GrThemeMode _themeMode;

  @override
  void initState() {
    super.initState();
    _themeMode = widget.state.themeMode;
    widget.state.addListener(_onStateChanged);
  }

  @override
  void didUpdateWidget(covariant UsrApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      oldWidget.state.removeListener(_onStateChanged);
      widget.state.addListener(_onStateChanged);
      _themeMode = widget.state.themeMode;
    }
  }

  @override
  void dispose() {
    widget.state.removeListener(_onStateChanged);
    super.dispose();
  }

  /// 只有主题模式变化才重建 PrismApp；采样/刷新等数据通知不牵动根应用。
  void _onStateChanged() {
    final mode = widget.state.themeMode;
    if (mode != _themeMode && mounted) setState(() => _themeMode = mode);
  }

  @override
  Widget build(BuildContext context) {
    return PrismApp(
      title: 'Ubuntu Soft Router',
      debugShowCheckedModeBanner: false,
      themeMode: _flutterThemeMode(_themeMode),
      theme: _lightTheme,
      darkTheme: _darkTheme,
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
      home: Shell(state: widget.state, initialIndex: widget.initialPage),
    );
  }
}
