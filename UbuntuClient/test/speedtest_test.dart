import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ubuntu_soft_router/core/speedtest.dart';

void main() {
  test('parseSpeedTargets 能解析随包 targets.json，坏 JSON 返回空', () {
    final raw = File('../Ubuntuflie/components/speedtest/targets.json')
        .readAsStringSync();
    final list = parseSpeedTargets(raw);
    expect(list.length, greaterThanOrEqualTo(10));
    final kinds = list.map((e) => e.kind).toSet();
    expect(kinds, containsAll(['speed', 'web', 'game']));
    final tuna = list.firstWhere((e) => e.id == 'speed-tuna');
    expect(tuna.name, '清华 TUNA');
    expect(tuna.params['download_url'], startsWith('https://'));
    final cf = list.firstWhere((e) => e.id == 'speed-cloudflare');
    expect(cf.params['upload_url'], isNotNull);
    final cs2 = list.firstWhere((e) => e.id == 'game-cs2-pw');
    expect(cs2.params['host'], isNotEmpty);

    expect(parseSpeedTargets('not json'), isEmpty);
    expect(parseSpeedTargets('{"targets":[{"id":"x","kind":"bad"}]}'), isEmpty);
    expect(parseSpeedTargets('{"targets":[{"kind":"web"}]}'), isEmpty);
  });

  test('encodeSpeedSpec 生成 j:<base64url(JSON)> 且可原样解回', () {
    final target = {
      'kind': 'web',
      'name': '自定义站点',
      'params': {'url': 'https://example.com/a?b=1&c=2'},
    };
    final spec = encodeSpeedSpec(target);
    expect(spec, startsWith('j:'));
    expect(spec.contains(' '), isFalse);
    final body = spec.substring(2);
    final decoded = utf8.decode(base64Url.decode(base64Url.normalize(body)));
    expect(jsonDecode(decoded), target);
    // 与 ctl / cli 的字符集约束兼容：只含 base64url 字符与 '='
    expect(RegExp(r'^j:[A-Za-z0-9_=-]{4,4000}$').hasMatch(spec), isTrue);
  });

  test('SpeedJob.parse 解析 running / done / error 任务快照', () {
    final running = SpeedJob.parse(
      jsonEncode({
        'schema': 1,
        'job': 'j0a1b2c3d',
        'kind': 'speed',
        'name': '清华 TUNA',
        'status': 'running',
        'phase': 'download',
        'error': '',
        'error_text': '',
        'duration_ms': 0,
        'target': {'kind': 'speed', 'name': '清华 TUNA', 'params': {}},
        'metrics': {'download_mbps': 12.5},
        'samples': [],
        'verdict': {'level': 'info', 'text': '等待结果…'},
      }),
    )!;
    expect(running.running, isTrue);
    expect(running.done, isFalse);
    expect(running.phase, 'download');
    expect(running.metrics['download_mbps'], 12.5);
    expect(running.humanError, isEmpty);

    final done = SpeedJob.parse(
      jsonEncode({
        'job': 'j0a1b2c3d',
        'kind': 'game',
        'name': 'CS2 · 完美世界',
        'status': 'done',
        'phase': 'done',
        'duration_ms': 2345,
        'metrics': {
          'method': 'icmp',
          'rtt_avg_ms': 28.1,
          'jitter_ms': 1.2,
          'loss_pct': 0,
        },
        'samples': [],
        'verdict': {'level': 'ok', 'text': '延迟 28 ms · 抖动 1 ms · 0% 丢包（icmp）'},
      }),
    )!;
    expect(done.done, isTrue);
    expect(done.running, isFalse);
    expect(done.durationMs, 2345);
    expect(done.verdictLevel, 'ok');
    expect(done.metrics['method'], 'icmp');
    expect(done.humanError, isEmpty);

    final err = SpeedJob.parse(
      jsonEncode({
        'job': 'jdeadbeef',
        'kind': 'web',
        'name': 'ChatGPT',
        'status': 'error',
        'phase': 'done',
        'error': 'E_TCP_TIMEOUT',
        'error_text': 'TCP 443 连接超时（可能被丢包/被墙）',
        'verdict': {'level': 'fail', 'text': 'TCP 443 连接超时（可能被丢包/被墙）'},
      }),
    )!;
    expect(err.failed, isTrue);
    expect(err.error, 'E_TCP_TIMEOUT');
    expect(err.humanError, isNotEmpty);
    expect(err.verdictText, contains('连接超时'));

    final canceled = SpeedJob.parse(
      jsonEncode({
        'job': 'jcancel',
        'kind': 'web',
        'status': 'canceled',
        'error': 'E_CANCELED',
        'verdict': {'level': 'warn', 'text': '已取消'},
      }),
    )!;
    expect(canceled.canceled, isTrue);
    expect(canceled.failed, isFalse);
    expect(canceled.humanError, '已取消');

    expect(SpeedJob.parse('nonsense'), isNull);
    expect(SpeedJob.parse('{}'), isNull);
    expect(SpeedJob.parse('[1,2,3]'), isNull);
  });

  test('speedErrText 映射常见错误码；未知码用服务端说明或原码兜底', () {
    expect(speedErrText('E_BUSY'), contains('上一次测速'));
    expect(speedErrText('E_DISABLED'), contains('已关闭'));
    expect(speedErrText('E_MISSING'), contains('重装'));
    expect(speedErrText('E_CANCELED'), '已取消');
    expect(speedErrText('E_TIMEOUT'), '测速超时');
    expect(speedErrText('E_SOMETHING_NEW', fallback: '服务端原话'), '服务端原话');
    expect(speedErrText('E_SOMETHING_NEW'), contains('E_SOMETHING_NEW'));
    expect(speedErrText(''), '测速失败');
  });

  test('parseSpeedCliError 拆 ERR/MSG', () {
    final e1 = parseSpeedCliError('ERR=E_DISABLED\nMSG=测速组件已关闭：请到组件页开启后再测\n');
    expect(e1.code, 'E_DISABLED');
    expect(e1.text, contains('组件页'));
    final e2 = parseSpeedCliError(
      '找不到脚本：/opt/grayrouter/components/speedtest/cli.sh',
    );
    expect(e2.code, isEmpty);
    expect(e2.text, contains('cli.sh'));
    final e3 = parseSpeedCliError('');
    expect(e3.code, isEmpty);
    expect(e3.text, isEmpty);
  });

  test('speedPhaseText 覆盖各阶段', () {
    expect(speedPhaseText('download'), contains('下载'));
    expect(speedPhaseText('upload'), contains('上传'));
    expect(speedPhaseText('ttfb'), contains('ttfb'));
    expect(speedPhaseText('queued'), contains('排队'));
  });

  test('SpeedCustomStore 去重 / 每类最多 5 条 / 删除，落盘可再读', () {
    final dir = Directory.systemTemp.createTempSync('gr-speedtest-test-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = SpeedCustomStore(
      File('${dir.path}${Platform.pathSeparator}speedtest_custom.json'),
    );
    expect(store.load(), isEmpty);

    for (var i = 0; i < 7; i++) {
      store.add({
        'kind': 'web',
        'name': '站点$i',
        'params': {'url': 'https://example.com/$i'},
      });
    }
    var list = store.load();
    expect(
      list.where((e) => e['kind'] == 'web').length,
      SpeedCustomStore.maxPerKind,
    );
    expect(list.first['name'], '站点6');
    expect(list.any((e) => e['name'] == '站点0'), isFalse);

    // 同目标（参数键顺序不同）去重并提到最前，条数不增
    store.add({
      'kind': 'game',
      'name': 'CS2',
      'params': {'host': 'pvp.wanmei.com', 'port': 443},
    });
    store.add({
      'kind': 'game',
      'name': 'CS2 改名',
      'params': {'port': 443, 'host': 'pvp.wanmei.com'},
    });
    list = store.load();
    final games = list.where((e) => e['kind'] == 'game').toList();
    expect(games.length, 1);
    expect(games.single['name'], 'CS2 改名');

    list = store.remove({
      'kind': 'game',
      'name': 'x',
      'params': {'port': 443, 'host': 'pvp.wanmei.com'},
    });
    expect(list.where((e) => e['kind'] == 'game'), isEmpty);
    expect(store.load().where((e) => e['kind'] == 'game'), isEmpty);

    // 文件坏掉时 load 容错返回空，不抛异常
    File(store.file.path).writeAsStringSync('{broken');
    expect(store.load(), isEmpty);
  });
}
