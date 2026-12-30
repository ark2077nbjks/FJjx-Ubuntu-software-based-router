// Docker 页交互测试（无真机 I/O：AppState 的 Docker 方法用固定数据/记录动作替代）。
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:ubuntu_soft_router/core/app_state.dart';
import 'package:ubuntu_soft_router/core/config.dart';
import 'package:ubuntu_soft_router/core/docker.dart';
import 'package:ubuntu_soft_router/ui/l10n.dart';
import 'package:ubuntu_soft_router/ui/pages/docker_page.dart';
import 'package:ubuntu_soft_router/ui/shell.dart';
import 'package:ubuntu_soft_router/ui/theme.dart';
import 'package:ubuntu_soft_router/ui/widgets.dart';

class _TestDockerState extends AppState {
  _TestDockerState() : super(AppConfig());

  final actions = <String>[];
  int refreshCalls = 0;
  final removedContainers = <String>[];
  final removedImages = <String>[];
  DockerCreateSpec? created;
  String? pulled;
  int rechecked = 0;
  int logCalls = 0;
  String? logName;
  int? logLinesRequested;
  DockerApiResult logsResult = DockerApiResult.success({
    'text': '2026-12-26T12:00:00Z napcat ready\n2026-12-26T12:00:01Z hello from test',
    'truncated': false,
  });
  DockerApiResult actionResult = DockerApiResult.success();

  @override
  Future<void> refreshDocker({bool quiet = false}) async {
    refreshCalls++;
  }

  @override
  Future<void> recheckDockerCaps() async {
    rechecked++;
  }

  @override
  Future<DockerApiResult> dockerLogs(String name, {int lines = 200}) async {
    logCalls++;
    logName = name;
    logLinesRequested = lines;
    return logsResult;
  }

  @override
  Future<DockerApiResult> dockerAction(String name, String action) async {
    actions.add('$name:$action');
    return actionResult;
  }

  @override
  Future<DockerApiResult> dockerRemove(String name) async {
    removedContainers.add(name);
    return DockerApiResult.success();
  }

  @override
  Future<DockerApiResult> dockerImageRemove(String ref) async {
    removedImages.add(ref);
    return DockerApiResult.success();
  }

  @override
  Future<DockerApiResult> dockerCreate(DockerCreateSpec spec) async {
    created = spec;
    return DockerApiResult.success();
  }

  @override
  Future<DockerApiResult> dockerPull(String image) async {
    pulled = image;
    return DockerApiResult.success();
  }
}

DockerOverview _overview() => DockerOverview.fromData({
      'containers': [
        {
          'name': 'napcat',
          'image': 'mlikiowa/napcat-docker:latest',
          'state': 'running',
          'status': 'Up 3 hours',
          'running': true,
          'restartPolicy': 'unless-stopped',
          'networkMode': 'bridge',
          'ports': ['127.0.0.1:6099->6099/tcp'],
          'mounts': [
            {'type': 'bind', 'source': '/home/zy-star/napcat/config', 'destination': '/app/napcat/config', 'rw': true},
          ],
          'managed': false,
        },
        {
          'name': 'dozzle',
          'image': 'amir20/dozzle:v11.5.0',
          'state': 'running',
          'status': 'Up 2 days',
          'running': true,
          'restartPolicy': 'always',
          'networkMode': 'bridge',
          'ports': ['127.0.0.1:8090->8080/tcp'],
          'mounts': [],
          'managed': false,
        },
        {
          'name': 'modest_varahamihira',
          'image': 'hello-world:latest',
          'state': 'exited',
          'status': 'Exited (0) 2 days ago',
          'running': false,
          'restartPolicy': 'no',
          'networkMode': 'bridge',
          'ports': [],
          'mounts': [],
          'managed': true,
        },
      ],
      'images': [
        {'repository': 'mlikiowa/napcat-docker', 'tag': 'latest', 'id': 'sha256:abc123', 'size': '1.2GB'},
        {'repository': 'amir20/dozzle', 'tag': 'v11.5.0', 'id': 'sha256:def456', 'size': '45MB'},
        {'repository': 'hello-world', 'tag': 'latest', 'id': 'sha256:eee789', 'size': '10kB'},
      ],
      'disk': [
        {'type': 'Images', 'totalCount': '3', 'active': '2', 'size': '1.3GB', 'reclaimable': '10kB'},
        {'type': 'Containers', 'totalCount': '3', 'active': '2', 'size': '12MB', 'reclaimable': '0B'},
        {'type': 'Local Volumes', 'totalCount': '1', 'active': '0', 'size': '8MB', 'reclaimable': '8MB'},
        {'type': 'Build Cache', 'totalCount': '0', 'active': '0', 'size': '0B', 'reclaimable': '0B'},
      ],
      'truncated': false,
    });

