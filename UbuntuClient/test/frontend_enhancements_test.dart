import 'package:flutter_test/flutter_test.dart';
import 'package:ubuntu_soft_router/core/ctl_client.dart';
import 'package:ubuntu_soft_router/core/window_state.dart';

void main() {
  test('CtlClient.isReadOnly：只读命令可重试、写命令不重试', () {
    expect(CtlClient.isReadOnly('roles-get'), isTrue);
    expect(CtlClient.isReadOnly('dev-list'), isTrue);
    expect(CtlClient.isReadOnly('snapshot-list'), isTrue);
    expect(CtlClient.isReadOnly('wifi-5g 40'), isFalse);
    expect(CtlClient.isReadOnly('dev-block aa:bb:cc:dd:ee:ff'), isFalse);
    expect(CtlClient.isReadOnly('lease-apply'), isFalse);
    expect(CtlClient.isReadOnly('guard-ok'), isFalse);

    // Docker（批次 2）：只读 overview/logs 可重试；写操作首 token 不匹配只读表，绝不自动重试。
    expect(CtlClient.isReadOnly('docker-overview'), isTrue);
    expect(CtlClient.isReadOnly('docker-logs napcat 200'), isTrue);
    expect(CtlClient.isReadOnly('docker-action napcat restart'), isFalse);
    expect(CtlClient.isReadOnly('docker-remove gr-test'), isFalse);
    expect(CtlClient.isReadOnly('docker-create eyJ2IjoxfQ'), isFalse);
    expect(CtlClient.isReadOnly('docker-image-rm busybox:latest'), isFalse);
  });

  test('GrWindowGeometry.fromJson：合法几何通过、坏数据/过小被拒', () {
    final g = GrWindowGeometry.fromJson({'x': 100, 'y': 60, 'w': 1280, 'h': 720, 'maximized': true});
    expect(g, isNotNull);
    expect(g!.x, 100);
    expect(g.maximized, isTrue);
    expect(GrWindowGeometry.fromJson({'x': 0, 'y': 0, 'w': 800, 'h': 600}), isNull); // < 最小 1000×640
    expect(GrWindowGeometry.fromJson({'x': 'a', 'y': 0, 'w': 1280, 'h': 720}), isNull);
    expect(GrWindowGeometry.fromJson('nope'), isNull);
  });
}
