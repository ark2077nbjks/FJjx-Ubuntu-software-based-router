// 标题栏外观面板端到端：真实 UsrApp 外壳（PrismApp + Shell）里打开面板、切主题与浅色，
// 验证 AppState 落盘值与界面实际亮度/主色同时改变。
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
  testWidgets('外观面板：6 套主题 + 三模式，切松石青/浅色后状态与界面同步', (tester) async {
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
    expect(find.byTooltip('主题外观（当前：深海蓝·深色）'), findsOneWidget);

    await tester.tap(find.byTooltip('主题外观（当前：深海蓝·深色）'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('外观'), findsOneWidget);
    for (final preset in GrThemePreset.values) {
      expect(find.text(preset.label), findsWidgets);
    }
    expect(find.text('显示模式'), findsOneWidget);
    expect(find.text('深色'), findsOneWidget);
    expect(find.text('浅色'), findsOneWidget);
    expect(find.text('跟随系统'), findsOneWidget);

    await tester.tap(find.text('松石青'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(state.themePreset, GrThemePreset.turquoise);
    expect(state.config.themePreset, 'turquoise');

    await tester.tap(find.text('浅色'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(state.themeMode, GrThemeMode.light);
    expect(state.config.themeMode, 'light');

    for (var i = 0; i < 20 && state.themeMode != GrThemeMode.light; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      tester.element(find.text('Ubuntu Soft Router').first).colorScheme.brightness,
      Brightness.light,
    );
    expect(
      tester.element(find.text('Ubuntu Soft Router').first).colorScheme.primary,
      grPaletteFor(GrThemePreset.turquoise, Brightness.light).primary,
    );

    await tester.tap(find.text('完成'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('主题外观（当前：松石青·浅色）'), findsOneWidget);
  });
}
