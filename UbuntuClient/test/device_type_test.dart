// 设备类型识别 +「只连 Ubuntu」门禁 纯函数单测：banner 分类 / os-release 解析 / 判定 / 文案 / 门禁卡片。
import 'package:flutter_test/flutter_test.dart';
import 'package:ubuntu_soft_router/core/device_type.dart';

void main() {
  test('classifyBanner：Ubuntu / dropbear / 其它 OpenSSH / 空', () {
    expect(classifyBanner('SSH-2.0-OpenSSH_8.9p1 Ubuntu-3ubuntu0.10'), BannerKind.ubuntu);
    expect(classifyBanner('SSH-2.0-OpenSSH_3.8.1p1 Debian 1:3.8.1p1-11ubuntu3'), BannerKind.ubuntu);
    expect(classifyBanner('SSH-2.0-dropbear_2022.83'), BannerKind.dropbear);
    expect(classifyBanner('SSH-2.0-dropbear'), BannerKind.dropbear);
    expect(classifyBanner('SSH-2.0-OpenSSH_9.6p1 Debian-3'), BannerKind.otherSsh);
    expect(classifyBanner('ssh-2.0-openssh_9.2'), BannerKind.otherSsh);
    expect(classifyBanner(''), BannerKind.none);
    expect(classifyBanner('   '), BannerKind.none);
    expect(classifyBanner('HTTP/1.1 400 Bad Request'), BannerKind.none);
  });

  test('bannerBlocksConnect：只拦 dropbear / otherSsh；Ubuntu / none 放行', () {
    expect(bannerBlocksConnect(BannerKind.dropbear), isTrue);
    expect(bannerBlocksConnect(BannerKind.otherSsh), isTrue);
    expect(bannerBlocksConnect(BannerKind.ubuntu), isFalse);
    expect(bannerBlocksConnect(BannerKind.none), isFalse);
  });

  test('bannerBadge / bannerKindLabel', () {
    expect(bannerBadge(BannerKind.ubuntu, 'SSH-2.0-OpenSSH_8.9p1 Ubuntu-3ubuntu0.10'), 'Ubuntu OpenSSH');
    expect(bannerBadge(BannerKind.dropbear, 'SSH-2.0-dropbear_2022.83'), '非 Ubuntu 设备 · Dropbear');
    expect(bannerBadge(BannerKind.otherSsh, 'SSH-2.0-OpenSSH_9.6p1 Debian-3'), 'SSH · SSH-2.0-OpenSSH_9.6p1 Debian-3');
    expect(bannerBadge(BannerKind.none, 'weird'), 'weird');
    expect(bannerKindLabel(BannerKind.dropbear), 'Dropbear');
  });

  test('parseDeviceProbe：Ubuntu + GrayRouter → grayRouter', () {
    const out = '''
##K
Linux
##ID
ID=ubuntu
NAME=Ubuntu 24.04.1 LTS
##GR
1.55.0
''';
    final r = parseDeviceProbe(out);
    expect(r.kernel, 'Linux');
    expect(r.osId, 'ubuntu');
    expect(r.prettyName, 'Ubuntu 24.04.1 LTS');
    expect(r.grayVersion, '1.55.0');
    expect(r.kind, DeviceKind.grayRouter);
    expect(r.isUbuntu, isTrue);
    expect(r.describe, 'Ubuntu 软路由');
    expect(r.evidence, 'Ubuntu 24.04.1 LTS（ID=ubuntu）');
  });

  test('parseDeviceProbe：Ubuntu 无 GrayRouter（CRLF）→ ubuntu（放行但橙色）', () {
    const out = '##K\r\nLinux\r\n##ID\r\nID=ubuntu\r\nNAME=Ubuntu 22.04.4 LTS\r\n##GR\r\n\r\n';
    final r = parseDeviceProbe(out);
    expect(r.kind, DeviceKind.ubuntu);
    expect(r.isUbuntu, isTrue);
    expect(r.describe, 'Ubuntu · 未检测到 GrayRouter 脚本包');
  });

  test('parseDeviceProbe：Debian → otherLinux', () {
    const out = '''
##K
Linux
##ID
ID=debian
NAME=Debian GNU/Linux 12 (bookworm)
##GR
''';
    final r = parseDeviceProbe(out);
    expect(r.kind, DeviceKind.otherLinux);
    expect(r.isUbuntu, isFalse);
    expect(r.describe, '非 Ubuntu · Debian GNU/Linux 12 (bookworm)');
    expect(r.evidence, 'Debian GNU/Linux 12 (bookworm)（ID=debian）');
  });

  test('parseDeviceProbe：Linux 无 os-release → otherLinux；空 / 非 Linux → unknown', () {
    final a = parseDeviceProbe('##K\nLinux\n##ID\nID=\nNAME=\n##GR\n');
    expect(a.kind, DeviceKind.otherLinux);
    expect(a.osId, isEmpty);
    expect(a.describe, '非 Ubuntu · Linux');
    final b = parseDeviceProbe('');
    expect(b.kind, DeviceKind.unknown);
    expect(b.describe, '未知设备');
    final c = parseDeviceProbe('##K\nWindows_NT\n');
    expect(c.kind, DeviceKind.unknown);
  });

  test('classifyDevice：判定矩阵 + 大小写 / 空白', () {
    expect(classifyDevice(kernel: 'Linux', osId: 'ubuntu', grayVersion: '1.55.0').kind, DeviceKind.grayRouter);
    expect(classifyDevice(kernel: 'Linux', osId: ' Ubuntu ', grayVersion: ' ').kind, DeviceKind.ubuntu);
    expect(classifyDevice(kernel: 'Linux', osId: 'ubuntu', grayVersion: '1.55.0\n').kind, DeviceKind.grayRouter);
    expect(classifyDevice(kernel: 'Linux', osId: 'linuxmint').kind, DeviceKind.otherLinux);
    expect(classifyDevice(kernel: '', osId: 'ubuntu').kind, DeviceKind.ubuntu);
    expect(classifyDevice(kernel: 'Darwin', osId: '').kind, DeviceKind.unknown);
    expect(deviceKindLabel(DeviceKind.grayRouter), 'Ubuntu 软路由');
    expect(deviceKindLabel(DeviceKind.otherLinux), '非 Ubuntu 设备');
  });

  test('DeviceGate：banner 门禁 / os 门禁的标题、证据、正文', () {
    final g1 = DeviceGate.fromBanner(
      host: '192.168.60.2',
      port: 22,
      banner: 'SSH-2.0-dropbear_2022.83',
      kind: BannerKind.dropbear,
    );
    expect(g1.stage, DeviceGateStage.banner);
    expect(g1.title, '目标看起来不是 Ubuntu');
    expect(g1.evidence, '192.168.60.2:22 · SSH-2.0-dropbear_2022.83');
    expect(g1.body, contains('没有发送用户名 / 密码 / 密钥'));

    final g2 = DeviceGate.fromReport(
      host: '192.168.60.7',
      port: 22,
      report: parseDeviceProbe('##K\nLinux\n##ID\nID=debian\nNAME=Debian GNU/Linux 12 (bookworm)\n##GR\n'),
    );
    expect(g2.stage, DeviceGateStage.os);
    expect(g2.title, '已断开：目标不是 Ubuntu');
    expect(g2.evidence, contains('ID=debian'));
    expect(g2.body, contains('已自动断开'));

    final g3 = DeviceGate.fromReport(host: 'h', port: 22, report: parseDeviceProbe(''));
    expect(g3.title, '已断开：无法确认是 Ubuntu 设备');
  });
}
