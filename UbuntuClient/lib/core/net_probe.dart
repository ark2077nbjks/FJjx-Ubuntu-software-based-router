// 连接探测（自动发现）：本机网络 / 默认网关 / ARP 邻居 / mDNS / 局域网扫描 / TCP 22 + SSH banner。
// 只读、无副作用：只做本机查询、组播查询与 TCP 连接/读 banner（不登录、不发应用数据）。
// 依据 PLAN-连接检测与自动发现-v1.md §3/§9，P2 见 §11。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:multicast_dns/multicast_dns.dart';

/// 探测结论。
enum ProbeStatus { ok, refused, timeout, unreachable, error }

/// 候选来源（枚举顺序 = 优先级：history > known > gateway > arp > mdns > scan）。
enum CandidateSource { history, known, gateway, arp, mdns, scan }

String candidateSourceLabel(CandidateSource s) => switch (s) {
      CandidateSource.history => '上次地址',
      CandidateSource.known => '已信任主机',
      CandidateSource.gateway => '默认网关',
      CandidateSource.arp => '局域网邻居',
      CandidateSource.mdns => 'mDNS 服务',
      CandidateSource.scan => '局域网扫描',
    };

class LocalNet {
  final List<String> addresses; // 非回环 IPv4
  final String? gateway;
  const LocalNet({this.addresses = const [], this.gateway});
  bool get hasLan => addresses.isNotEmpty;
}

class ProbeResult {
  final String host;
  final int port;
  final ProbeStatus status;
  final int latencyMs;
  final String banner; // SSH 首行 banner（可能为空）
  final String detail;
  const ProbeResult({
    required this.host,
    required this.port,
    required this.status,
    this.latencyMs = 0,
    this.banner = '',
    this.detail = '',
  });

  bool get ok => status == ProbeStatus.ok;
  bool get isUbuntu => banner.contains('Ubuntu');

  /// 状态短标签（给候选列表用）。
  String get statusText => switch (status) {
        ProbeStatus.ok => '$latencyMs ms',
        ProbeStatus.refused => '22 端口未开 SSH',
        ProbeStatus.timeout => '超时（不通）',
        ProbeStatus.unreachable => '不可达',
        ProbeStatus.error => '错误',
      };
}

class CandidateSeed {
  final String host;
  final int port;
  final CandidateSource source;
  const CandidateSeed({required this.host, required this.port, required this.source});
}

class NetCandidate {
  final CandidateSeed seed;
  final ProbeResult probe;
  final bool known; // known_hosts.json 里有它的指纹
  const NetCandidate({required this.seed, required this.probe, required this.known});
  String get host => seed.host;
  int get port => seed.port;
  CandidateSource get source => seed.source;
}

/// 错误分类（纯函数，单测）：耗时/文本/errno 三合一。
/// Windows WSA: 10060 超时 / 10061 拒绝 / 10065、10051 不可达；Linux errno: 110 / 111 / 113 / 101。
ProbeStatus classifyProbeError({int code = 0, String message = '', bool timedOut = false}) {
  final m = message.toLowerCase();
  if (timedOut || m.contains('timed out') || m.contains('timeout') || code == 10060 || code == 110) {
    return ProbeStatus.timeout;
  }
  if (m.contains('refused') || code == 10061 || code == 111) return ProbeStatus.refused;
  if (m.contains('unreachable') || code == 10065 || code == 10051 || code == 113 || code == 101) {
    return ProbeStatus.unreachable;
  }
  return ProbeStatus.error;
}

final RegExp _ipv4Re = RegExp(r'\b(\d{1,3}(?:\.\d{1,3}){3})\b');

bool _validIpv4(String s) {
  final p = s.split('.');
  if (p.length != 4) return false;
  for (final x in p) {
    final n = int.tryParse(x);
    if (n == null || n < 0 || n > 255) return false;
  }
  return true;
}

/// 从文本里取第一个合法 IPv4（找不到 → null）。
String? firstIpv4(String text) {
  for (final m in _ipv4Re.allMatches(text)) {
    final s = m.group(1)!;
    if (_validIpv4(s)) return s;
  }
  return null;
}

