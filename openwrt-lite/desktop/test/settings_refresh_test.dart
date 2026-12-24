// 0.8.5.1 设置页刷新入口去重（界面装配测试）：
// 设置 → 认证日志 / 诊断信息 / 深澜体检 不再同时出现顶栏「刷新状态」、侧栏底部「刷新状态」、
// 页面头部「刷新」三个刷新按钮——顶栏「刷新」是全局唯一刷新入口（与 Ubuntu Soft Router 客户端 U1 同一约定）；
// 页面头部只保留「复制到剪贴板」；侧栏底部重复的刷新按钮已移除。
// 顶栏刷新完成后由 SettingsPage 监听 AppState.lastSync 变化重新读取当前日志/诊断内容（见 settings_page.dart _onState）。
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grayrouter_desk/core/app_state.dart';
import 'package:grayrouter_desk/core/ui_prefs.dart';
import 'package:grayrouter_desk/main.dart';
import 'package:grayrouter_desk/ui/pages/settings_page.dart';
import 'package:grayrouter_desk/ui/shell.dart';
import 'package:prism_ui/prism_ui.dart';

const MethodChannel _wm = MethodChannel('window_manager');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmpDir;
  setUpAll(() {
    tmpDir = Directory.systemTemp.createTempSync('gr_desk_settings_refresh_');
    UiPrefs.debugFilePath = '${tmpDir.path}${Platform.pathSeparator}ui_prefs.json';
  });

  tearDownAll(() {
    UiPrefs.debugFilePath = null;
    try {
      tmpDir.deleteSync(recursive: true);
    } catch (_) {
      // 临时目录清理失败无妨（系统会回收）
    }
  });

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_wm, (call) async => call.method == 'isMaximized' ? false : null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_wm, null);
  });

  /// 所有带「刷新」字样的 tooltip 按钮（顶栏「刷新状态（上次：…）」、旧侧栏「刷新状态」、旧页头「刷新」）。
  Finder refreshEntries() => find.byWidgetPredicate(
        (w) => w is Tooltip && w.message.contains('刷新'),
      );

  testWidgets('设置 → 认证日志 / 诊断信息 / 深澜体检：只有一个刷新入口（顶栏），页内只留复制，侧栏不重复', (tester) async {
    tester.view.physicalSize = const Size(1240, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = (await tester.runAsync(() => AppState.create()))!;
    addTearDown(() => tester.runAsync(() async => state.dispose()));
    await tester.runAsync(() => state.uiPrefs.resetDefaults());
    state.connecting = true; // 阻止 Shell 首帧真去 SSH 连接（测试不需要网络）

    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: Shell(state: state, initialIndex: 3, initialSettingsTab: 1),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    for (final tab in ['认证日志', '诊断信息', '深澜体检']) {
      await tester.tap(find.text(tab).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(refreshEntries(), findsOneWidget, reason: '$tab 页签应只有一个「刷新」入口（顶栏）');
      expect(
        find.descendant(of: find.byType(SettingsPage), matching: refreshEntries()),
        findsNothing,
        reason: '$tab 页签的设置页头部不再放刷新按钮',
      );
      expect(
        find.descendant(of: find.byType(SettingsPage), matching: find.byTooltip('复制到剪贴板')),
        findsOneWidget,
        reason: '$tab 页签保留复制按钮',
      );
    }

    // 其它页签同样只有一个刷新入口：侧栏底部重复的「刷新状态」按钮已移除
    // （旧侧栏按钮 tooltip 精确为「刷新状态」；顶栏的是「刷新状态（上次：…）」）。
    await tester.tap(find.text('连接与信任').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(refreshEntries(), findsOneWidget);
    expect(find.byTooltip('刷新状态'), findsNothing);

    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump();
  });
}
