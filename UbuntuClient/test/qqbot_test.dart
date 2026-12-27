// 项目统一使用 prism_ui；Flutter 3.47+ 将 flutter/material.dart 标为 deprecated，暂保留以复用 Material 对话框/输入组件。
// ignore_for_file: deprecated_member_use
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:ubuntu_soft_router/core/app_state.dart';
import 'package:ubuntu_soft_router/core/config.dart';
import 'package:ubuntu_soft_router/core/ctl_client.dart';
import 'package:ubuntu_soft_router/core/qqbot.dart';
import 'package:ubuntu_soft_router/ui/pages/qqbot_page.dart';

void main() {
  test('parseQqbotText 解析 OK/错误信封与坏响应', () {
    final ok = parseQqbotText('{"schemaVersion":1,"protocol":"qqbot-v1","ok":true,"code":"","msg":"","data":{"a":1},"revision":7}\n');
    expect(ok.ok, isTrue);
    expect(ok.revision, 7);
    expect(ok.data['a'], 1);
    final bad = parseQqbotText('{"schemaVersion":1,"protocol":"qqbot-v1","ok":false,"code":"E_PORT","msg":"端口被占用","data":{},"revision":0}');
    expect(bad.ok, isFalse);
    expect(bad.code, 'E_PORT');
    expect(parseQqbotText('').code, 'E_EMPTY');
    final garbage = parseQqbotText('not json at all');
    expect(garbage.code, 'E_BAD_RESP');
  });

  test('b64urlJson 编码为无填充 base64url 且可还原', () {
    final s = b64urlJson({'instanceId': 'astrbot', 'webuiPort': 6185});
    expect(s.contains('='), isFalse);
    expect(s.contains('+'), isFalse);
    expect(s.contains('/'), isFalse);
    final back = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(s)))) as Map<String, dynamic>;
    expect(back['webuiPort'], 6185);
    expect(back['instanceId'], 'astrbot');
  });

  test('名单输入：支持换行/逗号/顿号/空格/分号，去重，拒绝非数字', () {
    final p = parseQqList('123456789\n987654321, 123456789，55555、666666;777777');
    expect(p.error, isEmpty);
    expect(p.values, ['123456789', '987654321', '55555', '666666', '777777']);
    final blank = parseQqList('  \n ， ');
    expect(blank.error, isEmpty);
    expect(blank.values, isEmpty);
    final bad = parseQqList('123456789\nabc');
    expect(bad.error, contains('abc'));
    final short = parseQqList('123');
    expect(short.error, contains('123'));
  });

  test('plainError 给出通俗文案并保留未知错误的服务端说明', () {
    expect(plainError('E_ONEBOT_UNREACHABLE', 'raw detail'), contains('稍等几秒'));
    expect(plainError('E_NAPCAT_MULTI', 'raw detail'), contains('扫码登录'));
    expect(plainError('E_CUSTOM', '服务器说的一句话'), '服务器说的一句话');
    expect(plainError('E_CUSTOM', ''), contains('稍后再试'));
  });

  test('CtlClient 只读白名单：6 条 qqbot 只读可重试，写命令不重试', () {
    for (final c in ['qqbot-catalog', 'qqbot-status', 'qqbot-backends', 'qqbot-backend-logs', 'qqbot-backups', 'qqbot-diag']) {
      expect(CtlClient.readOnlyCommands.contains(c), isTrue, reason: c);
    }
    expect(CtlClient.isReadOnly('qqbot-status astrbot'), isTrue);
    expect(CtlClient.isReadOnly('qqbot-install eyJpbnN0YW5jZUlkIjoiYXN0cmJvdCJ9'), isFalse);
    expect(CtlClient.isReadOnly('qqbot-backend-control astrbot restart'), isFalse);
    expect(CtlClient.isReadOnly('qqbot-onebot-connect astrbot'), isFalse);
    expect(CtlClient.isReadOnly('qqbot-access-save astrbot eyJhZG1pbnMiOltdfQ'), isFalse);
  });

  testWidgets('QQ 机器人页：未连接时展示提示且不发起 ctl', (tester) async {
    final state = AppState(AppConfig());
    await tester.pumpWidget(MaterialApp(home: QqbotPage(state: state)));
    await tester.pump();
    expect(find.textContaining('QQ 机器人'), findsWidgets);
    expect(find.textContaining('还没连上路由器'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('QQ 登录二维码面板：本地渲染二维码与扫码提示', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: QqLoginQrPanel(data: 'https://txz.qq.com/p?k=demo&f=demo')),
    ));
    await tester.pump();
    expect(find.byType(QrImageView), findsOneWidget);
    expect(tester.widget<QrImageView>(find.byType(QrImageView)).semanticsLabel, 'QQ 登录二维码');
    expect(find.textContaining('手机 QQ 扫一扫'), findsOneWidget);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: QqLoginQrPanel(data: 'https://txz.qq.com/p?k=demo', accepted: true)),
    ));
    await tester.pump();
    expect(find.textContaining('请在手机上确认'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
