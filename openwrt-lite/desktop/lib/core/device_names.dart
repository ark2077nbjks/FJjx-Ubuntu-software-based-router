// 连接设备显示名（0.9.2）：纯 Dart UDP PTR 反查 + 名字清洗 + 内存缓存 + 展示优先级。
//
// 背景（详见 GrayRouter-连接设备名显示方案.md v3.2）：
// - AP 模式下路由器 devices() 的 hostname 只取 /tmp/dhcp.leases，通常为 "-"；
// - 唯一普遍有效的名字源是上级网关 DNS 的反向解析（PTR）：网关 .1 实测 1–13ms 回真名或 "bogon"；
// - 本文件只产生展示用名字，结果不进任何业务逻辑；不发额外 SSH 命令、不新增依赖、不落在盘上。
//
// 健壮性：解析器防指针环/越界/超长；名字经清洗（控制符/零宽/双向符/bogon/自身 IP/.lan 等）；
// 缓存键绑定 (ip, mac) 防 IP 复用串名；任何异常都吞掉，不打扰 UI。
import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'models.dart';

/// 名字来源（展示优先级从高到低；0.9.2 只会产生 [ptr]，其余为后续版本留位）。
enum DeviceNameSource { alias, lease, hints, ptr, vendor }

/// 一条可展示的设备名记录。
class DeviceName {
  final String name;
  final DeviceNameSource source;
  final DateTime checkedAt;
  DeviceName({required this.name, required this.source, required this.checkedAt});
}

const Set<String> _kBadNames = <String>{
  'bogon',
  'localhost',
  'localhost.localdomain',
  'ip6-localhost',
  'ip6-loopback',
  'broadcasthost',
  'local',
};

/// 名字清洗：返回 null 表示「确认无名字」（按负缓存处理）。
String? sanitizePtrName(String raw, String ip) {
  var s = raw.trim();
  while (s.endsWith('.')) {
    s = s.substring(0, s.length - 1).trimRight();
  }
  if (s.isEmpty) return null;
  // 去控制字符（C0/C1）、零宽字符、双向控制符
  final buf = StringBuffer();
  for (final r in s.runes) {
    if (r <= 0x1F || (r >= 0x7F && r <= 0x9F)) continue;
    if (r >= 0x200B && r <= 0x200D) continue;
    if (r == 0xFEFF) continue;
    if (r >= 0x202A && r <= 0x202E) continue;
    if (r >= 0x2066 && r <= 0x2069) continue;
    buf.writeCharCode(r);
  }
  s = buf.toString().trim();
  if (s.isEmpty) return null;
  // 折叠连续空白
  s = s.replaceAll(RegExp(r'\s+'), ' ');
  // 去掉 .lan 后缀（OpenWrt expandhosts 可能返回 host.lan），只去一层且剩余非空
  if (s.length > 4 && s.toLowerCase().endsWith('.lan')) {
    final cut = s.substring(0, s.length - 4).trim();
    if (cut.isNotEmpty) s = cut;
  }
  if (s.isEmpty) return null;
  final low = s.toLowerCase();
  if (s == ip.trim()) return null;
  if (_kBadNames.contains(low)) return null;
  if (low.endsWith('.in-addr.arpa')) return null;
  // 只剩标点或空白 → 拒绝
  if (s.replaceAll(RegExp(r'[.\-_\s]'), '').isEmpty) return null;
  final runes = s.runes.toList(growable: false);
  if (runes.length > 32) {
    s = '${String.fromCharCodes(runes.take(32))}…';
  }
  return s;
}

/// 与路由器同网段的网关 `.1` + 路由器自身（去重）作为 DNS 候选；host 不是合法 IPv4 时返回空。
List<InternetAddress> dnsCandidates(String host) {
  final parsed = InternetAddress.tryParse(host.trim());
  if (parsed == null || parsed.type != InternetAddressType.IPv4) {
    return const <InternetAddress>[];
  }
  final b = parsed.rawAddress;
  final gw = InternetAddress.tryParse('${b[0]}.${b[1]}.${b[2]}.1');
  if (gw == null) return <InternetAddress>[parsed];
  if (gw.address == parsed.address) return <InternetAddress>[gw];
  return <InternetAddress>[gw, parsed];
}

