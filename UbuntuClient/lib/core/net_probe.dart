// 连接探测（自动发现·轻量版）：本机网络 / 默认网关 / ARP 邻居 / TCP 22 + SSH banner。
// 只读、无副作用：只做本机查询与 TCP 连接/读 banner（不登录、不发应用数据）。
// 依据 PLAN-连接检测与自动发现-v1.md §3/§9。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 探测结论。
enum ProbeStatus { ok, refused, timeout, unreachable, error }

/// 候选来源（枚举顺序 = 优先级：history > known > gateway > arp）。
enum CandidateSource { history, known, gateway, arp }

String candidateSourceLabel(CandidateSource s) => switch (s) {
      CandidateSource.history => '上次地址',
      CandidateSource.known => '已信任主机',
      CandidateSource.gateway => '默认网关',
      CandidateSource.arp => '局域网邻居',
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
