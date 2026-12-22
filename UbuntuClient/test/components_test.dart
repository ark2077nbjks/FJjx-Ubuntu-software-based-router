import 'package:flutter_test/flutter_test.dart';
import 'package:ubuntu_soft_router/core/models.dart';

void main() {
  test('ComponentInfo.parseList 解析 comp-list 行（TXN 行不参与）', () {
    const msg = 'TXN=watch|disable|applying|2026-12-22 15:30:01|/var/lib/grayrouter/comp-backup/watch-1.tar.gz\n'
        'GROUP=base|ID=watch|NAME=看门狗|STATE=running|INSTALLED=1|ENABLED=1|VER=1.53.0|CAN=en,dis,re|CUSTOM=0|DESC=定时自检\n'
        'GROUP=camo|ID=camo|NAME=伪装层 UA3F|STATE=stopped|INSTALLED=1|ENABLED=0|VER=1.53.0|CAN=en,dis,re,rm|CUSTOM=0|DESC=x\n'
        'GROUP=custom|ID=demo|NAME=演示|STATE=broken|INSTALLED=0|ENABLED=0|VER=-|CAN=|CUSTOM=1|DESC=坏清单\n';
    final list = ComponentInfo.parseList(msg);
    expect(list.length, 3);
    expect(list[0].id, 'watch');
    expect(list[0].state, 'running');
    expect(list[0].canDo('dis'), isTrue);
    expect(list[0].canDo('rm'), isFalse);
    expect(list[1].canDo('rm'), isTrue);
    expect(list[2].custom, isTrue);
    expect(list[2].can, isEmpty);

    final txn = CompTxn.parse(msg);
    expect(txn, isNotNull);
    expect(txn!.id, 'watch');
    expect(txn.op, 'disable');
    expect(txn.phase, 'applying');
    expect(CompTxn.parse('GROUP=base|ID=watch'), isNull);
  });

  test('ComponentDetail.parse 解析 UNIT / FILE / LAST', () {
    const text = 'ID=watch\nGROUP=base\nSTATE=running\nCUSTOM=0\n'
        'UNIT=grayrouter-watch.timer|active|enabled\nUNIT=grayrouter-watch.service|inactive|static\n'
        'FILE=/opt/grayrouter/bin/grayrouter-watch.sh|ok\nFILE=/x/y|missing\n'
        'LAST=2026-12-22 15:29:41 comp watch enable ok\n';
    final d = ComponentDetail.parse(text);
    expect(d.state, 'running');
    expect(d.units.length, 2);
    expect(d.units.first.isActive, isTrue);
    expect(d.units.first.isEnabled, isTrue);
    expect(d.units[1].isActive, isFalse);
    expect(d.files[0].ok, isTrue);
    expect(d.files[1].ok, isFalse);
    expect(d.last, contains('comp watch enable ok'));
  });
}