/// 构造 DNS PTR 查询（RD=1，QD=1，QTYPE=12，QCLASS=1）。见方案 §4.3 golden 向量。
Uint8List buildPtrQuery(String ip, int txid) {
  final parts = ip.trim().split('.');
  if (parts.length != 4) {
    throw FormatException('invalid IPv4: $ip');
  }
  final octets = <int>[];
  for (final p in parts) {
    final v = int.tryParse(p);
    if (v == null || v < 0 || v > 255) {
      throw FormatException('invalid IPv4: $ip');
    }
    octets.add(v);
  }
  final b = BytesBuilder(copy: false);
  b.addByte((txid >> 8) & 0xFF);
  b.addByte(txid & 0xFF);
  b.addByte(0x01); // flags: RD
  b.addByte(0x00);
  b.addByte(0x00);
  b.addByte(0x01); // QDCOUNT = 1
  b.addByte(0x00);
  b.addByte(0x00); // ANCOUNT
  b.addByte(0x00);
  b.addByte(0x00); // NSCOUNT
  b.addByte(0x00);
  b.addByte(0x00); // ARCOUNT
  void label(String text) {
    final codes = text.codeUnits;
    b.addByte(codes.length);
    b.add(codes);
  }

  for (final o in octets.reversed) {
    label(o.toString());
  }
  label('in-addr');
  label('arpa');
  b.addByte(0);
  b.addByte(0x00);
  b.addByte(0x0C); // QTYPE = PTR
  b.addByte(0x00);
  b.addByte(0x01); // QCLASS = IN
  return b.toBytes();
}

class _Name {
  final String name;
  final int next;
  const _Name(this.name, this.next);
}

_Name? _readName(Uint8List d, int start) {
  final labels = <String>[];
  var off = start;
  var next = -1;
  var jumps = 0;
  var total = 0;
  while (true) {
    if (off < 0 || off >= d.length) return null;
    final len = d[off];
    if (len == 0) {
      if (next < 0) next = off + 1;
      break;
    }
    if ((len & 0xC0) == 0xC0) {
      if (off + 1 >= d.length) return null;
      final ptr = ((len & 0x3F) << 8) | d[off + 1];
      if (ptr >= d.length) return null;
      if (next < 0) next = off + 2;
      if (++jumps > 16) return null;
      off = ptr;
      continue;
    }
    if ((len & 0xC0) != 0) return null;
    if (off + 1 + len > d.length) return null;
    total += len + 1;
    if (total > 255) return null;
    labels.add(String.fromCharCodes(d, off + 1, off + 1 + len));
    off += 1 + len;
  }
  return _Name(labels.join('.'), next);
}

int _u16(Uint8List d, int o) => (d[o] << 8) | d[o + 1];

/// 解析 PTR 应答：校验 ID/QR/TC/rcode，跳过问题段，按 RDLENGTH 推进遍历回答，
/// 只认 type=12(PTR) && class=1(IN)；失败/无 PTR 返回 null（不抛异常）。
String? parsePtrResponse(Uint8List d, int txid) {
  if (d.length < 12) return null;
  if (_u16(d, 0) != txid) return null;
  final flags = _u16(d, 2);
  if ((flags & 0x8000) == 0) return null; // QR 必须为 1
  if ((flags & 0x0200) != 0) return null; // TC 截断丢弃
  if ((flags & 0x000F) != 0) return null; // RCODE != 0
  final qd = _u16(d, 4);
  final an = _u16(d, 6);
  var off = 12;
  for (var i = 0; i < qd; i++) {
    final n = _readName(d, off);
    if (n == null) return null;
    off = n.next;
    if (off + 4 > d.length) return null;
    off += 4; // QTYPE + QCLASS
  }
  for (var i = 0; i < an; i++) {
    final n = _readName(d, off);
    if (n == null) return null;
    off = n.next;
    if (off + 10 > d.length) return null;
    final type = _u16(d, off);
    final cls = _u16(d, off + 2);
    final rdlen = _u16(d, off + 8);
    final rdataStart = off + 10;
    if (rdataStart + rdlen > d.length) return null;
    if (type == 12 && cls == 1) {
      final rn = _readName(d, rdataStart);
      if (rn == null) return null;
      return rn.name;
    }
    off = rdataStart + rdlen;
  }
  return null;
}

