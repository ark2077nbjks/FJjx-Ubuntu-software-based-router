// P0 零网络影响改动：设备统计口径唯一 + 侧栏外详情面板宿主。
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:ubuntu_soft_router/core/app_state.dart';
import 'package:ubuntu_soft_router/core/config.dart';
import 'package:ubuntu_soft_router/core/models.dart';
import 'package:ubuntu_soft_router/ui/theme.dart';
import 'package:ubuntu_soft_router/ui/widgets.dart';

void main() {
  test('设备在线/拉黑统计与设备页同源', () {
    final s = AppState(AppConfig());
    s.devices = const [
      DeviceInfo(mac: 'aa:00:00:00:00:01', online: true),
      DeviceInfo(mac: 'aa:00:00:00:00:02', online: true, blocked: true),
      DeviceInfo(mac: 'aa:00:00:00:00:03'),
      DeviceInfo(mac: 'aa:00:00:00:00:04', online: true),
    ];
    expect(s.onlineDeviceCount, 3);
    expect(s.blockedDeviceCount, 1);
    expect(s.devices.length, 4);
    s.dispose();
  });

  test('hostProbe CLIENTS 回退只计有效邻居状态', () {
    expect(hostProbeCommand.contains(r'REACHABLE|DELAY|PROBE'), isTrue);
  });

  testWidgets('SideSheetHost：遮罩只盖内容区，侧栏保持可点，关闭结束等待', (tester) async {
    final theme = buildGrTheme(Brightness.dark);
    var navTaps = 0;
    Future<void>? sheetFuture;
    await tester.pumpWidget(
      PrismApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: theme,
        themeMode: ThemeMode.dark,
        home: Row(
          children: [
            SizedBox(
              width: 120,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => navTaps++,
                child: const Center(child: Text('sidebar-nav')),
              ),
            ),
            Expanded(
              child: SideSheetHost(
                child: Builder(
                  builder: (ctx) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      sheetFuture = showGrDetailSheet(
                        context: ctx,
                        title: '测试详情',
                        builder: (_) => const Text('详情内容'),
                      );
                    },
                    child: const Center(child: Text('open-sheet')),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('open-sheet'));
    await tester.pump();
    expect(find.text('测试详情'), findsOneWidget);
    expect(find.text('详情内容'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(SideSheetHost), matching: find.byType(ModalBarrier)),
      findsOneWidget,
    );
    await tester.tap(find.text('sidebar-nav'));
    await tester.pump();
    expect(navTaps, 1);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    expect(find.text('测试详情'), findsNothing);
    await sheetFuture;
  });
}
