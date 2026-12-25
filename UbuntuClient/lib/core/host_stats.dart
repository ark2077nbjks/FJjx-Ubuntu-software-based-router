/// 总览页的主机数据：一次 SSH 采集（AppState.hostProbeCommand）的解析结果。
///
/// 采集全部只读：/proc、free、df、thermal、band.env、systemctl is-active、
/// /sys/class/net、ping、ip neigh。
library;

import 'models.dart' show parseKeyValues;

/// /proc/net/dev 的一个网口计数（字节）。
class NetDevCounters {
  final int rx;
  final int tx;
  const NetDevCounters(this.rx, this.tx);
}

/// 物理网卡硬件信息（来自 `/sys/class/net/<n>`）。
class NicHw {
  final String name;
  final int? speedMbps; // 无线网卡读不到 → null
  final bool carrier; // 是否已插线 / 已关联
  const NicHw(this.name, this.speedMbps, this.carrier);
}

class HostStats {
  /// 与 AppState.hostProbeCommand 里 systemctl is-active 的顺序一一对应。
  static const List<String> unitNames = [
    'ua3f',
    'grayrouter-ctl.path',
    'grayrouter-watch.timer',
    'grayrouter-wanfail.timer',
    'grayrouter-beacon.timer',
    'grayrouter-audit.timer',
    'grayrouter-traffic.timer',
  ];

  final String hostname;
  final String osName;
  final String kernel;
  final double uptimeSec;
  final double load1;
  final double load5;
  final double load15;
  final int cores;
  final int memTotal;
  final int memUsed;
  final int memFree;
  final int memShared;
  final int memBuffCache;
  final int memAvail;
  final int swapTotal;
  final int swapUsed;
  final int swapFree;
  final int diskTotal;
  final int diskUsed;
  final int diskAvail;
  final double? tempC;
  final String band; // a = 5 GHz，g = 2.4 GHz，空 = 未知
  final int? channel;
  final Map<String, String> units; // systemd 单元 → active / inactive / …
  final Map<String, NicHw> nicHw; // 物理网卡名 → 硬件信息
  final Map<String, NetDevCounters> netDev;
  final double? pingMs; // null = 本次探测失败/未探测
  final bool pingTried;
  final int? clients; // 回退用：邻居表里有效状态(REACHABLE/DELAY/PROBE)的 192.168.x 设备数

  const HostStats({
    this.hostname = '',
    this.osName = '',
    this.kernel = '',
    this.uptimeSec = 0,
    this.load1 = 0,
    this.load5 = 0,
    this.load15 = 0,
    this.cores = 0,
    this.memTotal = 0,
    this.memUsed = 0,
    this.memFree = 0,
    this.memShared = 0,
    this.memBuffCache = 0,
    this.memAvail = 0,
    this.swapTotal = 0,
    this.swapUsed = 0,
    this.swapFree = 0,
    this.diskTotal = 0,
    this.diskUsed = 0,
    this.diskAvail = 0,
    this.tempC,
    this.band = '',
    this.channel,
    this.units = const {},
    this.nicHw = const {},
    this.netDev = const {},
    this.pingMs,
    this.pingTried = false,
    this.clients,
  });

  bool get pingOk => pingMs != null;

  int get unitsActive => units.values.where((v) => v == 'active').length;