bool _isUsableIpv4(String ip) {
  final a = InternetAddress.tryParse(ip.trim());
  if (a == null || a.type != InternetAddressType.IPv4) return false;
  final b = a.rawAddress;
  if (b.length != 4) return false;
  if (b[0] == 0) return false; // 0.0.0.0/8
  if (b[0] == 127) return false; // loopback
  if (b[0] >= 224) return false; // multicast + reserved
  if (b[0] == 169 && b[1] == 254) return false; // link-local
  if (b[3] == 255) return false; // 粗略排除 /24 广播
  return true;
}

bool _hasLeaseName(LanDevice d) {
  final h = d.hostname.trim();
  return h.isNotEmpty && h != '-';
}

class _Job {
  final String ip;
  final String mac;
  final String key;
  final int epoch;
  _Job(this.ip, this.mac, this.key, this.epoch);
}

class _CacheEntry {
  final String mac;
  final String? rawName;
  final String? cleanName;
  final DeviceNameSource? source;
  final DateTime checkedAt;
  final bool negative;
  const _CacheEntry({
    required this.mac,
    required this.rawName,
    required this.cleanName,
    required this.source,
    required this.checkedAt,
    required this.negative,
  });
}

/// 设备名字簿：后台执行 UDP PTR 反查，写入内存 LRU 缓存；只在结果变化时合并通知监听者。
class DeviceNameBook extends ChangeNotifier {
  final int port;
  final Duration udpTimeout;
  final Duration positiveTtl;
  final Duration negativeTtl;
  final int maxWorkers;
  final int maxCacheEntries;
  final Duration notifyDebounce;
  final List<InternetAddress> Function(String host) _serverResolver;
  final DateTime Function() _clock;
  final Random _rng = Random();
  final LinkedHashMap<String, _CacheEntry> _cache = LinkedHashMap<String, _CacheEntry>();
  final ListQueue<_Job> _pending = ListQueue<_Job>();
  final Set<String> _queuedKeys = <String>{};
  final Map<String, _Job> _inFlight = <String, _Job>{};
  Map<String, String> _wanted = <String, String>{};
  List<InternetAddress> _servers = const <InternetAddress>[];
  int _activeWorkers = 0;
  int _epoch = 0;
  Timer? _notifyTimer;
  bool _disposed = false;

  DeviceNameBook({
    this.port = 53,
    this.udpTimeout = const Duration(milliseconds: 800),
    this.positiveTtl = const Duration(minutes: 30),
    this.negativeTtl = const Duration(minutes: 5),
    this.maxWorkers = 4,
    this.maxCacheEntries = 512,
    this.notifyDebounce = const Duration(milliseconds: 120),
    List<InternetAddress> Function(String host)? serverResolver,
    DateTime Function()? clock,
  })  : _serverResolver = serverResolver ?? dnsCandidates,
        _clock = clock ?? DateTime.now;

