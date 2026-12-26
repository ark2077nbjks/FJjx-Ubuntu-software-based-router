// 外观（0.8.4 / 0.8.4.1）界面装配层测试：单元测试 core_test.dart 只测 UiPrefs 数据层，
// 这里真的把 GrayRouterApp / 设置页 / Shell 跑起来验证接线：
//   1) GrayRouterApp 把玻璃档位映射到 PrismApp.liquidGlass（off → null / standard / ultra）；
//      动画「无」时向界面注入 disableAnimations（MediaQuery 层），平滑/淡出不注入。
//   2) 设置 → 外观（第 6 段）渲染两个 SegmentedControl；动画档位是 FlClash 同款「无 / 平滑 / 淡出」三档，
//      点击切换后偏好变化、不丢当前「外观」页签、「恢复默认外观」复位到 极致 + 平滑。
//   3) Shell 的页签切换 AnimatedSwitcher 时长随档位变化（平滑 300 / 淡出 220 / 无 0ms），
//      切页时 GrPageMotion 拿到的方向与进出场标记正确（桌面侧栏布局 = 上下滑）。
//   4) GrPageMotion 动效参数：平滑=新旧页同步整幅位移（左右/上下随轴，方向随页签前后），淡出=交叉淡化，无=静止。
//   5) 只有底部导航的窄窗（手机布局）平滑才是左右滑；桌面侧栏布局是上下滑。
//
// 注意：UiPrefs 落盘路径在 setUpAll 里改到临时目录（UiPrefs.debugFilePath），不碰真实
// %APPDATA%\GrayRouterDesk\ui_prefs.json（flutter test 会并行跑 core_test.dart，它用真实文件）。
// window_manager 在测试环境无原生端，用 mock method channel 让 isMaximized 返回 false。
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grayrouter_desk/core/app_state.dart';
import 'package:grayrouter_desk/core/theme_presets.dart';
import 'package:grayrouter_desk/core/ui_prefs.dart';
import 'package:grayrouter_desk/main.dart';
import 'package:grayrouter_desk/ui/page_motion.dart';
import 'package:grayrouter_desk/ui/pages/settings_page.dart';
import 'package:grayrouter_desk/ui/shell.dart';
import 'package:grayrouter_desk/ui/theme.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:window_manager/window_manager.dart' show WindowCaptionButton;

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
  Future<void> setPrefs(
    WidgetTester tester,
    AppState s, {
    GlassMode? glass,
    MotionMode? motion,
    String? themeId,
    ThemeBrightnessMode? brightness,
    bool? pureBlack,
  }) async {
    await tester.runAsync(() async {
      if (glass != null) await s.uiPrefs.setGlass(glass);
      if (motion != null) await s.uiPrefs.setMotion(motion);
      if (themeId != null) await s.uiPrefs.setTheme(themeId);
      if (brightness != null) await s.uiPrefs.setBrightnessMode(brightness);
      if (pureBlack != null) await s.uiPrefs.setPureBlack(pureBlack);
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

  testWidgets('GrayRouterApp：玻璃档位映射到 PrismApp.liquidGlass，动画「无」才注入 disableAnimations', (tester) async {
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
    // 默认 = 极致玻璃 + 平滑切换。
    expect(state.uiPrefs.motion, MotionMode.smooth);
    expect(app().liquidGlass, LiquidGlassQuality.ultra);
    expect(find.text('anim=false'), findsOneWidget);

    await setPrefs(tester, state, glass: GlassMode.off);
    expect(app().liquidGlass, isNull);
    expect(find.text('anim=false'), findsOneWidget);

    await setPrefs(tester, state, glass: GlassMode.standard);
    expect(app().liquidGlass, LiquidGlassQuality.standard);

    await setPrefs(tester, state, glass: GlassMode.ultra);
    expect(app().liquidGlass, LiquidGlassQuality.ultra);

    // 动画「无」：PrismApp.builder 外层注入 disableAnimations=true。
    await setPrefs(tester, state, motion: MotionMode.none);
    expect(find.text('anim=true'), findsOneWidget);

    // 平滑 / 淡出都不注入 disableAnimations（只有页签/面板动效由 GrPageMotion/UiPrefs 自己控制）。
    await setPrefs(tester, state, motion: MotionMode.fade);
    expect(find.text('anim=false'), findsOneWidget);

    await setPrefs(tester, state, motion: MotionMode.smooth);
    expect(find.text('anim=false'), findsOneWidget);
    await settleIo(tester);
  });

  testWidgets('设置 → 外观：「无/平滑/淡出」三档渲染、点击切换不丢当前页签、可恢复默认', (tester) async {
    final state = await newState(tester);
    state.connecting = true; // 阻止 Shell 首帧真去 SSH 连接（测试不需要网络）
    // 故意从设置页默认页签（连接与信任）进入，再点顶部「外观」——这样若切换动效档位导致页面子树
    // 被重建、_tab 掉回 0，下面的 find.text('页面切换动画') 会立刻失败（真机上是可见 bug）。
    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: Shell(state: state, initialIndex: 3, initialSettingsTab: 0),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.text('页面切换动画'), findsNothing);
    await tester.tap(find.text('外观')); // 顶部 6 段里的「外观」页签（此时唯一一处）
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('外观'), findsWidgets); // 顶部段 + 卡片标题
    expect(find.text('页面切换动画'), findsOneWidget);
    expect(find.text('默认'), findsOneWidget); // 状态胶囊：默认
    expect(find.text('已自定义'), findsNothing);
    expect(find.text('恢复默认外观'), findsOneWidget);
    expect(find.textContaining('像手机切换页面一样'), findsOneWidget); // 平滑（默认）说明

    final glassSeg = find.byType(SegmentedControl<GlassMode>);
    final motionSeg = find.byType(SegmentedControl<MotionMode>);
    expect(glassSeg, findsOneWidget);
    expect(motionSeg, findsOneWidget);
    for (final label in ['无', '平滑', '淡出']) {
      expect(find.descendant(of: motionSeg, matching: find.text(label)), findsOneWidget);
    }

    // 玻璃切「标准」：偏好变化 + 胶囊变已自定义 + 说明文字更新。
    await tester.tap(find.descendant(of: glassSeg, matching: find.text('标准')));
    await tester.pump();
    expect(state.uiPrefs.glass, GlassMode.standard);
    expect(find.text('已自定义'), findsOneWidget);
    expect(find.text('默认'), findsNothing);
    expect(find.textContaining('轻量玻璃档'), findsOneWidget);
    expect(tester.widget<PrismApp>(find.byType(PrismApp)).liquidGlass, LiquidGlassQuality.standard);

    // 动画切「无」：偏好变化 + disableAnimations 注入 + 仍停留在「外观」段（页面子树未被重建）。
    await tester.tap(find.descendant(of: motionSeg, matching: find.text('无')));
    await tester.pump();
    expect(state.uiPrefs.motion, MotionMode.none);
    expect(find.textContaining('页签瞬间切换'), findsOneWidget);
    expect(find.text('页面切换动画'), findsOneWidget);
    expect(MediaQuery.disableAnimationsOf(tester.element(find.byType(SettingsPage))), isTrue);

    // 动画切「淡出」：交叉淡化说明出现，disableAnimations 解除，仍停留在「外观」段。
    await tester.tap(find.descendant(of: motionSeg, matching: find.text('淡出')));
    await tester.pump();
    expect(state.uiPrefs.motion, MotionMode.fade);
    expect(find.textContaining('旧页淡出、新页淡入'), findsOneWidget);
    expect(find.text('页面切换动画'), findsOneWidget);
    expect(MediaQuery.disableAnimationsOf(tester.element(find.byType(SettingsPage))), isFalse);

    // 「恢复默认外观」：回极致 + 平滑，胶囊恢复「默认」，说明回到平滑。
    await settleIo(tester); // 先让前面几次点击的异步写盘完成
    await tester.tap(find.text('恢复默认外观'));
    await tester.pump();
    expect(state.uiPrefs.glass, GlassMode.ultra);
    expect(state.uiPrefs.motion, MotionMode.smooth);
    expect(find.text('默认'), findsOneWidget);
    expect(find.text('已自定义'), findsNothing);
    expect(find.textContaining('像手机切换页面一样'), findsOneWidget);
    expect(find.text('页面切换动画'), findsOneWidget);
    expect(MediaQuery.disableAnimationsOf(tester.element(find.byType(SettingsPage))), isFalse);
    await settleIo(tester);
  });

  testWidgets('Shell：页签切换 AnimatedSwitcher 时长随档位变化（平滑 300 / 淡出 220 / 无 0ms）', (tester) async {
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

    // 默认平滑：300ms，线性父曲线（具体缓动由 GrPageMotion 内部按档位应用）。
    expect(pageSwitcher().duration, const Duration(milliseconds: 300));
    expect(pageSwitcher().switchInCurve, Curves.linear);
    expect(pageSwitcher().switchOutCurve, Curves.linear);

    await setPrefs(tester, state, motion: MotionMode.fade);
    expect(pageSwitcher().duration, const Duration(milliseconds: 220));

    await setPrefs(tester, state, motion: MotionMode.none);
    expect(pageSwitcher().duration, Duration.zero);

    await setPrefs(tester, state, motion: MotionMode.smooth);
    expect(pageSwitcher().duration, const Duration(milliseconds: 300));

    // 从设置（3）切到仪表盘（0）：方向应为 -1（新页从左滑入），且新旧两页都进入过渡。
    await tester.tap(find.text('仪表盘'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final motions = tester.widgetList<GrPageMotion>(find.byType(GrPageMotion)).toList();
    expect(motions.length, 2);
    final incoming = motions.singleWhere((m) => m.incoming);
    final outgoing = motions.singleWhere((m) => !m.incoming);
    expect(incoming.mode, MotionMode.smooth);
    expect(incoming.direction, -1);
    expect(outgoing.direction, -1);
    // 桌面宽窗是侧栏布局：平滑 = 上下滑，不是左右滑。
    expect(incoming.axis, Axis.vertical);
    expect(outgoing.axis, Axis.vertical);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(GrPageMotion), findsOneWidget); // 退场页已卸载
    await settleIo(tester);
  });

  testWidgets('GrPageMotion：平滑=整幅同步位移（左右或上下，方向随页签），淡出=交叉淡化，无=静止', (tester) async {
    Future<({double dx, double dy, double opacity})> probe(
      MotionMode mode, {
      required bool incoming,
      required int direction,
      required double v,
      Axis axis = Axis.horizontal,
    }) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: GrPageMotion(
              animation: AlwaysStoppedAnimation<double>(v),
              incoming: incoming,
              mode: mode,
              axis: axis,
              direction: direction,
              child: const SizedBox(width: 400, height: 300),
            ),
          ),
        ),
      );
      final ft = tester.widget<FractionalTranslation>(find.byType(FractionalTranslation));
      final op = tester.widget<Opacity>(find.byType(Opacity));
      return (dx: ft.translation.dx, dy: ft.translation.dy, opacity: op.opacity);
    }

    const eps = 1e-6;

    // 无：进度任意值都静止、不透明（时长 0，实际切换瞬间完成）。
    for (final v in [0.0, 0.5, 1.0]) {
      final a = await probe(MotionMode.none, incoming: true, direction: 1, v: v);
      expect(a.dx, 0);
      expect(a.dy, 0);
      expect(a.opacity, 1);
      final b = await probe(MotionMode.none, incoming: false, direction: -1, v: v, axis: Axis.vertical);
      expect(b.dx, 0);
      expect(b.dy, 0);
      expect(b.opacity, 1);
    }

    // 平滑（底部导航/横向轴）：进场页从右侧屏外（dx=+1）滑到 0；退场页同步从 0 滑到左侧屏外（dx=-1）。
    final inStart = await probe(MotionMode.smooth, incoming: true, direction: 1, v: 0);
    final inMid = await probe(MotionMode.smooth, incoming: true, direction: 1, v: 0.5);
    final inEnd = await probe(MotionMode.smooth, incoming: true, direction: 1, v: 1);
    final outStart = await probe(MotionMode.smooth, incoming: false, direction: 1, v: 1);
    final outMid = await probe(MotionMode.smooth, incoming: false, direction: 1, v: 0.5);
    final outEnd = await probe(MotionMode.smooth, incoming: false, direction: 1, v: 0);
    expect(inStart.dx, closeTo(1, eps));
    expect(inMid.dx, inExclusiveRange(0, 1));
    expect(inEnd.dx, closeTo(0, eps));
    expect(outStart.dx, closeTo(0, eps));
    expect(outEnd.dx, closeTo(-1, eps));
    // 同步两页：outMid.dx == inMid.dx - 1（PageView 式相邻页联动），且都不透明（不做淡入淡出）。
    expect(outMid.dx, closeTo(inMid.dx - 1, eps));
    for (final x in [inStart, inMid, inEnd, outStart, outMid, outEnd]) {
      expect(x.dy, 0);
      expect(x.opacity, 1);
    }
    // 反方向（去往更靠前的页签）：左右镜像。
    final back = await probe(MotionMode.smooth, incoming: true, direction: -1, v: 0.5);
    expect(back.dx, closeTo(-inMid.dx, eps));

    // 平滑（侧栏桌面布局/纵向轴）：同样的位移改走 dy——去往更靠后的页签时新页从下方（dy=+1）上滑进入，
    // 退场页同步向上滑出（dy=-1）；dx 恒为 0。
    final vInStart = await probe(MotionMode.smooth, incoming: true, direction: 1, v: 0, axis: Axis.vertical);
    final vInMid = await probe(MotionMode.smooth, incoming: true, direction: 1, v: 0.5, axis: Axis.vertical);
    final vOutMid = await probe(MotionMode.smooth, incoming: false, direction: 1, v: 0.5, axis: Axis.vertical);
    final vOutEnd = await probe(MotionMode.smooth, incoming: false, direction: 1, v: 0, axis: Axis.vertical);
    expect(vInStart.dy, closeTo(1, eps));
    expect(vInStart.dx, 0);
    expect(vInMid.dy, closeTo(inMid.dx, eps));
    expect(vInMid.dx, 0);
    expect(vOutMid.dy, closeTo(vInMid.dy - 1, eps));
    expect(vOutMid.dx, 0);
    expect(vOutEnd.dy, closeTo(-1, eps));
    // 去往更靠前的页签（direction=-1）：上下镜像。
    final vBack = await probe(MotionMode.smooth, incoming: true, direction: -1, v: 0.5, axis: Axis.vertical);
    expect(vBack.dy, closeTo(-vInMid.dy, eps));

    // 淡出：原位不动，旧页淡出、新页淡入（交叉淡化 0→1 / 1→0）。
    final fInStart = await probe(MotionMode.fade, incoming: true, direction: 1, v: 0);
    final fInMid = await probe(MotionMode.fade, incoming: true, direction: 1, v: 0.5);
    final fInEnd = await probe(MotionMode.fade, incoming: true, direction: 1, v: 1);
    final fOutStart = await probe(MotionMode.fade, incoming: false, direction: 1, v: 1);
    final fOutMid = await probe(MotionMode.fade, incoming: false, direction: 1, v: 0.5);
    final fOutEnd = await probe(MotionMode.fade, incoming: false, direction: 1, v: 0);
    expect(fInStart.opacity, closeTo(0, eps));
    expect(fInMid.opacity, closeTo(0.5, 1e-3));
    expect(fInEnd.opacity, closeTo(1, eps));
    expect(fOutStart.opacity, closeTo(1, eps));
    expect(fOutMid.opacity, closeTo(0.5, 1e-3));
    expect(fOutEnd.opacity, closeTo(0, eps));
    for (final x in [fInStart, fInMid, fInEnd, fOutStart, fOutMid, fOutEnd]) {
      expect(x.dx, 0);
      expect(x.dy, 0);
    }
  });

  testWidgets('Shell：只有底部导航的窄窗才左右滑，桌面侧栏布局为上下滑', (tester) async {
    final state = await newState(tester); // 1240x1400 宽窗（侧栏布局）
    state.connecting = true;
    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: Shell(state: state, initialIndex: 3, initialSettingsTab: 5),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // 桌面宽窗：切到仪表盘（3→0）→ 上下滑（纵向轴，direction=-1）。
    await tester.tap(find.text('仪表盘'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    var motions = tester.widgetList<GrPageMotion>(find.byType(GrPageMotion)).toList();
    expect(motions.length, 2);
    expect(motions.singleWhere((m) => m.incoming).axis, Axis.vertical);
    expect(motions.singleWhere((m) => !m.incoming).axis, Axis.vertical);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(GrPageMotion), findsOneWidget);

    // 缩到手机宽度（<600）：底部液态玻璃 dock 出现 → 此时平滑才是左右滑。
    tester.view.physicalSize = const Size(540, 1200);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final dock = find.byType(NavigationDock);
    expect(dock, findsOneWidget); // 底部 dock 出现（侧栏已隐藏）
    // 点 dock 第 4 项「设置」（0→3）：横向轴，direction=+1。
    await tester.tap(find.descendant(of: dock, matching: find.text('设置')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    motions = tester.widgetList<GrPageMotion>(find.byType(GrPageMotion)).toList();
    expect(motions.length, 2);
    final incoming = motions.singleWhere((m) => m.incoming);
    expect(incoming.mode, MotionMode.smooth);
    expect(incoming.axis, Axis.horizontal);
    expect(incoming.direction, 1);
    expect(motions.singleWhere((m) => !m.incoming).axis, Axis.horizontal);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(GrPageMotion), findsOneWidget);
    await settleIo(tester);
  });

  testWidgets('设置 → 外观（0.9.1.1）：8 套主题预览、点选实时生效、明暗三档 + OLED 开关、恢复默认', (tester) async {
    final state = await newState(tester);
    state.connecting = true;
    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: Shell(state: state, initialIndex: 3, initialSettingsTab: 5),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    PrismApp app() => tester.widget<PrismApp>(find.byType(PrismApp));
    expect(find.text('主题'), findsOneWidget);
    for (final p in kThemePresets) {
      expect(find.byKey(ValueKey('gr-theme-${p.id}')), findsOneWidget, reason: p.id);
      expect(find.text(p.name), findsOneWidget, reason: p.id);
    }
    expect(find.text('当前：海峡蓝 · FlClash 默认主色'), findsOneWidget);
    expect(find.byType(SegmentedControl<ThemeBrightnessMode>), findsOneWidget);
    // 默认：深色 = 海峡蓝（与旧版一致），浅色槽位也预置好同预设的浅色主题。
    final defaultDark = buildGrTheme(Brightness.dark);
    expect(app().themeMode, ThemeMode.dark);
    expect(app().darkTheme!.colorScheme.primary.toARGB32(), defaultDark.colorScheme.primary.toARGB32());
    expect(state.uiPrefs.isDefault, isTrue);

    // 点「暮紫」：偏好变化 + PrismApp 主题立即切换 + 仍停在「外观」段 + 胶囊变已自定义。
    await tester.tap(find.byKey(const ValueKey('gr-theme-dusk_purple')));
    await tester.pump();
    expect(state.uiPrefs.themeId, 'dusk_purple');
    final dusk = buildGrTheme(Brightness.dark, preset: themePresetById('dusk_purple'));
    expect(app().darkTheme!.colorScheme.primary.toARGB32(), dusk.colorScheme.primary.toARGB32());
    expect(app().darkTheme!.colorScheme.primary.toARGB32(), isNot(defaultDark.colorScheme.primary.toARGB32()));
    expect(
      app().theme!.colorScheme.primary.toARGB32(),
      buildGrTheme(Brightness.light, preset: themePresetById('dusk_purple')).colorScheme.primary.toARGB32(),
    );
    expect(find.text('当前：暮紫 · 取色自 Catppuccin Mocha Mauve（MIT）'), findsOneWidget);
    expect(find.text('已自定义'), findsOneWidget);
    expect(find.text('主题'), findsOneWidget);
    expect(find.text('页面切换动画'), findsOneWidget);

    // 纯黑背景（OLED）：只在深色生效（darkTheme.surface 纯黑，light theme 原样）。
    await tester.tap(find.byKey(const ValueKey('gr-oled-switch')));
    await tester.pump();
    expect(state.uiPrefs.pureBlack, isTrue);
    expect(app().darkTheme!.colorScheme.surface.toARGB32(), 0xFF000000);
    expect(
      app().theme!.colorScheme.surface.toARGB32(),
      buildGrTheme(Brightness.light, preset: themePresetById('dusk_purple')).colorScheme.surface.toARGB32(),
    );

    // 明暗 → 浅色：themeMode=light，OLED 开关隐藏（浅色不生效）。
    final brightSeg = find.byType(SegmentedControl<ThemeBrightnessMode>);
    await tester.tap(find.descendant(of: brightSeg, matching: find.text('浅色')));
    await tester.pump();
    expect(state.uiPrefs.brightnessMode, ThemeBrightnessMode.light);
    expect(app().themeMode, ThemeMode.light);
    expect(app().theme!.brightness, Brightness.light);
    expect(find.text('纯黑背景（OLED）'), findsNothing);
    expect(find.textContaining('浅色：整页切换为浅色界面'), findsOneWidget);

    // 明暗 → 跟随系统：themeMode=system，OLED 开关重新出现。
    await tester.tap(find.descendant(of: brightSeg, matching: find.text('跟随系统')));
    await tester.pump();
    expect(state.uiPrefs.brightnessMode, ThemeBrightnessMode.system);
    expect(app().themeMode, ThemeMode.system);
    expect(find.text('纯黑背景（OLED）'), findsOneWidget);

    // 写盘读回：主题/明暗/纯黑都落盘（ui_prefs.json version 3）。
    await settleIo(tester);
    final loaded = (await tester.runAsync(() => UiPrefs.load()))!;
    addTearDown(loaded.dispose);
    expect(loaded.themeId, 'dusk_purple');
    expect(loaded.brightnessMode, ThemeBrightnessMode.system);
    expect(loaded.pureBlack, isTrue);

    // 恢复默认外观：海峡蓝 + 深色 + 非纯黑 + 极致玻璃 + 平滑；PrismApp 回到旧版默认观感。
    await settleIo(tester);
    await tester.ensureVisible(find.text('恢复默认外观'));
    await tester.pump();
    await tester.tap(find.text('恢复默认外观'));
    await tester.pump();
    expect(state.uiPrefs.isDefault, isTrue);
    expect(app().themeMode, ThemeMode.dark);
    expect(app().darkTheme!.colorScheme.primary.toARGB32(), defaultDark.colorScheme.primary.toARGB32());
    expect(app().darkTheme!.colorScheme.surface.toARGB32(), defaultDark.colorScheme.surface.toARGB32());
    expect(find.text('默认'), findsOneWidget);
    expect(find.text('纯黑背景（OLED）'), findsOneWidget);
    await settleIo(tester);
  });

  testWidgets('跟随系统明暗随平台亮度实时生效；动效「无」档把 disableAnimations 注入到 PrismApp 外层', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final state = await newState(tester);
    state.connecting = true;
    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: Shell(state: state, initialIndex: 3, initialSettingsTab: 5),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    ThemeData themeOfSettings() => Theme.of(tester.element(find.byType(SettingsPage)));

    // 跟随系统 + 平台深色 → 界面是海峡蓝深色。
    await setPrefs(tester, state, brightness: ThemeBrightnessMode.system);
    expect(themeOfSettings().brightness, Brightness.dark);

    // 平台切浅色（等同 Windows 应用主题改浅色）：不改偏好，界面主题实时跟到海峡蓝浅色。
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(themeOfSettings().brightness, Brightness.light);
    expect(
      themeOfSettings().colorScheme.primary.toARGB32(),
      buildGrTheme(Brightness.light).colorScheme.primary.toARGB32(),
    );

    // 标题栏最小化/最大化/关闭字形跟随当前明暗（0.9.1.1 修复：原先写死 Brightness.dark，浅底上白色图标几乎看不见）。
    final lightCaptions = tester.widgetList<WindowCaptionButton>(find.byType(WindowCaptionButton)).toList();
    expect(lightCaptions, isNotEmpty);
    expect(lightCaptions.every((b) => b.brightness == Brightness.light), isTrue);

    // 平台切回深色：实时跟回深色。
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(themeOfSettings().brightness, Brightness.dark);
    final darkCaptions = tester.widgetList<WindowCaptionButton>(find.byType(WindowCaptionButton)).toList();
    expect(darkCaptions, isNotEmpty);
    expect(darkCaptions.every((b) => b.brightness == Brightness.dark), isTrue);
    await setPrefs(tester, state, brightness: ThemeBrightnessMode.dark);

    // 动效「无」：disableAnimations 注入在 PrismApp 外层 —— PrismApp 自带的 ThemeCrossFade 读的是它自己
    // 上下文的 MediaQuery（在 builder 之上），所以必须在 PrismApp 外层注入才能让切主题不播快照淡出。
    expect(MediaQuery.disableAnimationsOf(tester.element(find.byType(PrismApp))), isFalse);
    await setPrefs(tester, state, motion: MotionMode.none);
    expect(MediaQuery.disableAnimationsOf(tester.element(find.byType(PrismApp))), isTrue);
    expect(MediaQuery.disableAnimationsOf(tester.element(find.byType(SettingsPage))), isTrue);

    // 「无」档下切主题仍立即生效、不抛异常（仍是同一棵 PrismApp 子树 → 当前页签不丢）。
    await setPrefs(tester, state, themeId: 'aurora_cyan');
    final app = tester.widget<PrismApp>(find.byType(PrismApp));
    final aurora = buildGrTheme(Brightness.dark, preset: themePresetById('aurora_cyan'));
    expect(app.darkTheme!.colorScheme.primary.toARGB32(), aurora.colorScheme.primary.toARGB32());
    expect(themeOfSettings().colorScheme.primary.toARGB32(), aurora.colorScheme.primary.toARGB32());
    expect(find.text('外观'), findsWidgets);
    await settleIo(tester);
  });
}
