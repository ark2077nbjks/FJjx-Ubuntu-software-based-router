import 'package:flutter_test/flutter_test.dart';
import 'package:ubuntu_soft_router/core/app_state.dart';
import 'package:ubuntu_soft_router/core/host_stats.dart';
import 'package:ubuntu_soft_router/core/models.dart';

/// 真机 2026-12-21 的 hostProbeCommand 采样（主机名替换为占位）。
const String _probe = '''
##META
router-test
OS=Ubuntu 26.04.1 LTS
7.0.0-44-generic
##UPTIME
1996810.87 7768948.43
0.03 0.15 0.16 1/841 2497354
4
##MEM
Mem:      7625830400  2180898816   795578368   340172800  5306290176  5444931584
Swap:     4294963200    19386368  4275576832
##DISK
/dev/sda2      249792131072 28190220288 208838594560  12% /
##TEMP
30000
34000

##BAND
BAND=a
CH=36
##UNITS
active active active active active active active 
##NICS
eno1|1000|1
enx00e04c5b1c10|100|1
wlp2s0|-|1
##NETDEV
Inter-|   Receive                                                |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
    lo: 5709706458 6574413    0    0    0    0          0         0 5709706458 6574413    0    0    0    0       0          0
  eno1: 323121066471 250822967    0 7986799    0    0          0     11939 36059112595 154895989    0    0    0    0       0          0
enx00e04c5b1c10: 26982519937 117920745    0    6    0    0          0         0 250092267051 183369231    0    2    0    0       0          0
docker0: 138019703  774016    0    0    0    0          0         0 117859031  590671    0    1    0    0       0          0
ifb-gray: 309368116133 241699756    0  632    0    0          0         0 309368046213 241699124    0    0    0    0       0          0
wlp2s0: 2358960370 3902988    0    0    0    0          0         0 5946928004 5373912    0    9    0    0       0          0
##PING
46.9
##CLIENTS
27
''';