  /// 后台同步当前设备表（调用方不 await；内部吞掉所有异常）。
  /// 只给 hostname 为空/`-` 且 IP 合法的设备安排反查；缓存/在途去重；过期重查。
  Future<void> sync(List<LanDevice> devices, String routerHost) {
    if (_disposed) return Future<void>.value();
    final wanted = <String, String>{};
    for (final d in devices) {
      if (!_isUsableIpv4(d.ip)) continue;
      if (_hasLeaseName(d)) continue;
      final mac = d.mac.trim().toLowerCase();
      if (mac.isEmpty) continue;
      wanted[d.ip.trim()] = mac;
    }
    _wanted = wanted;
    _cache.removeWhere((ip, e) {
      final mac = wanted[ip];
      return mac == null || e.mac != mac;
    });
    List<InternetAddress> servers;
    try {
      servers = _serverResolver(routerHost);
    } catch (_) {
      servers = const <InternetAddress>[];
    }
    if (servers.isEmpty) return Future<void>.value();
    _servers = servers;
    for (final e in wanted.entries) {
      final cached = _cache[e.key];
      if (cached != null && cached.mac == e.value && _isFresh(cached)) continue;
      final inflight = _inFlight[e.key];
      if (inflight != null && inflight.mac == e.value && inflight.epoch == _epoch) continue;
      final key = '${e.key}|${e.value}';
      if (!_queuedKeys.add(key)) continue;
      _pending.add(_Job(e.key, e.value, key, _epoch));
    }
    _kick();
    return Future<void>.value();
  }

  /// 断开连接/切路由器时调用：清空队列与缓存，在途结果作废（epoch 递增）。
  void clear() {
    _epoch++;
    _pending.clear();
    _queuedKeys.clear();
    _inFlight.clear();
    _wanted = <String, String>{};
    _cache.clear();
    _servers = const <InternetAddress>[];
    _notifyTimer?.cancel();
    _notifyTimer = null;
  }

