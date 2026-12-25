import 'package:flutter_test/flutter_test.dart';

import 'package:ubuntu_soft_router/core/wifi_scan.dart';
import 'package:ubuntu_soft_router/core/wifi_spectrum.dart';

void main() {
  group('WifiScanResult.parse', () {
    test('解析脚本 JSON：排序、BSSID 归一化、隐藏 SSID 与中文转义', () {
      const raw = r'''{"schema":1,"ok":true,"iface":"wlp2s0","source":"iw-managed","count":3,"bss":[
        {"bssid":"AA:BB:CC:DD:EE:01","ssid":"\u4e2d\u6587WiFi","hidden":false,"freq":2437,"channel":6,"band":"2g","signal":-55,"security":"WPA2/3"},
        {"bssid":"aa:bb:cc:dd:ee:02","ssid":"","hidden":true,"freq":5180,"channel":36,"band":"5g","signal":-70,"security":"WPA2/3"},
        {"bssid":"aa:bb:cc:dd:ee:03","ssid":"Open","hidden":false,"freq":5745,"channel":149,"band":"5g","signal":-60,"security":"开放"}
      ]}''';
      final r = WifiScanResult.parse(raw);
      expect(r, isNotNull);
      expect(r!.ok, isTrue);
      expect(r.iface, 'wlp2s0');
      expect(r.source, 'iw-managed');
      expect(r.entries.length, 3);
      expect(r.entries.map((e) => e.signalDbm).toList(), [-55, -60, -70]);
      final first = r.entries.first;
      expect(first.bssid, 'aa:bb:cc:dd:ee:01');
      expect(first.ssid, '中文WiFi');
      expect(first.hidden, isFalse);
      expect(first.channel, 6);
      expect(first.band, '2g');
      expect(first.security, 'WPA2/3');
      final hidden = r.entries.firstWhere((e) => e.bssid == 'aa:bb:cc:dd:ee:02');
      expect(hidden.hidden, isTrue);
      expect(hidden.ssid, isEmpty);
      final open = r.entries.firstWhere((e) => e.bssid == 'aa:bb:cc:dd:ee:03');
      expect(open.security, '开放');
    });

    test('解析脚本错误 JSON 与非法文本', () {
      const err = '{"schema":1,"ok":false,"error":"scan_failed","message":"iw scan 失败或超时（exit 124）"}';
      final r = WifiScanResult.parse(err);
      expect(r, isNotNull);
      expect(r!.ok, isFalse);
      expect(r.error, 'scan_failed');
      expect(r.message, contains('exit 124'));
      expect(r.entries, isEmpty);

      expect(WifiScanResult.parse('not json'), isNull);
      expect(WifiScanResult.parse(''), isNull);
    });

    test('缺省 channel/band 由 freq 推导，坏条目跳过', () {
      const raw = '''{"schema":1,"ok":true,"iface":"wlp2s0","count":3,"bss":[
        {"bssid":"aa:bb:cc:dd:ee:04","ssid":"X","freq":2462,"signal":-80},
        {"bssid":"aa:bb:cc:dd:ee:05","ssid":"Y","freq":5180,"signal":-65},
        {"bssid":"not-a-mac","ssid":"Z","freq":5180,"signal":-50}
      ]}''';
      final r = WifiScanResult.parse(raw);
      expect(r, isNotNull);
      expect(r!.ok, isTrue);
      expect(r.entries.length, 2);
      final x = r.entries.firstWhere((e) => e.bssid == 'aa:bb:cc:dd:ee:04');
      expect(x.channel, 11);
      expect(x.band, '2g');
      final y = r.entries.firstWhere((e) => e.bssid == 'aa:bb:cc:dd:ee:05');
      expect(y.channel, 36);
      expect(y.band, '5g');
    });
  });

  group('WifiScanSnapshot.merge', () {
    test('本次缺失的旧条目保留为上次遗留，新条目覆盖同 BSSID', () {
      final prev = WifiScanSnapshot(
        iface: 'wlp2s0',
        scannedAt: DateTime(2026, 12, 25, 12),
        entries: const [
          WifiScanEntry(bssid: 'aa:bb:cc:dd:ee:01', ssid: 'A', hidden: false, freqMhz: 2437, channel: 6, band: '2g', signalDbm: -50, security: 'WPA2/3'),
          WifiScanEntry(bssid: 'aa:bb:cc:dd:ee:02', ssid: 'B', hidden: false, freqMhz: 2437, channel: 6, band: '2g', signalDbm: -60, security: 'WPA2/3'),
        ],
        staleBssids: const {},
      );
      final fresh = WifiScanResult.parse('''{"schema":1,"ok":true,"iface":"wlp2s0","source":"iw-managed","count":2,"bss":[
        {"bssid":"aa:bb:cc:dd:ee:02","ssid":"B","hidden":false,"freq":2437,"channel":6,"band":"2g","signal":-55,"security":"WPA2/3"},
        {"bssid":"aa:bb:cc:dd:ee:03","ssid":"C","hidden":false,"freq":5180,"channel":36,"band":"5g","signal":-70,"security":"WPA2/3"}
      ]}''')!;
      final merged = WifiScanSnapshot.merge(fresh: fresh, previous: prev, now: DateTime(2026, 12, 25, 12, 1));
      expect(merged.entries.length, 3);
      expect(merged.source, 'iw-managed');
      expect(merged.staleBssids, {'aa:bb:cc:dd:ee:01'});
      expect(merged.freshCount, 2);
      expect(merged.staleCount, 1);
      expect(merged.isStale('aa:bb:cc:dd:ee:01'), isTrue);
      expect(merged.isStale('aa:bb:cc:dd:ee:02'), isFalse);
      expect(merged.entries.firstWhere((e) => e.bssid == 'aa:bb:cc:dd:ee:02').signalDbm, -55);
      expect(merged.entries.firstWhere((e) => e.bssid == 'aa:bb:cc:dd:ee:03').ssid, 'C');
    });
  });

  group('信道图坐标与布局纯函数', () {
    test('频段信道与归一化坐标', () {
      expect(kChannels24g.length, 13);
      expect(kChannels5g, [36, 40, 44, 48, 149, 153, 157, 161, 165]);
      expect(wifiSpectrumX('bg', 1), 0);
      expect(wifiSpectrumX('bg', 13), 1);
      expect(wifiSpectrumX('a', 36), 0);
      expect(wifiSpectrumX('a', 165), 1);
      expect(wifiSpectrumX('a', 6), isNull);
      expect(wifiSpectrumY(0), 0);
      expect(wifiSpectrumY(-50), 0.5);
      expect(wifiSpectrumY(-100), 1);
      expect(wifiSpectrumY(5), 0);
      expect(wifiSpectrumY(-120), 1);
    });

    test('频谱点按页签过滤、排序并标记上次遗留', () {
      final snap = WifiScanSnapshot(
        iface: 'wlp2s0',
        scannedAt: DateTime(2026, 12, 25, 12),
        entries: const [
          WifiScanEntry(bssid: 'aa:bb:cc:dd:ee:01', ssid: 'Old2g', hidden: false, freqMhz: 2437, channel: 6, band: '2g', signalDbm: -48, security: 'WPA2/3'),
          WifiScanEntry(bssid: 'aa:bb:cc:dd:ee:02', ssid: 'New2g', hidden: false, freqMhz: 2412, channel: 1, band: '2g', signalDbm: -70, security: 'WPA2/3'),
          WifiScanEntry(bssid: 'aa:bb:cc:dd:ee:03', ssid: 'Five', hidden: false, freqMhz: 5180, channel: 36, band: '5g', signalDbm: -52, security: 'WPA2/3'),
        ],
        staleBssids: const {'aa:bb:cc:dd:ee:01'},
      );
      final pts = wifiSpectrumPoints(chartBand: 'bg', snapshot: snap);
      expect(pts.length, 2);
      expect(pts.first.entry.ssid, 'Old2g');
      expect(pts.first.stale, isTrue);
      expect(pts.first.x, closeTo(5 / 12, 1e-9));
      expect(pts.first.y, closeTo(0.48, 1e-9));
      expect(pts.last.entry.ssid, 'New2g');
      expect(pts.last.stale, isFalse);
      expect(pts.last.x, 0);
      final five = wifiSpectrumPoints(chartBand: 'a', snapshot: snap);
      expect(five.length, 1);
      expect(five.first.entry.ssid, 'Five');
      expect(wifiSpectrumPoints(chartBand: 'bg', snapshot: null), isEmpty);
    });

    test('本机 AP 仅在其频段页签与合法信道显示', () {
      expect(wifiLocalApChannel(chartBand: 'bg', currentBand: 'bg', channel: 6), 6);
      expect(wifiLocalApChannel(chartBand: 'a', currentBand: 'bg', channel: 6), isNull);
      expect(wifiLocalApChannel(chartBand: 'a', currentBand: 'a', channel: 36), 36);
      expect(wifiLocalApChannel(chartBand: 'a', currentBand: 'a', channel: 14), isNull);
      expect(wifiLocalApChannel(chartBand: 'bg', currentBand: '', channel: 6), isNull);
      expect(wifiLocalApChannel(chartBand: 'bg', currentBand: 'bg', channel: null), isNull);
    });
  });
}