/// 解析 ARP 表输出里的主机 IP（Windows `arp -a` / Linux `arp -an` 通用）。
/// 只看带 MAC 地址的行（跳过 `Interface: 本机IP` 这类表头），并过滤广播/网络/组播地址。
List<String> parseArpIps(String out) {
  final seen = <String>{};
  final res = <String>[];
  final macRe = RegExp(r'(?:[0-9a-fA-F]{2}[:-]){5}[0-9a-fA-F]{2}');
  for (final line in out.split('\n')) {
    if (!macRe.hasMatch(line)) continue;
    for (final m in _ipv4Re.allMatches(line)) {
      final s = m.group(1)!;
      if (!_validIpv4(s)) continue;
      final parts = s.split('.');
      final last = int.parse(parts.last);
      final first = int.parse(parts.first);
      if (last == 255 || last == 0 || first >= 224) continue; // 广播/网络/组播
      if (seen.add(s)) res.add(s);
    }
  }
  return res;
}

/// 候选合并：按 host:port 去重，保留更高优先级的来源（顺序稳定）。
List<CandidateSeed> mergeCandidateSeeds(Iterable<CandidateSeed> seeds) {
  final index = <String, int>{};
  final out = <CandidateSeed>[];
  for (final s in seeds) {
    final key = '${s.host}:${s.port}';
    final i = index[key];
    if (i == null) {
      index[key] = out.length;
      out.add(s);
    } else if (s.source.index < out[i].source.index) {
      out[i] = s;
    }
  }
  out.sort((a, b) => a.source.index.compareTo(b.source.index));
  return out;
}

/// 本机非回环 IPv4（`NetworkInterface.list`）。
Future<List<String>> readLocalAddresses() async {
  final out = <String>[];
  try {
    for (final it in await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false)) {
      for (final a in it.addresses) {
        if (!a.isLoopback && !a.address.startsWith('169.254.')) out.add(a.address);
      }
    }
  } catch (_) {}
  return out;
}

/// 默认网关：Windows 用 PowerShell `Get-NetRoute`（字段稳定、不受系统语言影响）；Linux/macOS 用 route 命令。
Future<String?> readDefaultGateway() async {
  try {
    if (Platform.isWindows) {
      final r = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        "(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1).NextHop",
      ], stdoutEncoding: utf8).timeout(const Duration(seconds: 4));
      return firstIpv4('${r.stdout}');
    }
    if (Platform.isLinux) {
      final r = await Process.run('ip', ['route', 'show', 'default']).timeout(const Duration(seconds: 4));
      final m = RegExp(r'default via (\d+\.\d+\.\d+\.\d+)').firstMatch('${r.stdout}');
      return m?.group(1);
    }
    if (Platform.isMacOS) {
      final r = await Process.run('route', ['-n', 'get', 'default']).timeout(const Duration(seconds: 4));
      final m = RegExp(r'gateway:\s*(\d+\.\d+\.\d+\.\d+)').firstMatch('${r.stdout}');
      return m?.group(1);
    }
  } catch (_) {}
  return null;
}

/// ARP 邻居表（0 个包；系统自带的 `arp -a`）。
Future<List<String>> readArpHosts() async {
  try {
    final r = await Process.run('arp', ['-a'], stdoutEncoding: systemEncoding).timeout(const Duration(seconds: 4));
    return parseArpIps('${r.stdout}');
  } catch (_) {
    return const [];
  }
}

/// 本机网络：非回环 IPv4 + 默认网关。
Future<LocalNet> readLocalNetwork() async {
  final res = await Future.wait([readLocalAddresses(), readDefaultGateway()]);
  return LocalNet(addresses: res[0] as List<String>, gateway: res[1] as String?);
}

/// 单个候选验证：TCP 连 port（默认 2s 超时）→ 成功则读 SSH banner（首行，≤800ms）。
Future<ProbeResult> probeHost(String host, int port, {Duration timeout = const Duration(seconds: 2)}) async {
  final sw = Stopwatch()..start();
  Socket? sock;
  try {
    sock = await Socket.connect(host, port, timeout: timeout);
    var banner = '';
    try {
      final data = await sock.first.timeout(const Duration(milliseconds: 800));
      banner = utf8.decode(data, allowMalformed: true).split(RegExp(r'[\r\n]+')).first.trim();
    } catch (_) {}
    return ProbeResult(host: host, port: port, status: ProbeStatus.ok, latencyMs: sw.elapsedMilliseconds, banner: banner);
  } on TimeoutException catch (e) {
    return ProbeResult(host: host, port: port, status: ProbeStatus.timeout, latencyMs: sw.elapsedMilliseconds, detail: '$e');
  } on SocketException catch (e) {
    final msg = '${e.message} ${e.osError?.message ?? ''}';
    final st = classifyProbeError(code: e.osError?.errorCode ?? 0, message: msg);
    return ProbeResult(host: host, port: port, status: st, latencyMs: sw.elapsedMilliseconds, detail: msg.trim());
  } catch (e) {
    return ProbeResult(host: host, port: port, status: ProbeStatus.error, latencyMs: sw.elapsedMilliseconds, detail: '$e');
  } finally {
    sock?.destroy();
  }
}