void main() {
  test('RolesInfo.parse 解析 roles-get 输出', () {
    const text = 'MODE=auto\nWAN_IF=eno1\nLAN_IF=wlp2s0\nWAN_AUTO=eno1\nLAN_AUTO=wlp2s0\n'
        'IF=eno1|wired|1|-|10.149.31.48/18\nIF=wlp2s0|wifi|1|AP|192.168.50.1/24\n';
    final r = RolesInfo.parse(text);
    expect(r.mode, 'auto');
    expect(r.wanIf, 'eno1');
    expect(r.lanIf, 'wlp2s0');
    expect(r.ifaces.length, 2);
    expect(r.ifaces[1].isAp, true);
  });

  test('WanfailInfo.parse 解析 wanfail-get 输出', () {
    const text = 'ENABLE=0\nMODE=auto\nPREFER=auto\nACTIVE=eno1\nCOUNT=1\n';
    final w = WanfailInfo.parse(text);
    expect(w.enabled, false);
    expect(w.active, 'eno1');
  });

  test('HostStats.parse 解析一次 SSH 采集的分节输出', () {
    final st = HostStats.parse(_probe);
    expect(st.hostname, 'router-test');
    expect(st.osName, 'Ubuntu 26.04.1 LTS');
    expect(st.kernel, '7.0.0-44-generic');
    expect(st.uptimeSec, closeTo(1996810.87, 0.01));
    expect(st.load1, 0.03);
    expect(st.cores, 4);
    expect(st.memTotal, 7625830400);
    expect(st.memUsed, 2180898816);
    expect(st.memAvail, 5444931584);
    expect(st.memBuffCache, 5306290176);
    expect(st.swapTotal, 4294963200);
    expect(st.swapUsed, 19386368);
    expect(st.diskTotal, 249792131072);
    expect(st.diskUsed, 28190220288);
    expect(st.diskAvail, 208838594560);
    expect(st.tempC, 34.0);
    expect(st.band, 'a');
    expect(st.channel, 36);
    expect(st.units.length, 7);
    expect(st.units['ua3f'], 'active');
    expect(st.units['grayrouter-traffic.timer'], 'active');
    expect(st.unitsActive, 7);
    expect(st.nicHw.keys.toSet(), {'eno1', 'enx00e04c5b1c10', 'wlp2s0'});
    expect(st.nicHw['eno1']!.speedMbps, 1000);
    expect(st.nicHw['enx00e04c5b1c10']!.speedMbps, 100);
    expect(st.nicHw['wlp2s0']!.speedMbps, isNull);
    expect(st.nicHw['eno1']!.carrier, true);
    expect(st.netDev['eno1']!.rx, 323121066471);
    expect(st.netDev['eno1']!.tx, 36059112595);
    expect(st.netDev.keys.contains('docker0'), true); // 解析全部，过滤在 UI 层做
    expect(st.pingMs, 46.9);
    expect(st.pingOk, true);
    expect(st.clients, 27);
  });

  test('SpeedTracker 用 WAN 口 rx/tx 差分算上传下载', () {
    final t = SpeedTracker();
    final t0 = DateTime(2026, 1, 1);
    final s1 = {
      'eno1': const NetDevCounters(1000, 500),
      'docker0': const NetDevCounters(10, 10),
      'lo': const NetDevCounters(999999, 999999),
    };
    expect(t.add(s1, t0, wanIf: 'eno1'), false); // 第一条只记基线

    final s2 = {
      'eno1': const NetDevCounters(1000 + 2048, 500 + 1024),
      'docker0': const NetDevCounters(10 + 50000, 10 + 50000), // 虚拟网卡不参与
      'lo': const NetDevCounters(999999 + 90000, 999999 + 90000),
    };
    expect(t.add(s2, t0.add(const Duration(seconds: 2)), wanIf: 'eno1'), true);
    expect(t.down.last, 1024.0); // rx 2048 B / 2 s
    expect(t.up.last, 512.0); // tx 1024 B / 2 s
    expect(t.downTotal, 2048);
    expect(t.upTotal, 1024);
    expect(t.downRev, 1);
    expect(t.upRev, 1);
    expect(t.downPeak, 1024.0);
  });

  test('SpeedTracker 无 WAN 名时只统计物理网卡', () {
    final t = SpeedTracker();
    final t0 = DateTime(2026, 1, 1);
    final phys = {'eno1', 'wlp2s0'};
    t.add({
      'eno1': const NetDevCounters(0, 0),
      'wlp2s0': const NetDevCounters(0, 0),
      'docker0': const NetDevCounters(0, 0),
      'veth1': const NetDevCounters(0, 0),
    }, t0, physical: phys);
    final ok = t.add({
      'eno1': const NetDevCounters(300, 0),
      'wlp2s0': const NetDevCounters(0, 100),
      'docker0': const NetDevCounters(9999, 9999),
      'veth1': const NetDevCounters(9999, 9999),
    }, t0.add(const Duration(seconds: 1)), physical: phys);
    expect(ok, true);
    expect(t.down.last, 300.0);
    expect(t.up.last, 100.0);
  });

  test('DeviceInfo.parseList 解析 dev-list JSON（真机样例）', () {
    const msg = '{"devices": [{"mac": "B0:82:E2:1A:B2:4B", "name": "LAPTOP-HS7JNVG9", "blocked": false, "online": true, "ip": "192.168.60.52", "iface": "enx00e04c5b1c10", "kind": "wired", "state": "REACHABLE", "up": 6875313589, "down": 91592523092, "signal": null}, '
        '{"mac": "3c:ef:a5:d1:30:63", "name": "", "blocked": true, "online": false, "ip": "fe80::902f:6e1c:8200:e7b1", "iface": "wlp2s0", "kind": "wired", "state": "STALE", "up": 0, "down": 0, "signal": -55}]}';
    final list = DeviceInfo.parseList(msg)!;
    expect(list.length, 2);
    expect(list[0].mac, 'b0:82:e2:1a:b2:4b');
    expect(list[0].displayName, 'LAPTOP-HS7JNVG9');
    expect(list[0].online, true);
    expect(list[0].blocked, false);
    expect(list[0].up, 6875313589);
    expect(list[0].signal, isNull);
    expect(list[1].displayName, '未知设备');
    expect(list[1].blocked, true);
    expect(list[1].signal, -55);
    expect(DeviceInfo.parseList('not json'), isNull);
  });

  test('DhcpLease.parseList 解析 dhcp-leases 制表符输出', () {
    const msg = '192.168.60.52\tb0:82:e2:1a:b2:4b\tLAPTOP-HS7JNVG9\t12-21 17:58\n'
        '192.168.60.188\t02:71:aa:be:de:5c\t*\t12-21 17:39\n'
        '当前没有有效租约\n';
    final list = DhcpLease.parseList(msg);
    expect(list.length, 2);
    expect(list[0].ip, '192.168.60.52');
    expect(list[0].name, 'LAPTOP-HS7JNVG9');
    expect(list[0].expire, '12-21 17:58');
    expect(list[1].name, '');
    expect(DhcpLease.parseList('当前没有有效租约').isEmpty, true);
  });

  test('StaticLease.parseList 解析 lease-list 文本表', () {
    const msg = 'MAC                IP               备注\n'
        'aa:bb:cc:dd:ee:ff 192.168.50.100   laptop\n'
        '11:22:33:44:55:66 192.168.50.101   -\n';
    final list = StaticLease.parseList(msg);
    expect(list.length, 2);
    expect(list[0].mac, 'aa:bb:cc:dd:ee:ff');
    expect(list[0].ip, '192.168.50.100');
    expect(list[0].name, 'laptop');
    expect(list[1].name, '');
    expect(StaticLease.parseList('（暂无静态租约）').isEmpty, true);
  });

  test('WirelessInfo.parse 解析无线探针（AP / band.env / reg / guard）', () {
    const probe = '''
##BAND
BAND=a
CH=36
##WIFI
IF=wlp2s0
Interface wlp2s0
\tifindex 10
\twdev 0x100000001
\taddr b8:ab:62:45:15:37
\tssid Gray-Router
\ttype AP
\twiphy 1
\tchannel 36 (5180 MHz), width: 20 MHz, center1: 5180 MHz
\ttxpower 23.00 dBm
##STA
IF=wlp2s0
##REG
global
country CN: DFS-FCC
\t(2400 - 2483 @ 40), (N/A, 20), (N/A)
##GUARD
{"armed":false}
''';
    final w = WirelessInfo.parse(probe)!;
    expect(w.iface, 'wlp2s0');
    expect(w.ssid, 'Gray-Router');
    expect(w.type, 'AP');
    expect(w.isAp, true);
    expect(w.channel, 36);
    expect(w.freqMhz, 5180);
    expect(w.width, '20 MHz');
    expect(w.txPowerDbm, 23.0);
    expect(w.country, 'CN');
    expect(w.band, 'a');
    expect(w.bandCh, 36);
    expect(w.channelNow, 36);
    expect(w.bandLabel, '5 GHz');
    expect(w.stations.isEmpty, true);
    expect(w.guardArmed, false);
  });

  test('WirelessInfo.parse 解析 station dump / 2.4G / 守卫 armed', () {
    const probe = '''
##BAND
BAND=bg
CH=6
##WIFI
IF=wlp2s0
\tssid Gray-Router
\ttype AP
\tchannel 6 (2437 MHz), width: 20 MHz, center1: 2437 MHz
\ttxpower 20.00 dBm
##STA
IF=wlp2s0
Station 3C:EF:A5:D1:30:63 (on wlp2s0)
\tinactive time:\t1200 ms
\trx bytes:\t123456
\tsignal:  \t-52 [-58, -60] dBm
\trx bitrate:\t6.0 MBit/s
\ttx bitrate:\t433.3 MBit/s VHT-MCS 9 80MHz short GI VHT-NSS 2
\tconnected time:\t125 seconds
##REG
country CN: DFS-FCC
##GUARD
{"armed":true,"id":"12345","deadline":"1799999999","kind":"band","mode":"band","undo":"","snapshot":"/run/grayrouter/guard-12345"}
''';
    final w = WirelessInfo.parse(probe)!;
    expect(w.bandLabel, '2.4 GHz');
    expect(w.channelNow, 6);
    expect(w.stations.length, 1);
    final st = w.stations.first;
    expect(st.mac, '3c:ef:a5:d1:30:63');
    expect(st.signal, -52);
    expect(st.rxRate, '6.0 MBit/s');
    expect(st.txRate, '433.3 MBit/s');
    expect(st.connectedSec, 125);
    expect(w.guardArmed, true);
    expect(w.guardKind, 'band');
    expect(w.guardDeadline, 1799999999);
  });

  test('SysSnapshot.parseList 解析 snapshot-list 输出', () {
    const msg = '20261030_130237_pre-install      3595  2026-10-30 13:02:37\n'
        '20261027_172715_pre-install      3314  2026-10-27 17:27:15\n';
    final list = SysSnapshot.parseList(msg);
    expect(list.length, 2);
    expect(list[0].name, '20261030_130237_pre-install');
    expect(list[0].size, 3595);
    expect(list[0].date, '2026-10-30 13:02:37');
    expect(SysSnapshot.parseList('还没有快照').isEmpty, true);
  });

  test('ConfigBackup.parseList 解析 backup-list 输出', () {
    const msg = '=== 配置备份（[/var/lib/grayrouter/backups]） ===\n'
        '  grayrouter-config-20261107-144204    8.0K  42个文件  首次部署验证\n'
        '                                     创建于 2026-11-07 14:42:05\n'
        '  grayrouter-config-20261107-235250    8.0K  42个文件  panel\n'
        '                                     创建于 2026-11-07 23:52:51\n'
        '  grayrouter-config-20261201-010203    7.5K  40个文件\n'
        '                                     创建于 2026-12-01 01:02:03\n';
    final list = ConfigBackup.parseList(msg);
    expect(list.length, 3);
    expect(list[0].id, 'grayrouter-config-20261107-144204');
    expect(list[0].sizeText, '8.0K');
    expect(list[0].files, 42);
    expect(list[0].note, '首次部署验证');
    expect(list[0].created, '2026-11-07 14:42:05');
    expect(list[1].note, 'panel');
    expect(list[2].note, '');
    expect(list[2].created, '2026-12-01 01:02:03');
  });

  test('SystemProbe.parse 解析 VERSION 与 ctl 能力', () {
    const old = '##VERSION\n\n##CAPS\nscript-update=0\nscript-rollback=0\npanic=0\nrestore-scripts=0\n';
    final p1 = SystemProbe.parse(old);
    expect(p1.version, '');
    expect(p1.caps['script-update'], false);
    expect(p1.caps['panic'], false);
    const neu = '##VERSION\n1.52.1\n##CAPS\nscript-update=1\nscript-rollback=1\npanic=1\nrestore-scripts=1\n';
    final p2 = SystemProbe.parse(neu);
    expect(p2.version, '1.52.1');
    expect(p2.caps['script-update'], true);
    expect(p2.caps['restore-scripts'], true);
  });
}
