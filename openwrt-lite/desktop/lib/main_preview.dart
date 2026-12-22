// 预览/截图专用入口（不参与正式发布）：
//   D:\flutter_sdk\bin\flutter.bat build windows --release -t lib/main_preview.dart
// 窗口标题固定为 "GrayRouter Desk Preview"（截图脚本按标题找窗口），
// 环境变量 GR_PREVIEW_TAB 指定设置页页签（0..5，默认 4=软件更新；5=外观）。
// 截完图后记得重新用默认入口 build 正式版（会覆盖同一个 Release 目录）。
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';

import 'core/app_state.dart';
import 'main.dart' as app;
import 'ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();
  const WindowOptions windowOptions = WindowOptions(
    title: 'GrayRouter Desk Preview',
    titleBarStyle: TitleBarStyle.hidden,
    size: Size(1240, 800),
    minimumSize: Size(520, 640),
    center: true,
  );
  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();
  });
  final state = await AppState.create();
  final tab = int.tryParse(Platform.environment['GR_PREVIEW_TAB'] ?? '') ?? 4;
  if (Platform.environment['GR_PREVIEW_CHECK'] == '1') {
    // 截图用：等界面起来后自动点一次「检查更新」（真实访问 GitHub API）。
    Future<void>.delayed(const Duration(seconds: 3), state.deskUpdate.check);
  }
  runApp(app.GrayRouterApp(
    state: state,
    child: Shell(state: state, initialIndex: 3, initialSettingsTab: tab),
  ));
}
