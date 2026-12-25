import 'dart:convert';

/// 周边 Wi-Fi 扫描条目（ctl `wifi-scan`，脚本包 1.57.0+，只读）。
class WifiScanEntry {
  final String bssid;
  final String ssid;
  final bool hidden;
  final int freqMhz;
  final int channel;
  final String band; // 2g / 5g / 6g
  final int signalDbm;
  final String security;

  const WifiScanEntry({
    required this.bssid,
    required this.ssid,
    required this.hidden,
    required this.freqMhz,
    required this.channel,
    required this.band,
    required this.signalDbm,
    required this.security,
  });
}

/// ctl `wifi-scan` 的一次原始返回：成功带 entries，失败带 error/message。
class WifiScanResult {
  final bool ok;
  final String iface;
  final String source; // iw / iw-managed / nmcli
  final String error;
  final String message;
  final List<WifiScanEntry> entries;

  const WifiScanResult({
    required this.ok,
    this.iface = '',
    this.source = '',
    this.error = '',
    this.message = '',
    this.entries = const [],
  });

  static final RegExp _macRe = RegExp(r'^([0-9a-f]{2}:){5}[0-9a-f]{2}$');

  static int? _intOf(dynamic v) {
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  /// 解析脚本输出（单行 JSON；容许前后有无关文本，取首尾大括号）。
  static WifiScanResult? parse(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    dynamic decoded;
    try {
      decoded = jsonDecode(raw.substring(start, end + 1));
    } catch (_) {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    final ok = decoded['ok'] == true || (decoded['ok'] == null && decoded['bss'] is List);
    final error = (decoded['error'] ?? '').toString();
    final message = (decoded['message'] ?? '').toString();
    if (!ok) {
      return WifiScanResult(
        ok: false,
        error: error.isEmpty ? 'scan_failed' : error,
        message: message,
      );
    }
    final rawBss = decoded['bss'];
    if (rawBss is! List) {
      return const WifiScanResult(ok: false, error: 'bad_schema', message: '扫描结果格式异常');
    }
    final entries = <WifiScanEntry>[];
    for (final item in rawBss) {
      if (item is! Map) continue;
      final bssid = (item['bssid'] ?? '').toString().toLowerCase();
      if (!_macRe.hasMatch(bssid)) continue;
      final freq = _intOf(item['freq']) ?? 0;
      if (freq <= 0) continue;
      final signal = _intOf(item['signal']);
      if (signal == null) continue;
      final channelRaw = _intOf(item['channel']);
      final channel = (channelRaw != null && channelRaw > 0) ? channelRaw : wifiChannelFromFreq(freq);
      if (channel == null) continue;
      final bandRaw = (item['band'] ?? '').toString().toLowerCase();
      final band = bandRaw.isNotEmpty ? bandRaw : wifiBandFromFreq(freq);
      if (band.isEmpty) continue;
      final ssid = (item['ssid'] ?? '').toString().replaceAll('\x00', '').trim();
      final hidden = item['hidden'] == true || ssid.isEmpty;
      entries.add(WifiScanEntry(
        bssid: bssid,
        ssid: ssid,
        hidden: hidden,
        freqMhz: freq,
        channel: channel,
        band: band,
        signalDbm: signal,
        security: (item['security'] ?? '').toString(),
      ));
    }
    entries.sort((a, b) {
      final c = b.signalDbm.compareTo(a.signalDbm);
      return c != 0 ? c : a.bssid.compareTo(b.bssid);
    });
    return WifiScanResult(
      ok: true,
      iface: (decoded['iface'] ?? '').toString(),
      source: (decoded['source'] ?? '').toString().toLowerCase(),
      entries: entries,
    );
  }
}

/// 界面持有的扫描快照：新结果 + 上次扫描遗留（淡化显示）条目。
class WifiScanSnapshot {
  final String iface;
  final String source; // iw（不中断） / iw-managed（短暂切 AP） / nmcli（缓存兜底）
  final DateTime scannedAt;
  final List<WifiScanEntry> entries;
  final Set<String> staleBssids;

  const WifiScanSnapshot({
    required this.iface,
    this.source = '',
    required this.scannedAt,
    required this.entries,
    required this.staleBssids,
  });

  bool isStale(String bssid) => staleBssids.contains(bssid);

  int get freshCount => entries.where((e) => !staleBssids.contains(e.bssid)).length;
  int get staleCount => entries.length - freshCount;

  /// 合并新扫描结果：本次缺失的旧条目保留为「上次遗留」，由界面淡化。
  static WifiScanSnapshot merge({
    required WifiScanResult fresh,
    WifiScanSnapshot? previous,
    DateTime? now,
  }) {
    final freshIds = fresh.entries.map((e) => e.bssid).toSet();
    final staleEntries = <WifiScanEntry>[];
    final staleIds = <String>{};
    if (previous != null) {
      for (final e in previous.entries) {
        if (!freshIds.contains(e.bssid) && staleIds.add(e.bssid)) staleEntries.add(e);
      }
    }
    return WifiScanSnapshot(
      iface: fresh.iface,
      source: fresh.source,
      scannedAt: now ?? DateTime.now(),
      entries: [...fresh.entries, ...staleEntries],
      staleBssids: staleIds,
    );
  }
}

int? wifiChannelFromFreq(int freq) {
  if (freq == 2484) return 14;
  if (freq >= 2412 && freq <= 2472) return (freq - 2407) ~/ 5;
  if (freq >= 5000 && freq <= 5900) return (freq - 5000) ~/ 5;
  if (freq >= 5955 && freq <= 7115) return (freq - 5950) ~/ 5;
  return null;
}

String wifiBandFromFreq(int freq) {
  if (freq >= 2412 && freq <= 2484) return '2g';
  if (freq >= 5000 && freq <= 5900) return '5g';
  if (freq >= 5955 && freq <= 7115) return '6g';
  return '';
}
