// Docker 管理纯逻辑测试：envelope 解析 / overview 解析 / 表单校验 / 新建 payload 编码。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ubuntu_soft_router/core/ctl_client.dart';
import 'package:ubuntu_soft_router/core/docker.dart';
import 'package:ubuntu_soft_router/core/ssh_client.dart';

void main() {
  group('DockerApiResult', () {
    test('解析合法 envelope（成功 / 失败）', () {
      final ok = DockerApiResult.parseEnvelope(
        '{"ok":true,"code":"OK","message":"","data":{"text":"line1\\nline2","truncated":false}}',
      );
      expect(ok, isNotNull);
      expect(ok!.ok, isTrue);
      expect(ok.code, 'OK');
      expect(ok.data['text'], 'line1\nline2');
      expect(ok.data['truncated'], false);

      final fail = DockerApiResult.parseEnvelope(
        '{"ok":false,"code":"E_NOT_FOUND","message":"容器不存在：ghost","data":{}}',
      );
      expect(fail, isNotNull);
      expect(fail!.ok, isFalse);
      expect(fail.code, 'E_NOT_FOUND');
      expect(fail.message, contains('ghost'));
    });

    test('非 envelope 返回 null，fromCtl 区分 unknown 与格式异常', () {
      expect(DockerApiResult.parseEnvelope(''), isNull);
      expect(DockerApiResult.parseEnvelope('not-json'), isNull);
      expect(DockerApiResult.parseEnvelope('{"state":"done"}'), isNull);

      final unsupported = DockerApiResult.fromCtl(const CtlResult(
        state: 'unknown',
        exit: 1,
        msg: 'unknown command: docker-overview',
      ));
      expect(unsupported.ok, isFalse);
      expect(unsupported.code, 'E_UNSUPPORTED');

      final bad = DockerApiResult.fromCtl(const CtlResult(state: 'done', exit: 0, msg: 'oops raw'));
      expect(bad.ok, isFalse);
      expect(bad.code, 'E_PROTOCOL');
      expect(bad.message, contains('oops raw'));

      final empty = DockerApiResult.fromCtl(const CtlResult(state: 'done', exit: 0, msg: '   '));
      expect(empty.code, 'E_PROTOCOL');

      final scriptFail = DockerApiResult.fromCtl(const CtlResult(
        state: 'done',
        exit: 3,
        msg: '{"ok":false,"code":"E_STATE","message":"容器运行中，先停止再删除","data":{}}',
      ));
      expect(scriptFail.ok, isFalse);
      expect(scriptFail.code, 'E_STATE');
      expect(scriptFail.message, contains('先停止'));
    });

    test('fromSsh 解析 pull 结果：成功 envelope / 失败 envelope / 裸 stderr', () {
      final ok = DockerApiResult.fromSsh(const SshResult(
        0,
        '{"ok":true,"code":"OK","message":"已拉取","data":{"image":"busybox:latest"}}\n',
        '',
      ));
      expect(ok.ok, isTrue);
      expect(ok.data['image'], 'busybox:latest');

      final fail = DockerApiResult.fromSsh(const SshResult(
        1,
        '',
        '{"ok":false,"code":"E_PULL_FAILED","message":"拉取失败：network timeout","data":{}}\n',
      ));
      expect(fail.ok, isFalse);
      expect(fail.code, 'E_PULL_FAILED');
      expect(fail.message, contains('network timeout'));

      final raw = DockerApiResult.fromSsh(const SshResult(255, '', 'ssh: connect to host 192.168.60.1 port 22: Connection refused\n'));
      expect(raw.ok, isFalse);
      expect(raw.code, 'E_PULL_FAILED');
      expect(raw.message, contains('Connection refused'));
    });
  });

  test('DockerOverview 解析容器/挂载/端口/镜像/磁盘与截断标记', () {
    final ov = DockerOverview.fromData({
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
            {'type': 'volume', 'source': 'gr_data', 'destination': '/data', 'rw': false},
          ],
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
        {'repository': 'mlikiowa/napcat-docker', 'tag': 'latest', 'id': 'sha256:abc', 'size': '1.2GB'},
        {'repository': '<none>', 'tag': '<none>', 'id': 'sha256:deadbeef', 'size': '1MB'},
      ],
      'disk': [
        {'type': 'Images', 'totalCount': '2', 'active': '1', 'size': '1.2GB', 'reclaimable': '1MB'},
      ],
      'truncated': true,
    });
    expect(ov.truncated, isTrue);
    expect(ov.containers.length, 2);
    final napcat = ov.containers[0];
    expect(napcat.isRunning, isTrue);
    expect(napcat.managed, isFalse);
    expect(napcat.ports.single, contains('6099'));
    expect(napcat.mounts.length, 2);
    expect(napcat.mounts[0].rw, isTrue);
    expect(napcat.mounts[1].rw, isFalse);
    expect(napcat.mounts[1].destination, '/data');
    expect(ov.containers[1].isRunning, isFalse);
    expect(ov.containers[1].managed, isTrue);
    expect(ov.images.length, 2);
    expect(ov.images[0].displayRef, 'mlikiowa/napcat-docker:latest');
    expect(ov.images[0].removeRef, 'mlikiowa/napcat-docker:latest');
    expect(ov.images[1].displayRef, 'sha256:deadbeef');
    expect(ov.images[1].removeRef, 'sha256:deadbeef');
    expect(ov.disk.single.type, 'Images');
    expect(ov.disk.single.reclaimable, '1MB');
  });

  test('DockerCreateSpec：原始 JSON ≤4096 字节、token ≤6000（与脚本/ctl 上限一致）', () {
    final small = DockerCreateSpec(
      name: 'gr-test',
      image: 'busybox:latest',
      ports: const ['18080:80/tcp'],
      env: const ['TZ=Asia/Shanghai'],
      volumes: const ['/home/zy-star/stacks/gr-test/data:/data'],
    );
    expect(small.payloadBytes, lessThanOrEqualTo(4096));
    expect(small.encodeToken().length, lessThanOrEqualTo(6000));

    final big = DockerCreateSpec(
      name: 'gr-big',
      image: 'busybox:latest',
      env: List.generate(30, (i) => 'KEY$i=${'x' * 400}'),
    );
    expect(big.payloadBytes, greaterThan(4096));
    expect(big.encodeToken().length, greaterThan(6000));
  });

  test('DockerCreateSpec：v1 字段集合与 base64url 去掉 padding', () {
    const spec = DockerCreateSpec(
      name: 'gr-selftest-create',
      image: 'busybox:latest',
      ports: ['18080:80/tcp'],
      env: ['TZ=Asia/Shanghai'],
      volumes: ['/home/zy-star/tmp/gr-docker-selftest/data:/data'],
      start: true,
    );
    final token = spec.encodeToken();
    expect(RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(token), isTrue);
    expect(token.length, greaterThanOrEqualTo(16));
    expect(token.length, lessThanOrEqualTo(6000));
    final pad = token.length % 4 == 0 ? '' : '=' * (4 - token.length % 4);
    final decoded = jsonDecode(utf8.decode(base64Url.decode('$token$pad'))) as Map<String, dynamic>;
    expect(decoded.keys.toSet(), {'v', 'name', 'image', 'restart', 'network', 'ports', 'env', 'volumes', 'start'});
    expect(decoded['v'], 1);
    expect(decoded['name'], 'gr-selftest-create');
    expect(decoded['image'], 'busybox:latest');
    expect(decoded['restart'], 'unless-stopped');
    expect(decoded['network'], 'bridge');
    expect(decoded['ports'], ['18080:80/tcp']);
    expect(decoded['env'], ['TZ=Asia/Shanghai']);
    expect(decoded['volumes'], ['/home/zy-star/tmp/gr-docker-selftest/data:/data']);
    expect(decoded['start'], isTrue);
  });

  group('客户端校验（与脚本契约同规则）', () {
    test('容器名与镜像名', () {
      expect(validateDockerName('gr-test'), isNull);
      expect(validateDockerName('a'), isNull);
      expect(validateDockerName(''), isNotNull);
      expect(validateDockerName('-bad'), isNotNull);
      expect(validateDockerName('has space'), isNotNull);
      expect(validateDockerName('a' * 65), isNotNull);
      expect(validateDockerName('a' * 64), isNull);

      expect(validateDockerImage('busybox:latest'), isNull);
      expect(validateDockerImage('ghcr.io/owner/img@sha256:abc'), isNull);
      expect(validateDockerImage(''), isNotNull);
      expect(validateDockerImage('bad image'), isNotNull);
      expect(validateDockerImage('-bad'), isNotNull);
    });

    test('端口映射', () {
      expect(validateDockerPort('18080:80/tcp'), isNull);
      expect(validateDockerPort('8080:80'), isNull);
      expect(validateDockerPort('53:53/udp'), isNull);
      expect(validateDockerPort('0:80'), isNotNull);
      expect(validateDockerPort('65536:80'), isNotNull);
      expect(validateDockerPort('80'), isNotNull);
      expect(validateDockerPort('1.2.3.4:80:80'), isNotNull);
      expect(validateDockerPort('80:80/sctp'), isNotNull);
    });

    test('环境变量', () {
      expect(validateDockerEnv('TZ=Asia/Shanghai'), isNull);
      expect(validateDockerEnv('EMPTY='), isNull);
      expect(validateDockerEnv('1BAD=x'), isNotNull);
      expect(validateDockerEnv('NOVALUE'), isNotNull);
      expect(validateDockerEnv(''), isNotNull);
      expect(validateDockerEnv('A=${'x' * 512}'), isNotNull);
    });

    test('目录挂载', () {
      expect(validateDockerVolume('/a:/b'), isNull);
      expect(validateDockerVolume('/a:/b:ro'), isNull);
      expect(validateDockerVolume('/a:/b:rw'), isNull);
      expect(validateDockerVolume('a:/b'), isNotNull);
      expect(validateDockerVolume('/a:b'), isNotNull);
      expect(validateDockerVolume('/a:/b:rwx'), isNotNull);
      expect(validateDockerVolume('/a/../b:/c'), isNotNull);
      expect(validateDockerVolume('/a:/b/c/..'), isNotNull);
      expect(validateDockerVolume(''), isNotNull);
    });

    test('多行输入去空行与 trim', () {
      expect(splitDockerLines(' TZ=Asia/Shanghai \n\n  18080:80/tcp\n'), ['TZ=Asia/Shanghai', '18080:80/tcp']);
      expect(splitDockerLines('\n \n'), isEmpty);
    });
  });

  test('shortenForMessage 清理控制字符/换行并截断', () {
    expect(shortenForMessage('a\x00b\n\nc', 240), 'ab c');
    final long = shortenForMessage('x' * 50, 20);
    expect(long.length, 20);
    expect(long.endsWith('…'), isTrue);
  });
}