// ---------- 局域网扫描（用户点「扫描局域网」才跑；只 TCP 22 + banner，不登录） ----------

/// IPv4 → 32 位整数；非法 → null。
int? ipv4ToInt(String ip) {
  final p = ip.trim().split('.');
  if (p.length != 4) return null;
  var v = 0;
  for (final x in p) {
    final n = int.tryParse(x);
    if (n == null || n < 0 || n > 255) return null;
    v = (v << 8) | n;
  }
  return v;
}

String _intToIpv4(int v) =>
    '${(v >> 24) & 255}.${(v >> 16) & 255}.${(v >> 8) & 255}.${v & 255}';

/// 私有 IPv4（RFC1918）：10/8、172.16/12、192.168/16。
bool isPrivateIpv4(String ip) {
  final v = ipv4ToInt(ip);
  if (v == null) return false;
  final a = (v >> 24) & 255;
  final b = (v >> 16) & 255;
  if (a == 10) return true;
  if (a == 172 && b >= 16 && b <= 31) return true;
  if (a == 192 && b == 168) return true;
  return false;
}

/// 扫描主机列表：按本机地址 + 掩码前缀枚举（不含网络号 / 广播号 / 自身）。
/// 前缀小于 24 → 收敛到本机所在 /24（避免 /16 扫 6 万多个地址）；大于 30 → 按 /30。
List<String> subnetHosts(String ip, {int prefix = 24, String? excludeIp}) {
  final v = ipv4ToInt(ip);
  if (v == null) return const [];
  final p = prefix < 24 ? 24 : (prefix > 30 ? 30 : prefix);
  final mask = (0xFFFFFFFF << (32 - p)) & 0xFFFFFFFF;
  final base = v & mask;
  final size = 1 << (32 - p);
  final skip = excludeIp == null ? null : ipv4ToInt(excludeIp);
  final out = <String>[];
  for (var i = 1; i < size - 1; i++) {
    final x = base + i;
    if (skip != null && x == skip) continue;
    out.add(_intToIpv4(x));
  }
  return out;
}

/// 选扫描用的本机地址：优先和网关同 /24 的私网地址；否则第一个私网地址；没有 → null。
String? pickScanAddress(List<String> addresses, {String? gateway}) {
  final priv = addresses.where(isPrivateIpv4).toList();
  if (priv.isEmpty) return null;
  final gw = gateway == null ? null : ipv4ToInt(gateway);
  if (gw != null) {
    final g24 = gw & 0xFFFFFF00;
    for (final a in priv) {
      final v = ipv4ToInt(a);
      if (v != null && (v & 0xFFFFFF00) == g24) return a;
    }
  }
  return priv.first;
}

/// 读本机某地址的掩码前缀长度（Windows PowerShell / Linux ip；失败 → 24）。
Future<int> readPrefixLength(String ip) async {
  try {
    if (Platform.isWindows) {
      final r = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        "(Get-NetIPAddress -AddressFamily IPv4 -IPAddress '$ip' -ErrorAction SilentlyContinue | Select-Object -First 1).PrefixLength",
      ], stdoutEncoding: utf8).timeout(const Duration(seconds: 4));
      final n = int.tryParse('${r.stdout}'.trim());
      if (n != null && n >= 8 && n <= 32) return n;
    } else if (Platform.isLinux) {
      final r = await Process.run('ip', ['-o', '-f', 'inet', 'addr', 'show'], stdoutEncoding: utf8)
          .timeout(const Duration(seconds: 4));
      final m = RegExp('inet ${RegExp.escape(ip)}/(\\d+)').firstMatch('${r.stdout}');
      final n = int.tryParse(m?.group(1) ?? '');
      if (n != null && n >= 8 && n <= 32) return n;
    }
  } catch (_) {}
  return 24;
}