Future<void> _pumpPage(WidgetTester tester, _TestDockerState state) async {
  tester.view.physicalSize = const Size(1280, 1700);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final theme = buildGrTheme(Brightness.dark);
  await tester.pumpWidget(PrismApp(
    debugShowCheckedModeBanner: false,
    theme: theme,
    darkTheme: theme,
    themeMode: ThemeMode.dark,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
    localizationsDelegates: const [
      GrUiLocalizations.delegate,
      DefaultWidgetsLocalizations.delegate,
    ],
    home: SideSheetHost(child: DockerPage(state: state)),
  ));
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _pumpFrames(WidgetTester tester, [int ms = 550]) async {
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
}

/// 测试结束前卸载页面，取消 15 秒轮询定时器。
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  test('导航索引：Docker 在测速之后（6），连接保持默认页索引 7', () {
    expect(kNavItems.length, 8);
    expect(kNavItems[5].label, '测速');
    expect(kNavItems[6].label, 'Docker');
    expect(kNavItems[7].label, '连接');
    expect(kNavItems[6].desc, contains('不重启 dockerd'));
  });

  testWidgets('Docker 页：展示只读 overview，日志侧栏与停止二次确认', (tester) async {
    final state = _TestDockerState()
      ..connected = true
      ..dockerLoaded = true
      ..dockerOverview = _overview()
      ..dockerSync = DateTime(2026, 12, 26, 12);
    addTearDown(state.dispose);

    await _pumpPage(tester, state);

    expect(find.text('Docker 存储占用'), findsOneWidget);
    expect(find.text('napcat'), findsOneWidget);
    expect(find.text('dozzle'), findsOneWidget);
    expect(find.text('modest_varahamihira'), findsOneWidget);
    expect(find.text('mlikiowa/napcat-docker:latest'), findsWidgets);
    expect(find.text('运行中'), findsNWidgets(2));
    expect(find.text('已停止'), findsOneWidget);
    expect(find.text('受管'), findsOneWidget);
    expect(find.text('1.3GB'), findsOneWidget);
    expect(find.textContaining('1.2GB'), findsOneWidget);
    expect(find.text('3 个'), findsNWidgets(2));

    // 日志侧栏：初始 200 行、切换 500 行会重新请求。
    await tester.tap(find.text('日志').first);
    await _pumpFrames(tester);
    expect(state.logCalls, 1);
    expect(state.logName, 'napcat');
    expect(state.logLinesRequested, 200);
    expect(find.text('日志 · napcat'), findsOneWidget);
    expect(find.byType(MonoBox), findsOneWidget);
    expect(find.text('只读：docker logs --tail 200 --timestamps；已去掉 ANSI/NUL，超出 32KiB 只保留末尾。'), findsOneWidget);

    await tester.tap(find.text('500 行'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(state.logCalls, 2);
    expect(state.logLinesRequested, 500);

    await tester.tap(find.byTooltip('关闭'));
    await _pumpFrames(tester);
    expect(find.text('日志 · napcat'), findsNothing);

    // 停止：先取消（不触发动作），再确认。
    await tester.tap(find.text('停止').first);
    await _pumpFrames(tester);
    expect(find.text('停止容器 napcat？'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('取消')));
    await _pumpFrames(tester);
    expect(state.actions, isEmpty);

    await tester.tap(find.text('停止').first);
    await _pumpFrames(tester);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('停止')));
    await _pumpFrames(tester);
    expect(state.actions, ['napcat:stop']);
    expect(find.text('停止容器 napcat？'), findsNothing);

    // 删除已停止容器：运行中的删除按钮禁用，已停止的可点并需确认。
    await tester.tap(find.byTooltip('删除已停止的容器（保留挂载与镜像）').first);
    await _pumpFrames(tester);
    expect(find.text('删除容器 modest_varahamihira？'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('删除')));
    await _pumpFrames(tester);
    expect(state.removedContainers, ['modest_varahamihira']);

    // 删除镜像：确认后传 removeRef（repo:tag）。
    await tester.tap(find.byTooltip('删除指定镜像（被使用的镜像会被拒绝）').first);
    await _pumpFrames(tester);
    expect(find.text('删除镜像 mlikiowa/napcat-docker:latest？'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('删除')));
    await _pumpFrames(tester);
    expect(state.removedImages, ['mlikiowa/napcat-docker:latest']);

    await _unmount(tester);
  });

  testWidgets('Docker 页：新建容器表单校验与拉取镜像对话框', (tester) async {
    final state = _TestDockerState()
      ..connected = true
      ..dockerLoaded = true
      ..dockerOverview = _overview()
      ..dockerSync = DateTime(2026, 12, 26, 12);
    addTearDown(state.dispose);

    await _pumpPage(tester, state);

    await tester.tap(find.text('新建容器'));
    await _pumpFrames(tester);
    expect(find.byType(AlertDialog), findsOneWidget);

    // 空表单提交 → 客户端校验错误，不关闭对话框。
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('创建')));
    await _pumpFrames(tester, 50);
    expect(find.text('请填写容器名'), findsOneWidget);
    expect(state.created, isNull);

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(5));
    await tester.enterText(fields.at(0), 'gr-test');
    await tester.enterText(fields.at(1), 'busybox:latest');
    await tester.enterText(fields.at(2), '18080:80/tcp');
    await tester.enterText(fields.at(3), 'TZ=Asia/Shanghai');
    await tester.enterText(fields.at(4), '/home/zy-star/stacks/gr-test/data:/data');
    await tester.pump();

    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('创建')));
    await _pumpFrames(tester);
    expect(find.byType(AlertDialog), findsNothing);
    final spec = state.created;
    expect(spec, isNotNull);
    expect(spec!.name, 'gr-test');
    expect(spec.image, 'busybox:latest');
    expect(spec.restart, 'unless-stopped');
    expect(spec.network, 'bridge');
    expect(spec.ports, ['18080:80/tcp']);
    expect(spec.env, ['TZ=Asia/Shanghai']);
    expect(spec.volumes, ['/home/zy-star/stacks/gr-test/data:/data']);
    expect(spec.start, isTrue);

    // 载荷超过 4096 字节：客户端拦住，不关闭对话框、不调用 dockerCreate。
    await tester.tap(find.text('新建容器'));
    await _pumpFrames(tester);
    final bigFields = find.byType(TextField);
    await tester.enterText(bigFields.at(0), 'gr-big');
    await tester.enterText(bigFields.at(1), 'busybox:latest');
    await tester.enterText(bigFields.at(3), List.generate(30, (i) => 'KEY$i=${'x' * 400}').join('\n'));
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('创建')));
    await _pumpFrames(tester, 50);
    expect(find.textContaining('新建配置超过 4096 字节'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(state.created!.name, 'gr-test');
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('取消')));
    await _pumpFrames(tester);

    // 拉取镜像：合法镜像名关闭对话框并调用 dockerPull。
    await tester.tap(find.text('拉取镜像'));
    await _pumpFrames(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'alpine:latest');
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('拉取')));
    await _pumpFrames(tester);
    expect(state.pulled, 'alpine:latest');
    expect(find.byType(AlertDialog), findsNothing);

    await _unmount(tester);
  });

  testWidgets('Docker 页：窗口隐藏时暂停 15 秒轮询，恢复可见后继续', (tester) async {
    final state = _TestDockerState()
      ..connected = true
      ..dockerLoaded = true
      ..dockerOverview = _overview()
      ..dockerSync = DateTime(2026, 12, 30, 11);
    addTearDown(state.dispose);

    await _pumpPage(tester, state);
    expect(state.refreshCalls, 1); // 进入页面先拉一次。

    state.setWindowHidden(true);
    await tester.pump(const Duration(seconds: 16));
    expect(state.refreshCalls, 1);

    state.setWindowHidden(false);
    await tester.pump(const Duration(seconds: 16));
    expect(state.refreshCalls, 2);

    await _unmount(tester);
  });

  testWidgets('Docker 页：旧脚本包显示升级提示，可重新检查 ctl 能力', (tester) async {
    final state = _TestDockerState()
      ..connected = true
      ..dockerLoaded = true
      ..dockerUnsupported = true;
    addTearDown(state.dispose);

    await _pumpPage(tester, state);
    expect(find.textContaining('当前软路由脚本包还没有 Docker 管理'), findsOneWidget);
    expect(find.text('重新检查'), findsOneWidget);

    await tester.tap(find.text('重新检查'));
    await tester.pump();
    expect(state.rechecked, 1);

    await _unmount(tester);
  });
}
