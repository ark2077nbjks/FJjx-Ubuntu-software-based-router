// 0.9.0.1 界面装配测试（不联网：不依赖真路由器，AppState 字段直接赋值）：
//   · 体检页（A/G）：不直出 hint、按 id 映射一句人话、需要处理项置顶、动作按钮跳深澜配置、无 CLI 字眼
//   · 组件页深链（C）：pendingComponentExpand=srun 一次性自动展开深澜配置，再次进入恢复折叠
//   · 设置页深链与折叠（D/F 相关）：pendingSettingsTab=4 落位「软件更新」并清空；原生功能长文默认折叠、可展开/收起
//   · Hero 下一步（B/H）：一行结论 + 唯一按钮；AP 状态下按钮弹出既有「切换到 Router 模式」确认框（取消不联网）
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grayrouter_desk/core/app_state.dart';
import 'package:grayrouter_desk/core/models.dart';
import 'package:grayrouter_desk/core/ui_prefs.dart';
import 'package:grayrouter_desk/main.dart';
import 'package:grayrouter_desk/ui/pages/check_page.dart';
import 'package:grayrouter_desk/ui/pages/components_page.dart';
import 'package:grayrouter_desk/ui/pages/overview_page.dart';
import 'package:grayrouter_desk/ui/pages/settings_page.dart';
import 'package:grayrouter_desk/ui/pages/update_page.dart';

const MethodChannel _wm = MethodChannel('window_manager');

Map<String, dynamic> _routerJson([Map<String, dynamic> over = const {}]) => {
      'base': 'on',
      'camo': 'on',
      'camo_run': 'on',
      'srun': 'on',
      'srun_cfg': 'ok',
      'srun_auto': 'on',
      'watch': 'on',
      'mode': 'router',
      'iface': 'wan',
      'has_ipv4': 'yes',
      'online': 'yes',
      'ver': '1.56.0',
      'verify': 'ok',
      ...over,
    };