  /// 查当前可展示名字：必须 (ip, mac) 匹配且为正缓存；命中会刷新 LRU 顺序。
  DeviceName? nameOf(LanDevice d) {
    final ip = d.ip.trim();
    final mac = d.mac.trim().toLowerCase();
    if (ip.isEmpty || mac.isEmpty) return null;
    final e = _cache[ip];
    if (e == null || e.negative || e.cleanName == null || e.mac != mac) return null;
    if (_cache.remove(ip) != null) {
      _cache[ip] = e;
    }
    return DeviceName(
      name: e.cleanName!,
      source: e.source ?? DeviceNameSource.ptr,
      checkedAt: e.checkedAt,
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _epoch++;
    _pending.clear();
    _queuedKeys.clear();
    _inFlight.clear();
    _wanted = <String, String>{};
    _cache.clear();
    _servers = const <InternetAddress>[];
    _notifyTimer?.cancel();
    _notifyTimer = null;
    super.dispose();
  }

  bool _isFresh(_CacheEntry e) {
    final age = _clock().difference(e.checkedAt);
    if (age.isNegative) return true;
    return age < (e.negative ? negativeTtl : positiveTtl);
  }

  void _put(String ip, _CacheEntry e) {
    _cache.remove(ip);
    _cache[ip] = e;
    final cap = maxCacheEntries < 1 ? 1 : maxCacheEntries;
    while (_cache.length > cap) {
      _cache.remove(_cache.keys.first);
    }
  }

  void _scheduleNotify() {
    if (_disposed) return;
    if (notifyDebounce <= Duration.zero) {
      notifyListeners();
      return;
    }
    if (_notifyTimer != null) return;
    _notifyTimer = Timer(notifyDebounce, () {
      _notifyTimer = null;
      if (!_disposed) notifyListeners();
    });
  }

  void _kick() {
    if (_disposed) return;
    final limit = maxWorkers < 1 ? 1 : maxWorkers;
    while (_activeWorkers < limit && _pending.isNotEmpty) {
      _activeWorkers++;
      unawaited(_runWorker().whenComplete(() {
        _activeWorkers--;
        _kick();
      }));
    }
  }

  Future<void> _runWorker() async {
    try {
      await _worker();
    } catch (_) {
      // 全部吞掉：名字只是展示增强，绝不打扰主流程
    }
  }

  Future<void> _worker() async {
    while (!_disposed && _pending.isNotEmpty) {
      final job = _pending.removeFirst();
      _queuedKeys.remove(job.key);
      if (job.epoch != _epoch) continue;
      if (_wanted[job.ip] != job.mac) continue;
      final cached = _cache[job.ip];
      if (cached != null && cached.mac == job.mac && _isFresh(cached)) continue;
      _inFlight[job.ip] = job;
      String? raw;
      String? clean;
      try {
        raw = await _udpPtr(job.ip, _servers);
        clean = raw == null ? null : sanitizePtrName(raw, job.ip);
      } catch (_) {
        raw = null;
        clean = null;
      }
      if (identical(_inFlight[job.ip], job)) _inFlight.remove(job.ip);
      if (_disposed) return;
      if (job.epoch != _epoch) continue;
      if (_wanted[job.ip] != job.mac) continue;
      _put(
        job.ip,
        _CacheEntry(
          mac: job.mac,
          rawName: raw,
          cleanName: clean,
          source: clean == null ? null : DeviceNameSource.ptr,
          checkedAt: _clock(),
          negative: clean == null,
        ),
      );
      _scheduleNotify();
    }
  }

  Future<String?> _udpPtr(String ip, List<InternetAddress> servers) async {
    final txid = _rng.nextInt(0xFFFF) + 1;
    final Uint8List query;
    try {
      query = buildPtrQuery(ip, txid);
    } catch (_) {
      return null;
    }
    final done = Completer<String?>();
    final socks = <RawDatagramSocket>[];
    Timer? timer;
    void finish(String? v) {
      if (done.isCompleted) return;
      done.complete(v);
      timer?.cancel();
      for (final s in socks) {
        try {
          s.close();
        } catch (_) {
          // 已关闭则忽略
        }
      }
      socks.clear();
    }

    try {
      timer = Timer(udpTimeout, () => finish(null));
      // 每个候选独立 socket：Windows 下向关闭端口发过包后，同一 socket 的下一次 send 会因
      // ICMP 端口不可达复位返回 0；独立 socket + send 返回 0 时立即补发一次，候选互不作废。
      for (final srv in servers) {
        if (done.isCompleted) break;
        final RawDatagramSocket s;
        try {
          s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        } catch (_) {
          continue; // 该候选没绑上不影响其它候选
        }
        if (done.isCompleted) {
          s.close();
          break;
        }
        socks.add(s);
        s.listen((ev) {
          if (ev != RawSocketEvent.read) return;
          while (true) {
            final dg = s.receive();
            if (dg == null) break;
            if (dg.address.address != srv.address) continue;
            final r = parsePtrResponse(dg.data, txid);
            if (r != null) {
              finish(r);
              return;
            }
          }
        }, onError: (_) {}, onDone: () {}); // 错误/关闭都不提前 finish：统一由 udpTimeout 收尾
        for (var attempt = 0; attempt < 2; attempt++) {
          var sent = 0;
          try {
            sent = s.send(query, srv, port);
          } catch (_) {
            sent = 0;
          }
          if (sent > 0) break;
        }
      }
      if (socks.isEmpty) {
        finish(null);
        return null;
      }
      return await done.future;
    } catch (_) {
      finish(null);
      return null;
    }
  }
}

/// 展示名优先级（方案 §4.7）：手动别名 > 租约 hostname > 本轮可用名（hints/PTR，由 [DeviceNameBook] 内部定序）> IP > MAC。
/// 0.9.2 的 [aliases] 由 P1 启用；名字只用于展示，不进逻辑。
String deviceDisplayLabel(LanDevice d, DeviceNameBook book, {Map<String, String>? aliases}) {
  final mac = d.mac.trim().toLowerCase();
  final alias = aliases?[mac];
  if (alias != null && alias.trim().isNotEmpty) return alias.trim();
  final host = d.hostname.trim();
  if (host.isNotEmpty && host != '-') return host;
  final found = book.nameOf(d);
  if (found != null && found.name.isNotEmpty) return found.name;
  final ip = d.ip.trim();
  if (ip.isNotEmpty && ip != '-') return ip;
  return d.mac;
}
