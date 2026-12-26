// 标题栏主题菜单端到端：真实 UsrApp 外壳（PrismApp + Shell）里打开菜单、切换浅色，
// 验证 AppState 落盘值与界面实际亮度同时改变。
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:ubuntu_soft_router/core/app_state.dart';
import 'package:ubuntu_soft_router/core/config.dart';
import 'package:ubuntu_soft_router/main.dart';
import 'package:ubuntu_soft_router/ui/theme.dart';

/// 连接页会发起本机网络发现（真实 Process/Socket + 超时定时器）；
/// 本测试只验证主题链路，跳过一次发现避免把 I/O 定时器留到测试收尾。
class _NoDiscoveryState extends AppState {
  _NoDiscoveryState() : super(AppConfig());

  @override
  Future<void> runLightDiscovery() async {}
}

void main() {
  testWidgets('标题栏主题菜单：三项可选，切浅色后 AppState 与界面亮度同步变化', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = _NoDiscoveryState();
    addTearDown(state.dispose);

    await tester.pumpWidget(UsrApp(state: state));
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      tester.element(find.text('Ubuntu Soft Router').first).colorScheme.brightness,
      Brightness.dark,
    );
    expect(find.byTooltip('主题外观（当前：深色）'), findsOneWidget);

    await tester.tap(find.byTooltip('主题外观（当前：深色）'));
    // 外壳里有持续运行的活动指示，改用固定时长推进弹层动画，避免 pumpAndSettle 等待无限动画。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    expect(find.text('深色'), findsWidgets);
    expect(find.text('浅色'), findsOneWidget);
    expect(find.text('跟随系统'), findsOneWidget);

    await tester.tap(find.text('浅色'));
    await tester.pump();
    // prism_ui 的选择回调在弹层回弹动画落地后执行；分帧推进直到状态切换（上限 2s）。
    for (var i = 0; i < 20 && state.themeMode != GrThemeMode.light; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 200));

    expect(state.themeMode, GrThemeMode.light);
    expect(state.config.themeMode, 'light');
    expect(
      tester.element(find.text('Ubuntu Soft Router').first).colorScheme.brightness,
      Brightness.light,
    );
    expect(find.byTooltip('主题外观（当前：浅色）'), findsOneWidget);
  });
}
