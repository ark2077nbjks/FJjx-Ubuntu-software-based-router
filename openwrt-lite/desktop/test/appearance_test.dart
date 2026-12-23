// 外观（0.8.4）界面装配层测试：单元测试 core_test.dart 只测 UiPrefs 数据层，
// 这里真的把 GrayRouterApp / 设置页 / Shell 跑起来验证接线：
//   1) GrayRouterApp 把玻璃档位映射到 PrismApp.liquidGlass（off → null / standard / ultra）；
//      动画「关闭」时向界面注入 disableAnimations（MediaQuery 层）。
//   2) 设置 → 外观（第 6 段）渲染两个 SegmentedControl，点击切换后偏好变化、状态胶囊
//      从「默认」变「已自定义」、「恢复默认外观」复位。
//   3) Shell 的页签切换 AnimatedSwitcher 时长随档位变化（200 → 320 → 0ms）。
//
// 注意：UiPrefs 落盘路径在 setUpAll 里改到临时目录（UiPrefs.debugFilePath），不碰真实
// %APPDATA%\GrayRouterDesk\ui_prefs.json（flutter test 会并行跑 core_test.dart，它用真实文件）。
// window_manager 在测试环境无原生端，用 mock method channel 让 isMaximized 返回 false。
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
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

  // 隔离：本文件把 UiPrefs 落盘路径改到进程临时目录（debugFilePath），不碰真实
  // %APPDATA%\GrayRouterDesk\ui_prefs.json —— flutter test 会并行跑 core_test.dart，
  // 那边用真实文件做读回断言，共用会互相干扰。
  late Directory tmpDir;
  setUpAll(() {
    tmpDir = Directory.systemTemp.createTempSync('gr_desk_appearance_');
    UiPrefs.debugFilePath = '${tmpDir.path}${Platform.pathSeparator}ui_prefs.json';
  });

  tearDownAll(() {
    UiPrefs.debugFilePath = null;
    try {
      tmpDir.deleteSync(recursive: true);
    } catch (_) {
      // 极端情况下还有个异步 save 没释放句柄：留给系统清临时目录也无妨
    }
  });

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_wm, (call) async => call.method == 'isMaximized' ? false : null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_wm, null);
  });

  /// 建一个真实 AppState（读本机 config.json / ui_prefs.json），测试结束自动释放。
  Future<AppState> newState(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1240, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s = (await tester.runAsync(() => AppState.create()))!;
    addTearDown(() => tester.runAsync(() async => s.dispose()));
    // 统一从默认档位开始（不依赖本机是否残留 ui_prefs.json）。
    await tester.runAsync(() => s.uiPrefs.resetDefaults());
    return s;
  }

  /// 设置偏好并等真实写盘完成（FakeAsync 里要用 runAsync 跑真实 IO）。
  Future<void> setPrefs(WidgetTester tester, AppState s, {GlassMode? glass, MotionMode? motion}) async {
    await tester.runAsync(() async {
      if (glass != null) await s.uiPrefs.setGlass(glass);
      if (motion != null) await s.uiPrefs.setMotion(motion);
    });
    await tester.pump();
  }

  /// 让真实文件写入落地并冲刷其完成回调（先起 pump，再给真实 IO 时间，再 pump 冲微任务）。
  Future<void> settleIo(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump();
  }

  testWidgets('GrayRouterApp：玻璃档位映射到 PrismApp.liquidGlass，动画关闭注入 disableAnimations', (tester) async {
    final state = await newState(tester);
    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: Builder(
        builder: (ctx) => Text(
          'anim=${MediaQuery.disableAnimationsOf(ctx)}',
          textDirection: TextDirection.ltr,
        ),
      ),
    ));
    await tester.pump();

    PrismApp app() => tester.widget<PrismApp>(find.byType(PrismApp));
    // 默认 = 极致玻璃 + 标准动画（与 0.8.3.1 观感一致）。
    expect(app().liquidGlass, LiquidGlassQuality.ultra);
    expect(find.text('anim=false'), findsOneWidget);

    await setPrefs(tester, state, glass: GlassMode.off);
    expect(app().liquidGlass, isNull);
    expect(find.text('anim=false'), findsOneWidget);

    await setPrefs(tester, state, glass: GlassMode.standard);
    expect(app().liquidGlass, LiquidGlassQuality.standard);

    await setPrefs(tester, state, glass: GlassMode.ultra);
    expect(app().liquidGlass, LiquidGlassQuality.ultra);

    // 动画关闭：PrismApp.builder 外层注入 disableAnimations=true。
    await setPrefs(tester, state, motion: MotionMode.off);
    expect(find.text('anim=true'), findsOneWidget);

    await setPrefs(tester, state, motion: MotionMode.soft);
    expect(find.text('anim=false'), findsOneWidget);
    await settleIo(tester);
  });

  testWidgets('设置 → 外观：两个档位控件渲染、点击切换即时生效、可恢复默认', (tester) async {
    final state = await newState(tester);
    state.connecting = true; // 阻止 Shell 首帧真去 SSH 连接（测试不需要网络）
    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: Shell(state: state, initialIndex: 3, initialSettingsTab: 5),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.text('外观'), findsWidgets); // 顶部段 + 卡片标题
    expect(find.text('液态玻璃'), findsOneWidget);
    expect(find.text('页面切换动画'), findsOneWidget);
    expect(find.text('默认'), findsOneWidget); // 状态胶囊：默认
    expect(find.text('已自定义'), findsNothing);
    expect(find.text('恢复默认外观'), findsOneWidget);

    final glassSeg = find.byType(SegmentedControl<GlassMode>);
    final motionSeg = find.byType(SegmentedControl<MotionMode>);
    expect(glassSeg, findsOneWidget);
    expect(motionSeg, findsOneWidget);

    // 玻璃切「标准」：偏好变化 + 胶囊变已自定义 + 说明文字更新。
    await tester.tap(find.descendant(of: glassSeg, matching: find.text('标准')));
    await tester.pump();
    expect(state.uiPrefs.glass, GlassMode.standard);
    expect(find.text('已自定义'), findsOneWidget);
    expect(find.text('默认'), findsNothing);
    expect(find.textContaining('轻量玻璃档'), findsOneWidget);
    expect(tester.widget<PrismApp>(find.byType(PrismApp)).liquidGlass, LiquidGlassQuality.standard);

    // 动画切「关闭」：偏好变化 + disableAnimations 注入到设置页上下文。
    await tester.tap(find.descendant(of: motionSeg, matching: find.text('关闭')));
    await tester.pump();
    expect(state.uiPrefs.motion, MotionMode.off);
    expect(find.textContaining('页签瞬间切换'), findsOneWidget);
    final settingsCtx = tester.element(find.byType(SettingsPage));
    expect(MediaQuery.disableAnimationsOf(settingsCtx), isTrue);

    // 「恢复默认外观」：回极致 + 标准，胶囊恢复「默认」，注入解除。
    await settleIo(tester); // 先让前面两次点击的异步写盘完成
    await tester.tap(find.text('恢复默认外观'));
    await tester.pump();
    expect(state.uiPrefs.glass, GlassMode.ultra);
    expect(state.uiPrefs.motion, MotionMode.standard);
    expect(find.text('默认'), findsOneWidget);
    expect(find.text('已自定义'), findsNothing);
    expect(MediaQuery.disableAnimationsOf(tester.element(find.byType(SettingsPage))), isFalse);
    await settleIo(tester);
  });

  testWidgets('Shell：页签切换 AnimatedSwitcher 时长随档位变化（200 → 320 → 0ms）', (tester) async {
    final state = await newState(tester);
    state.connecting = true;
    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: Shell(state: state, initialIndex: 3, initialSettingsTab: 5),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // 找外壳页签切换用的 AnimatedSwitcher（child 是 KeyedSubtree(ValueKey<int>(_index))）。
    AnimatedSwitcher pageSwitcher() => tester.widget<AnimatedSwitcher>(
          find.byWidgetPredicate((w) =>
              w is AnimatedSwitcher &&
              w.child is KeyedSubtree &&
              (w.child as KeyedSubtree).key == const ValueKey<int>(3)),
        );

    expect(pageSwitcher().duration, const Duration(milliseconds: 200));

    await setPrefs(tester, state, motion: MotionMode.soft);
    expect(pageSwitcher().duration, const Duration(milliseconds: 320));

    await setPrefs(tester, state, motion: MotionMode.subtle);
    expect(pageSwitcher().duration, const Duration(milliseconds: 100));

    await setPrefs(tester, state, motion: MotionMode.off);
    expect(pageSwitcher().duration, Duration.zero);

    await setPrefs(tester, state, motion: MotionMode.standard);
    expect(pageSwitcher().duration, const Duration(milliseconds: 200));
    await settleIo(tester);
  });
}
