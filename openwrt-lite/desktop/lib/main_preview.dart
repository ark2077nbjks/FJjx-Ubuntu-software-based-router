// 预览/截图专用入口（不参与正式发布）：
//   D:\flutter_sdk\bin\flutter.bat build windows --release -t lib/main_preview.dart
// 窗口标题固定为 "GrayRouter Desk Preview"（截图脚本按标题找窗口），
// 环境变量 GR_PREVIEW_TAB 指定设置页页签（0..5，默认 4=软件更新；5=外观）。
// 0.9.1.1 起：GR_PREVIEW_THEME=<主题id>、GR_PREVIEW_BRIGHTNESS=dark|light|system、GR_PREVIEW_PUREBLACK=1
// 可在内存里临时覆盖外观偏好（不写盘）；GR_PREVIEW_INDEX 指定 Shell 起始页签（默认 3=设置）。
// 用于逐主题 / 逐明暗截图走查。
// 截完图后记得重新用默认入口 build 正式版（会覆盖同一个 Release 目录）。
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';

import 'core/app_state.dart';
import 'core/ui_prefs.dart';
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
  // 截图/走查：按环境变量在内存里覆盖外观偏好（只影响本次预览，不写盘）。
  final envTheme = Platform.environment['GR_PREVIEW_THEME'];
  final envBright = Platform.environment['GR_PREVIEW_BRIGHTNESS'];
  final envPure = Platform.environment['GR_PREVIEW_PUREBLACK'];
  if (envTheme != null || envBright != null || envPure != null) {
    final cur = state.uiPrefs;
    var bright = cur.brightnessMode;
    for (final v in ThemeBrightnessMode.values) {
      if (v.name == envBright) bright = v;
    }
    state.uiPrefs = UiPrefs(
      glass: cur.glass,
      motion: cur.motion,
      themeId: envTheme ?? cur.themeId,
      brightnessMode: bright,
      pureBlack: envPure == null ? cur.pureBlack : envPure == '1',
    );
  }
  final tab = int.tryParse(Platform.environment['GR_PREVIEW_TAB'] ?? '') ?? 4;
  final index = int.tryParse(Platform.environment['GR_PREVIEW_INDEX'] ?? '') ?? 3;
  // 截图/走查：自动展开指定组件的「详细配置」（base / camo / srun）。
  final expand = Platform.environment['GR_PREVIEW_EXPAND'];
  if (expand != null && expand.isNotEmpty) state.pendingComponentExpand = expand;
  if (Platform.environment['GR_PREVIEW_CHECK'] == '1') {
    // 截图用：等界面起来后自动点一次「检查更新」（真实访问 GitHub API）。
    Future<void>.delayed(const Duration(seconds: 3), state.deskUpdate.check);
  }
  runApp(app.GrayRouterApp(
    state: state,
    child: Shell(state: state, initialIndex: index, initialSettingsTab: tab),
  ));
}
