import 'wifi_scan.dart';

/// 频段可选信道（与无线页切换信道、OpenWrt 信道图保持同一组）。
const List<int> kChannels5g = [36, 40, 44, 48, 149, 153, 157, 161, 165];
const List<int> kChannels24g = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13];

/// 频谱图纵轴：0 dBm 在顶部，-100 dBm 在底部。
const double kWifiRssiCeiling = 0;
const double kWifiRssiFloor = -100;

List<int> wifiSpectrumChannels(String chartBand) =>
    chartBand == 'bg' ? kChannels24g : kChannels5g;

String wifiEntryBandForChart(String chartBand) => chartBand == 'bg' ? '2g' : '5g';

/// 信道在横轴上的归一化位置（0..1，最弱信号/无对应信道时为 null）。
double? wifiSpectrumX(String chartBand, int channel) {
  final list = wifiSpectrumChannels(chartBand);
  final i = list.indexOf(channel);
  if (i < 0) return null;
  return list.length <= 1 ? 0.5 : i / (list.length - 1);
}

/// 信号强度在纵轴上的归一化位置：0=顶部（0 dBm），1=底部（-100 dBm）。
double wifiSpectrumY(int signalDbm) {
  final clamped = signalDbm.clamp(kWifiRssiFloor.toInt(), kWifiRssiCeiling.toInt());
  return -clamped / (kWifiRssiCeiling - kWifiRssiFloor);
}

class WifiSpectrumPoint {
  final WifiScanEntry entry;
  final double x;
  final double y;
  final bool stale;

  const WifiSpectrumPoint({
    required this.entry,
    required this.x,
    required this.y,
    required this.stale,
  });
}

/// 给定频段页签的周边网络散点（含上次遗留标记）；按信号从强到弱排序。
List<WifiSpectrumPoint> wifiSpectrumPoints({
  required String chartBand,
  required WifiScanSnapshot? snapshot,
}) {
  if (snapshot == null) return const [];
  final target = wifiEntryBandForChart(chartBand);
  final out = <WifiSpectrumPoint>[];
  for (final e in snapshot.entries) {
    if (e.band != target) continue;
    final x = wifiSpectrumX(chartBand, e.channel);
    if (x == null) continue;
    out.add(WifiSpectrumPoint(
      entry: e,
      x: x,
      y: wifiSpectrumY(e.signalDbm),
      stale: snapshot.isStale(e.bssid),
    ));
  }
  out.sort((a, b) {
    final c = b.entry.signalDbm.compareTo(a.entry.signalDbm);
    return c != 0 ? c : a.entry.bssid.compareTo(b.entry.bssid);
  });
  return out;
}

/// 本机 AP 是否落在当前页签的横轴上；是则返回信道号。
int? wifiLocalApChannel({
  required String chartBand,
  required String currentBand,
  required int? channel,
}) {
  if (channel == null) return null;
  final normalized = currentBand == 'a'
      ? 'a'
      : ((currentBand == 'bg' || currentBand == 'g') ? 'bg' : '');
  if (normalized.isEmpty || normalized != chartBand) return null;
  return wifiSpectrumChannels(chartBand).contains(channel) ? channel : null;
}