  static HostStats parse(String text) {
    final sec = <String, List<String>>{};
    String? cur;
    for (final raw in text.split('\n')) {
      final t = raw.trim();
      if (t.startsWith('##')) {
        cur = t.substring(2).trim().toUpperCase();
        sec.putIfAbsent(cur, () => <String>[]);
        continue;
      }
      if (cur == null) continue;
      sec[cur]!.add(t);
    }
    List<String> s(String k) => sec[k] ?? const <String>[];

    // ---- META: 主机名 / OS=… / 内核 ----
    final meta = s('META');
    var hostname = '';
    var osName = '';
    var kernel = '';
    if (meta.isNotEmpty) hostname = meta.first;
    for (final l in meta) {
      if (l.startsWith('OS=')) osName = l.substring(3).trim();
    }
    if (meta.length >= 2 && !meta.last.startsWith('OS=')) kernel = meta.last;

    // ---- UPTIME: uptime idle / loadavg / nproc ----
    final upT = s('UPTIME').join(' ').split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    var uptime = 0.0;
    var l1 = 0.0, l5 = 0.0, l15 = 0.0;
    var cores = 1;
    if (upT.isNotEmpty) uptime = double.tryParse(upT[0]) ?? 0;
    if (upT.length >= 5) {
      l1 = double.tryParse(upT[2]) ?? 0;
      l5 = double.tryParse(upT[3]) ?? 0;
      l15 = double.tryParse(upT[4]) ?? 0;
    }
    if (upT.length >= 8) cores = int.tryParse(upT.last) ?? 1;

    // ---- MEM: Mem: total used free shared buff/cache available / Swap: … ----
    var memTotal = 0, memUsed = 0, memFree = 0, memShared = 0, memBuff = 0, memAvail = 0;
    var swapTotal = 0, swapUsed = 0, swapFree = 0;
    for (final l in s('MEM')) {
      final p = l.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
      if (p.isEmpty) continue;
      final nums = <int>[for (var i = 1; i < p.length; i++) int.tryParse(p[i]) ?? 0];
      if (p[0] == 'Mem:' && nums.length >= 6) {
        memTotal = nums[0];
        memUsed = nums[1];
        memFree = nums[2];
        memShared = nums[3];
        memBuff = nums[4];
        memAvail = nums[5];
      } else if (p[0] == 'Swap:' && nums.length >= 3) {
        swapTotal = nums[0];
        swapUsed = nums[1];
        swapFree = nums[2];
      }
    }

    // ---- DISK: fs size used avail N% mount ----
    final diskRe = RegExp(r'^(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s+\d+%\s+(.+)$');
    var diskTotal = 0, diskUsed = 0, diskAvail = 0;
    for (final l in s('DISK')) {
      final m = diskRe.firstMatch(l);
      if (m != null) {
        diskTotal = int.parse(m.group(2)!);
        diskUsed = int.parse(m.group(3)!);
        diskAvail = int.parse(m.group(4)!);
        break;
      }
    }

    // ---- TEMP: 毫摄氏度，取最高一路 ----
    double? tempC;
    for (final l in s('TEMP')) {
      final v = int.tryParse(l);
      if (v != null && v > 0) {
        final c = v / 1000.0;
        if (tempC == null || c > tempC) tempC = c;
      }
    }

    // ---- BAND: BAND=a / CH=36 ----
    final bandKv = parseKeyValues(s('BAND').join('\n'));
    final band = bandKv['BAND'] ?? '';
    final channel = int.tryParse(bandKv['CH'] ?? '');

    // ---- UNITS: systemctl is-active 的输出按 unitNames 顺序对齐 ----
    final tok = s('UNITS').join(' ').split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    final units = <String, String>{};
    for (var i = 0; i < tok.length && i < unitNames.length; i++) {
      units[unitNames[i]] = tok[i];
    }

    // ---- NICS: name|speed|carrier（只含 /sys/class/net/<n>/device 存在的物理网卡）----
    final nicHw = <String, NicHw>{};
    for (final l in s('NICS')) {
      final p = l.split('|');
      if (p.length < 3) continue;
      final name = p[0].trim();
      if (name.isEmpty) continue;
      final sp = int.tryParse(p[1].trim());
      nicHw[name] = NicHw(name, (sp != null && sp > 0) ? sp : null, p[2].trim() == '1');
    }

    // ---- NETDEV ----
    final netDev = parseNetDevLines(s('NETDEV'));

    // ---- PING ----
    final pingTried = sec.containsKey('PING');
    double? pingMs;
    for (final l in s('PING')) {
      if (l.isEmpty) continue;
      pingMs = double.tryParse(l);
      break;
    }

    // ---- CLIENTS ----
    int? clients;
    for (final l in s('CLIENTS')) {
      if (l.isEmpty) continue;
      clients = int.tryParse(l);
      break;
    }

    return HostStats(
      hostname: hostname,
      osName: osName,
      kernel: kernel,
      uptimeSec: uptime,
      load1: l1,
      load5: l5,
      load15: l15,
      cores: cores,
      memTotal: memTotal,
      memUsed: memUsed,
      memFree: memFree,
      memShared: memShared,
      memBuffCache: memBuff,
      memAvail: memAvail,
      swapTotal: swapTotal,
      swapUsed: swapUsed,
      swapFree: swapFree,
      diskTotal: diskTotal,
      diskUsed: diskUsed,
      diskAvail: diskAvail,
      tempC: tempC,
      band: band,
      channel: channel,
      units: units,
      nicHw: nicHw,
      netDev: netDev,
      pingMs: pingMs,
      pingTried: pingTried,
      clients: clients,
    );
  }
}

/// 解析 /proc/net/dev 文本 → 网口 → (rx, tx) 字节计数。
Map<String, NetDevCounters> parseNetDev(String text) => parseNetDevLines(text.split('\n'));

Map<String, NetDevCounters> parseNetDevLines(Iterable<String> lines) {
  final out = <String, NetDevCounters>{};
  for (final raw in lines) {
    final l = raw.trim();
    final i = l.indexOf(':');
    if (i <= 0) continue;
    final name = l.substring(0, i).trim();
    final p = l.substring(i + 1).trim().split(RegExp(r'\s+'));
    if (name.isEmpty || p.length < 16) continue;
    final rx = int.tryParse(p[0]);
    final tx = int.tryParse(p[8]);
    if (rx == null || tx == null) continue;
    out[name] = NetDevCounters(rx, tx);
  }
  return out;
}