/// 局域网扫描：对 hosts 逐个 TCP connect + 读 banner（复用 [probeHost]；只读、不登录）。
/// 并发上限 [concurrency]，单主机 [timeout]；[onProgress] 报进度；[isCancelled] 为真 → 提前停。
/// [probe] 可注入（单测用，默认 [probeHost]）。只返回 TCP 通了的（probe.ok）。
Future<List<ProbeResult>> scanSubnet({
  required List<String> hosts,
  required int port,
  int concurrency = 24,
  Duration timeout = const Duration(milliseconds: 500),
  void Function(int done, int total)? onProgress,
  bool Function()? isCancelled,
  Future<ProbeResult> Function(String host, int port, Duration timeout)? probe,
}) async {
  final results = <ProbeResult>[];
  if (hosts.isEmpty) return results;
  final probeFn = probe ?? (String h, int p, Duration t) => probeHost(h, p, timeout: t);
  final n = concurrency < 1 ? 1 : concurrency;
  var next = 0;
  var done = 0;
  Future<void> worker() async {
    while (true) {
      if (isCancelled?.call() ?? false) return;
      final i = next++;
      if (i >= hosts.length) return;
      final r = await probeFn(hosts[i], port, timeout);
      done++;
      if (r.ok) results.add(r);
      onProgress?.call(done, hosts.length);
      if (isCancelled?.call() ?? false) return;
    }
  }

  await Future.wait(List.generate(n < hosts.length ? n : hosts.length, (_) => worker()));
  results.sort((a, b) =>
      (ipv4ToInt(a.host) ?? 0x7FFFFFFF).compareTo(ipv4ToInt(b.host) ?? 0x7FFFFFFF));
  return results;
}

// ---------- mDNS 浏览（用户打开连接页 / 重新查找时顺带跑；只读、静默失败） ----------

/// mDNS 服务类型白名单（RFC 6763 命名；要支持新服务在这里加一行）。
const List<String> mdnsServiceTypes = ['_grayrouter._tcp', '_ssh._tcp', '_workstation._tcp'];

/// mDNS 浏览：白名单服务类型 → PTR → SRV（端口 / 目标）→ A（IPv4）→ 候选 seed。
/// 各服务类型并发查询、共用一个总预算（到点 client.stop() 收尾）；
/// 组播被挡 / 平台不支持 / 超时 → 返回已收到的（可能为空），不抛错。
Future<List<CandidateSeed>> mdnsSeeds({Duration timeout = const Duration(milliseconds: 1800)}) async {
  final out = <CandidateSeed>[];
  final seen = <String>{};
  final client = MDnsClient();
  Timer? killer;
  try {
    // Windows：默认会连 loopback 一起 joinMulticast → 抛 errno 10042（WSAENOPROTOOPT）；
    // 只列真实网卡（不含 loopback），实测可正常收 mDNS 响应。
    await client
        .start(interfacesFactory: (type) => NetworkInterface.list(type: type, includeLoopback: false))
        .timeout(timeout);
    // 注意：lookup 流不会因为收到响应就结束（要等它自己的 5s 计时器），
    // 所以总预算到了就直接 stop()（会 close 所有 pending 流），不能只靠 Stream.timeout。
    killer = Timer(timeout, () {
      try {
        client.stop();
      } catch (_) {}
    });
    // 各类型并发查询（顺序查的话，第一个没响应就把总预算耗光了，后面的类型永远轮不到）。
    await Future.wait([
      for (final type in mdnsServiceTypes) _mdnsBrowseType(client, type, out, seen),
    ]);
  } catch (_) {
    // start 失败（无组播 / 无网卡）→ 静默跳过
  } finally {
    killer?.cancel();
    try {
      client.stop();
    } catch (_) {}
  }
  return out;
}

Future<void> _mdnsBrowseType(
  MDnsClient client,
  String type,
  List<CandidateSeed> out,
  Set<String> seen,
) async {
  try {
    final ptrs = client.lookup<PtrResourceRecord>(ResourceRecordQuery.serverPointer('$type.local'));
    await for (final ptr in ptrs) {
      if (ptr.domainName.isEmpty) continue;
      try {
        final srv =
            await client.lookup<SrvResourceRecord>(ResourceRecordQuery.service(ptr.domainName)).first;
        if (srv.port <= 0 || srv.port > 65535) continue;
        final ip = await client
            .lookup<IPAddressResourceRecord>(ResourceRecordQuery.addressIPv4(srv.target))
            .first;
        final host = ip.address.address;
        if (!_validIpv4(host)) continue;
        final key = '$host:${srv.port}';
        if (seen.add(key)) {
          out.add(CandidateSeed(host: host, port: srv.port, source: CandidateSource.mdns));
        }
      } catch (_) {}
    }
  } catch (_) {}
}