RouterState _router([Map<String, dynamic> over = const {}]) => RouterState.fromJson(_routerJson(over));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmpDir;
  setUpAll(() {
    tmpDir = Directory.systemTemp.createTempSync('gr_desk_guide_ui_');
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

  Future<AppState> newState(WidgetTester tester) async {
    final state = (await tester.runAsync(() => AppState.create()))!;
    addTearDown(() => tester.runAsync(() async => state.dispose()));
    await tester.runAsync(() => state.uiPrefs.resetDefaults());
    return state;
  }

  void setSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }


  /// 既有仪表盘 `_RunCard` 固定 176 行高在测试字体下本身就会纵向溢出（0.9.0.1 之前已存在，与本次改动无关）；
  /// 这里只放行这一条已知溢出，若 Hero 自身溢出会出现其它/多条异常，断言会失败。
  void allowExistingRunCardOverflow(WidgetTester tester) {
    final ex = tester.takeException();
    if (ex == null) return;
    expect(
      ex.toString().contains('94 pixels on the bottom'),
      isTrue,
      reason: 'OverviewPage 出现非既有 _RunCard 的异常：$ex',
    );
  }

  testWidgets('体检页：不直出 hint、按 id 给一句人话、需要处理项置顶、按钮跳去填账号（深链）', (tester) async {
    setSize(tester, const Size(1240, 1600));
    final state = await newState(tester);
    state.connected = true;
    state.state = _router({'online': 'no'});
    state.packageVersion = '1.56.0';
    state.check = CheckResult.fromJson({
      'ok': false,
      'ver': '1.56.0',
      'expect': '1.56.0',
      'pass': 1,
      'warn': 1,
      'fail': 1,
      'info': 1,
      'items': [
        {'id': 'mode', 'name': '路由模式', 'status': 'pass', 'text': '当前模式：router', 'hint': '选菜单 1'},
        {'id': 'overlay', 'name': '存储空间', 'status': 'warn', 'text': 'overlay 剩余 12%', 'hint': '选菜单 9 体检'},
        {'id': 'online', 'name': '联网状态', 'status': 'info', 'text': '尚未在线', 'hint': '可在仪表盘点立即认证 --json'},
        {'id': 'srun_account', 'name': '深澜账号', 'status': 'fail', 'text': '缺少学号或密码', 'hint': '选菜单 5 深澜配置'},
      ],
    });
    final nav = <int>[];
    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: CheckPage(state: state, onNavigate: nav.add),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 结论式汇总：srun_account 不足 + online 提示（可登录）→ 2 项需要处理
    expect(find.text('有 2 项需要处理'), findsOneWidget);
    expect(find.text('从下面标出的项开始，逐项处理即可。'), findsOneWidget);
    expect(find.text('通过 1'), findsOneWidget);
    expect(find.text('警告 1'), findsOneWidget);
    expect(find.text('不足 1'), findsOneWidget);
    expect(find.text('提示 1'), findsOneWidget);
    expect(find.text('共 4 项'), findsOneWidget);
    expect(find.text('路由器端 v1.56.0 · 安装包 v1.56.0'), findsOneWidget);

    // 不直出 hint：CLI 字眼一律不出现，旧「修复建议：」前缀不再显示
    expect(find.textContaining('选菜单'), findsNothing);
    expect(find.textContaining('--json'), findsNothing);
    expect(find.textContaining('修复建议'), findsNothing);

    // 映射后的一句人话
    expect(find.text('深澜账号还没填完'), findsOneWidget);
    expect(find.text('还没登录校园网（未认证）'), findsOneWidget);
    expect(find.text('overlay 剩余 12%'), findsOneWidget);
    expect(find.text('当前是 Router 路由模式'), findsOneWidget);

    // 需要处理项置顶：不足 → 警告 → 提示 → 通过
    double top(String name) => tester.getTopLeft(find.text(name).first).dy;
    expect(top('深澜账号') < top('存储空间'), isTrue);
    expect(top('存储空间') < top('联网状态'), isTrue);
    expect(top('联网状态') < top('路由模式'), isTrue);

    // 只给需要的按钮：去填账号 / 立即认证
    expect(find.text('去填账号'), findsOneWidget);
    expect(find.text('立即认证'), findsOneWidget);
    expect(find.text('开启伪装'), findsNothing);
    expect(find.text('重新体检'), findsOneWidget);

    // 点「去填账号」→ 记下深链请求并跳到组件页（索引 1）
    await tester.tap(find.text('去填账号'));
    await tester.pump();
    expect(state.pendingComponentExpand, 'srun');
    expect(nav, [1]);
  });

  testWidgets('体检页空态：未连接 / 基础组件未安装（去仪表盘）/ 暂无结果，均无 CLI 字眼', (tester) async {
    setSize(tester, const Size(1920, 1400));
    final state = await newState(tester);
    final nav = <int>[];

    // 未连接
    state.connected = false;
    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: CheckPage(state: state, onNavigate: nav.add),
    ));
    await tester.pump();
    expect(find.text('尚未连接路由器'), findsOneWidget);

    // 已连接但未装基础组件 → 去仪表盘安装
    state.connected = true;
    state.state = null;
    await tester.pumpWidget(GrayRouterApp(
      key: const ValueKey('check-uninstalled'),
      state: state,
      child: CheckPage(state: state, onNavigate: nav.add),
    ));
    await tester.pump();
    expect(find.text('基础组件未安装'), findsOneWidget);
    await tester.tap(find.text('去仪表盘安装'));
    await tester.pump();
    expect(nav, [0]);

    // 已装组件但暂无体检结果
    state.state = _router();
    state.check = null;
    await tester.pumpWidget(GrayRouterApp(
      key: const ValueKey('check-empty'),
      state: state,
      child: CheckPage(state: state, onNavigate: nav.add),
    ));
    await tester.pump();
    expect(find.text('暂无体检结果'), findsOneWidget);
    expect(find.text('重新体检'), findsOneWidget);
    expect(find.textContaining('check-config'), findsNothing);
    expect(find.textContaining('--json'), findsNothing);
  });

  testWidgets('组件页深链：pendingComponentExpand=srun 一次性自动展开深澜配置，再次进入恢复折叠', (tester) async {
    setSize(tester, const Size(1240, 1600));
    final state = await newState(tester);
    state.connected = true;
    state.state = _router({'srun_cfg': 'no'});
    state.components = [
      ComponentInfo.fromJson({
        'id': 'srun',
        'name': '深澜认证',
        'installed': true,
        'running': false,
        'supported': true,
        'reason': '',
        'need_kb': 2048,
        'desc': '深澜校园网认证组件',
      }),
    ];
    state.pendingComponentExpand = 'srun';

    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: ComponentsPage(state: state, onNavigate: (_) {}),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 自动展开到「深澜账号配置」，一次性请求已被消费
    expect(find.text('深澜账号配置'), findsOneWidget);
    expect(state.pendingComponentExpand, isNull);
    expect(find.text('收起详细配置'), findsOneWidget);

    // 卸载后重新进入（无深链）：恢复默认折叠
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await tester.pumpWidget(GrayRouterApp(
      key: const ValueKey('components-again'),
      state: state,
      child: ComponentsPage(state: state, onNavigate: (_) {}),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('深澜账号配置'), findsNothing);
    expect(find.text('展开详细配置与说明'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('设置页深链：pendingSettingsTab=4 直接落到「软件更新」并清空请求', (tester) async {
    setSize(tester, const Size(1240, 1600));
    final state = await newState(tester);
    state.pendingSettingsTab = 4;

    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: SettingsPage(state: state, onNavigate: (_) {}),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(UpdatePanel), findsOneWidget);
    expect(state.pendingSettingsTab, isNull);
  });

  testWidgets('设置页原生功能长文：默认折叠为摘要，展开显示原文，可收起', (tester) async {
    setSize(tester, const Size(1240, 1600));
    final state = await newState(tester);
    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: SettingsPage(state: state, onNavigate: (_) {}),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 默认折叠：只显示 2–3 行摘要 + 展开按钮，不显示长文原文
    expect(find.textContaining('Wi-Fi、重启、改密码、固件升级等原生功能'), findsOneWidget);
    expect(find.textContaining('================ OpenWrt 原生功能'), findsNothing);
    expect(find.text('展开全部原生功能说明'), findsOneWidget);

    await tester.ensureVisible(find.text('展开全部原生功能说明'));
    await tester.pump();
    await tester.tap(find.text('展开全部原生功能说明'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 展开后显示原文（内容不删）与收起按钮
    expect(find.textContaining('================ OpenWrt 原生功能'), findsOneWidget);
    expect(find.text('收起'), findsOneWidget);
    expect(find.text('展开全部原生功能说明'), findsNothing);

    await tester.ensureVisible(find.text('收起'));
    await tester.pump();
    await tester.tap(find.text('收起'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('================ OpenWrt 原生功能'), findsNothing);
    expect(find.text('展开全部原生功能说明'), findsOneWidget);
  });

  testWidgets('Hero 下一步：正常状态给绿字结论且无动作按钮；桌面宽度不溢出', (tester) async {
    setSize(tester, const Size(1920, 1400));
    final state = await newState(tester);
    state.connected = true;
    state.state = _router();

    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: OverviewPage(state: state, onNavigate: (_) {}),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    allowExistingRunCardOverflow(tester);
    expect(find.text('已认证 · 正常上网'), findsOneWidget);
    expect(find.text('立即认证'), findsNothing);
    expect(find.text('切换 Router'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('Hero 下一步：AP 桥接给「切换 Router」，点击弹既有确认框（取消不联网）；多种状态不溢出', (tester) async {
    setSize(tester, const Size(1920, 1400));
    final state = await newState(tester);
    state.connected = true;
    state.state = _router({'mode': 'ap', 'online': 'no'});

    await tester.pumpWidget(GrayRouterApp(
      state: state,
      child: OverviewPage(state: state, onNavigate: (_) {}),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    allowExistingRunCardOverflow(tester);
    expect(find.text('现在是 AP 桥接，不做校园网认证'), findsOneWidget);

    // 只有 Hero 这一处给了下一步按钮
    // FilledButton.icon 运行期是 FilledButton 的子类，find.byType 精确匹配不到，直接按按钮文案定位。
    final btn = find.text('切换 Router');
    expect(btn, findsOneWidget);

    await tester.tap(btn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 既有确认弹窗（标题 + 取消/确认）；点取消不触发 router on
    expect(find.text('切换到 Router 模式'), findsWidgets);
    expect(find.text('取消'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(state.busy, isFalse);
    expect(state.connected, isTrue);

    // 路由器模式但未装深澜：按钮为「安装深澜组件」，同样不溢出
    state.state = _router({'srun': 'off', 'srun_cfg': 'no', 'online': 'no'});
    await tester.pumpWidget(GrayRouterApp(
      key: const ValueKey('hero-srun-off'),
      state: state,
      child: OverviewPage(state: state, onNavigate: (_) {}),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    allowExistingRunCardOverflow(tester);
    expect(find.text('路由器上还没装深澜组件'), findsOneWidget);
    expect(find.text('安装深澜组件'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
