// 连接设备名显示（0.9.2 P0）单测：DNS 线格式 golden、解析边界、名字清洗、展示优先级、
// 缓存 TTL/失效/LRU、通知合并与生命周期。全部走本机 loopback 假 DNS，不依赖外网与真实网关。
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayrouter_desk/core/device_names.dart';
import 'package:grayrouter_desk/core/models.dart';

Uint8List _hex(String s) {
  final t = s.replaceAll(RegExp(r'\s+'), '');
  final out = Uint8List(t.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(t.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _toHex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

LanDevice _dev({
  String ip = '192.168.60.188',
  String mac = 'aa:bb:cc:dd:ee:01',
  String hostname = '-',
  String type = 'wifi',
  String band = '5G',
  String signal = '-52',
  String connected = '120',
  String iface = 'wlan0',
}) =>
    LanDevice(
      type: type,
      band: band,
      iface: iface,
      mac: mac,
      signal: signal,
      connected: connected,
      ip: ip,
      hostname: hostname,
    );

const String _qnameArpa = '03313838023630033136380331393207696e2d61646472046172706100';

DeviceNameBook _book(
  _FakeDns dns, {
  Duration udpTimeout = const Duration(milliseconds: 400),
  Duration notifyDebounce = Duration.zero,
  Duration positiveTtl = const Duration(minutes: 30),
  Duration negativeTtl = const Duration(minutes: 5),
  int maxWorkers = 4,
  int maxCacheEntries = 512,
  DateTime Function()? clock,
}) {
  final b = DeviceNameBook(
    port: dns.port,
    udpTimeout: udpTimeout,
    notifyDebounce: notifyDebounce,
    positiveTtl: positiveTtl,
    negativeTtl: negativeTtl,
    maxWorkers: maxWorkers,
    maxCacheEntries: maxCacheEntries,
    serverResolver: (_) => <InternetAddress>[InternetAddress.loopbackIPv4],
    clock: clock,
  );
  addTearDown(b.dispose);
  return b;
}

Future<void> _nextNotify(DeviceNameBook book) {
  final c = Completer<void>();
  void l() {
    if (!c.isCompleted) c.complete();
  }

  book.addListener(l);
  return c.future
      .timeout(const Duration(seconds: 3))
      .whenComplete(() => book.removeListener(l));
}

Future<void> _waitUntil(bool Function() cond, {Duration timeout = const Duration(seconds: 3)}) async {
  final sw = Stopwatch()..start();
  while (!cond()) {
    if (sw.elapsed > timeout) {
      fail('等待条件超时（${timeout.inMilliseconds}ms）');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  group('DNS 线格式 golden', () {
    test('PTR 查询编码与方案 §4.3 一致（192.168.60.188 / txid=0x1234）', () {
      final q = buildPtrQuery('192.168.60.188', 0x1234);
      const golden = '1234 0100 0001 0000 0000 0000 '
          '03 313838 02 3630 03 313638 03 313932 07 696e2d61646472 04 61727061 00 '
          '000c 0001';
      expect(q.length, 45);
      expect(_toHex(q), _toHex(_hex(golden)));
    });

    test('非法 IPv4 抛 FormatException', () {
      expect(() => buildPtrQuery('router.local', 1), throwsFormatException);
      expect(() => buildPtrQuery('1.2.3', 1), throwsFormatException);
      expect(() => buildPtrQuery('1.2.3.256', 1), throwsFormatException);
      expect(() => buildPtrQuery('-', 1), throwsFormatException);
    });

    test('dnsCandidates：同网段 .1 + 路由器自身（去重），非 IPv4 返回空', () {
      expect(dnsCandidates('192.168.60.2').map((e) => e.address).toList(),
          <String>['192.168.60.1', '192.168.60.2']);
      expect(dnsCandidates('192.168.60.1').map((e) => e.address).toList(),
          <String>['192.168.60.1']);
      expect(dnsCandidates('10.0.0.5').map((e) => e.address).toList(),
          <String>['10.0.0.1', '10.0.0.5']);
      expect(dnsCandidates('router.local'), isEmpty);
      expect(dnsCandidates('-'), isEmpty);
      expect(dnsCandidates('::1'), isEmpty);
    });
  });

  group('PTR 应答解析', () {
    test('真实成功应答（70 字节）→ realme-Neo8', () {
      final d = _hex('1234 8580 0001 0001 0000 0000 '
          '$_qnameArpa 000c 0001 '
          'c00c 000c 0001 00000000 000d 0b 7265616c6d652d4e656f38 00');
      expect(d.length, 70);
      expect(parsePtrResponse(d, 0x1234), 'realme-Neo8');
    });

    test('真实 bogon 应答（64 字节）→ bogon，清洗后为 null', () {
      final d = _hex('1234 8180 0001 0001 0000 0000 '
          '$_qnameArpa 000c 0001 '
          'c00c 000c 0001 00009457 0007 05 626f676f6e 00');
      expect(d.length, 64);
      expect(parsePtrResponse(d, 0x1234), 'bogon');
      expect(sanitizePtrName('bogon', '192.168.60.230'), isNull);
    });

    test('校验 ID / QR / TC / RCODE / AN / 长度 / 截断', () {
      final base = _hex('1234 8580 0001 0001 0000 0000 '
          '$_qnameArpa 000c 0001 '
          'c00c 000c 0001 00000000 000d 0b 7265616c6d652d4e656f38 00');
      Uint8List copy() => Uint8List.fromList(base);

      var p = copy();
      p[0] ^= 0xFF;
      expect(parsePtrResponse(p, 0x1234), isNull, reason: 'ID 不匹配');

      p = copy();
      p[2] &= 0x7F;
      expect(parsePtrResponse(p, 0x1234), isNull, reason: 'QR=0 是查询不是应答');

      p = copy();
      p[2] |= 0x02;
      expect(parsePtrResponse(p, 0x1234), isNull, reason: 'TC=1 截断丢弃');

      p = copy();
      p[3] = 0x83;
      expect(parsePtrResponse(p, 0x1234), isNull, reason: 'NXDOMAIN');

      p = copy();
      p[3] = 0x82;
      expect(parsePtrResponse(p, 0x1234), isNull, reason: 'SERVFAIL');

      p = copy();
      p[7] = 0;
      expect(parsePtrResponse(p, 0x1234), isNull, reason: 'AN=0');

      expect(parsePtrResponse(base.sublist(0, 8), 0x1234), isNull, reason: '长度 <12');
      expect(parsePtrResponse(base.sublist(0, 65), 0x1234), isNull, reason: 'RDATA 截断（按 RDLENGTH 越界）');
      expect(parsePtrResponse(base.sublist(0, 50), 0x1234), isNull, reason: '回答段截断');
      expect(parsePtrResponse(Uint8List(0), 0x1234), isNull);
    });

    test('跳过 CNAME/TXT 按 RDLENGTH 推进，最终找到 PTR', () {
      final q = buildPtrQuery('192.168.60.188', 0x1234);
      final b = BytesBuilder();
      b.add(<int>[0x12, 0x34, 0x85, 0x80, 0x00, 0x01, 0x00, 0x03, 0, 0, 0, 0]);
      b.add(q.sublist(12));
      // 回答 1：CNAME（RDATA 里是压缩指针，只有 2 字节）
      b.add(<int>[0xc0, 0x0c, 0x00, 0x05, 0x00, 0x01, 0, 0, 0, 0, 0x00, 0x02, 0xc0, 0x0c]);
      // 回答 2：TXT（RDLENGTH=8，必须按 rdlen 跳过而不是按名字长度）
      b.add(<int>[
        0xc0, 0x0c, 0x00, 0x10, 0x00, 0x01, 0, 0, 0, 0, 0x00, 0x08,
        0x01, 0x61, 0, 0, 0, 0, 0, 0,
      ]);
      // 回答 3：PTR → "abc"
      b.add(<int>[0xc0, 0x0c, 0x00, 0x0c, 0x00, 0x01, 0, 0, 0, 0, 0x00, 0x05, 0x03, 0x61, 0x62, 0x63, 0x00]);
      expect(parsePtrResponse(b.toBytes(), 0x1234), 'abc');
    });

    test('RDATA 内带压缩指针仍能解出名字', () {
      final b = BytesBuilder();
      b.add(<int>[0x12, 0x34, 0x85, 0x80, 0x00, 0x01, 0x00, 0x01, 0, 0, 0, 0]);
      // 问题名 "foo"（偏移 12）；回答名的 RDATA 用 c00c 指回问题名
      b.add(<int>[0x03, 0x66, 0x6f, 0x6f, 0x00, 0x00, 0x0c, 0x00, 0x01]);
      b.add(<int>[0xc0, 0x0c, 0x00, 0x0c, 0x00, 0x01, 0, 0, 0, 0, 0x00, 0x02, 0xc0, 0x0c]);
      expect(parsePtrResponse(b.toBytes(), 0x1234), 'foo');
    });

    test('压缩指针成环 / 越界 / 保留位型 / 标签越界 → null（不抛）', () {
      // 指针环：回答名 c00c 指回自己（偏移 12）
      final loop = _hex('1234 8580 0000 0001 0000 0000 '
          'c00c 000c 0001 00000000 0002 c00c');
      expect(parsePtrResponse(loop, 0x1234), isNull);

      // 指针越界：c0ff → 255 超出包长
      final jump = _hex('1234 8580 0000 0001 0000 0000 '
          'c0ff 000c 0001 00000000 0002 c00c');
      expect(parsePtrResponse(jump, 0x1234), isNull);

      // 保留位型 0x40（非指针、非普通标签）
      final reserved = _hex('1234 0100 0001 0000 0000 0000 40 000c 0001');
      expect(parsePtrResponse(reserved, 0x1234), isNull);

      // 标签长度越界：说 5 字节但后面只剩 2 字节
      final over = _hex('1234 0100 0001 0000 0000 0000 05 6162');
      expect(parsePtrResponse(over, 0x1234), isNull);

      // 保留位型出现在回答名的 RDATA 里
      final badRdata = _hex('1234 8580 0000 0001 0000 0000 '
          'c00c 000c 0001 00000000 0002 4000');
      expect(parsePtrResponse(badRdata, 0x1234), isNull);
    });
  });

  group('sanitizePtrName 清洗', () {
    test('尾点、空白折叠、大小写保留、.lan 后缀', () {
      expect(sanitizePtrName('realme-Neo8.', '192.168.60.188'), 'realme-Neo8');
      expect(sanitizePtrName('realme-Neo8..', '192.168.60.188'), 'realme-Neo8');
      expect(sanitizePtrName('  My   Phone  ', '192.168.60.10'), 'My Phone');
      expect(sanitizePtrName('LAPTOP-HS7JNVG9', '192.168.60.52'), 'LAPTOP-HS7JNVG9');
      expect(sanitizePtrName('myphone.lan', '192.168.60.10'), 'myphone');
      expect(sanitizePtrName('MYPHONE.LAN', '192.168.60.10'), 'MYPHONE');
      expect(sanitizePtrName('host.lan.', '192.168.60.10'), 'host');
    });

    test('控制字符、零宽、BOM、双向控制符被剥掉', () {
      expect(sanitizePtrName('a\u0001b\u007Fc\u0085d', '192.168.60.10'), 'abcd');
      expect(sanitizePtrName('a\u200Bb\u200Cc\u200Dd\uFEFFe', '192.168.60.10'), 'abcde');
      expect(sanitizePtrName('\u202Ahello\u202C\u2066world\u2069', '192.168.60.10'), 'helloworld');
      expect(sanitizePtrName('\u200B\u0000 \u202E', '192.168.60.10'), isNull);
    });

    test('超长按 rune 截断为 32 个 + 省略号（不切坏代理对）', () {
      final long = 'x' * 60;
      final cut = sanitizePtrName(long, '192.168.60.10');
      expect(cut, '${'x' * 32}…');
      expect(cut!.runes.length, 33);

      final emoji = '😀' * 40;
      final cutE = sanitizePtrName(emoji, '192.168.60.10');
      expect(cutE, '${'😀' * 32}…');
      expect(cutE!.runes.length, 33);
    });

    test('拒绝：空串/空白/纯标点/等于 IP/黑名单（大小写不敏感）/.in-addr.arpa', () {
      expect(sanitizePtrName('', '192.168.60.1'), isNull);
      expect(sanitizePtrName('   ', '192.168.60.1'), isNull);
      expect(sanitizePtrName('...', '192.168.60.1'), isNull);
      expect(sanitizePtrName('-_-', '192.168.60.1'), isNull);
      expect(sanitizePtrName(' . - _ ', '192.168.60.1'), isNull);
      expect(sanitizePtrName('192.168.60.188', '192.168.60.188'), isNull);
      expect(sanitizePtrName(' 192.168.60.188 ', '192.168.60.188'), isNull);
      for (final bad in <String>[
        'bogon',
        'BOGON',
        'Bogon',
        'localhost',
        'LOCALHOST.LOCALDOMAIN',
        'ip6-localhost',
        'ip6-loopback',
        'broadcasthost',
        'local',
      ]) {
        expect(sanitizePtrName(bad, '192.168.60.1'), isNull, reason: bad);
      }
      expect(sanitizePtrName('60.168.192.in-addr.arpa', '192.168.60.1'), isNull);
      expect(sanitizePtrName('foo.IN-ADDR.ARPA', '192.168.60.1'), isNull);
    });
  });

  group('DeviceNameBook（loopback 假 DNS）', () {
    test('展示优先级 P0：别名 > 租约 hostname > PTR > IP > MAC', () async {
      final dns = await _FakeDns.start(
        nameFor: (ip) => ip == '192.168.60.188' ? 'realme-Neo8' : 'bogon',
      );
      addTearDown(dns.close);
      final book = _book(dns);
      final a = _dev(ip: '192.168.60.188', mac: 'AA:BB:CC:DD:EE:01', hostname: '-');

      var w = _nextNotify(book);
      unawaited(book.sync(<LanDevice>[a], '192.168.60.2'));
      await w;
      expect(book.nameOf(a)?.name, 'realme-Neo8');
      expect(book.nameOf(a)?.source, DeviceNameSource.ptr);
      expect(deviceDisplayLabel(a, book), 'realme-Neo8');
      // 别名最高（别名表 MAC 小写，设备 MAC 大写也能匹配）；空白别名视为没有
      expect(deviceDisplayLabel(a, book, aliases: <String, String>{'aa:bb:cc:dd:ee:01': '客厅电视'}), '客厅电视');
      expect(deviceDisplayLabel(a, book, aliases: <String, String>{'aa:bb:cc:dd:ee:01': '   '}), 'realme-Neo8');

      // 租约 hostname 高于 PTR，且不再发起反查
      final b = _dev(ip: '192.168.60.52', mac: 'aa:bb:cc:dd:ee:02', hostname: 'LAPTOP-HS7JNVG9');
      expect(deviceDisplayLabel(b, book), 'LAPTOP-HS7JNVG9');
      expect(deviceDisplayLabel(b, book, aliases: <String, String>{'aa:bb:cc:dd:ee:02': '书房笔记本'}), '书房笔记本');
      unawaited(book.sync(<LanDevice>[b], '192.168.60.2'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(dns.askedIps, isNot(contains('192.168.60.52')));

      // 反查回 bogon → 清洗为无名字 → 回退 IP
      final c = _dev(ip: '192.168.60.230', mac: 'aa:bb:cc:dd:ee:03');
      w = _nextNotify(book);
      unawaited(book.sync(<LanDevice>[c], '192.168.60.2'));
      await w;
      expect(book.nameOf(c), isNull);
      expect(deviceDisplayLabel(c, book), '192.168.60.230');
      expect(deviceDisplayLabel(c, book, aliases: <String, String>{'aa:bb:cc:dd:ee:03': '扫地机'}), '扫地机');

      // ip='-' 的 Wi-Fi 站点 → MAC；hostname 空串等同 '-'
      final d = _dev(ip: '-', mac: 'AE:C7:03:3F:83:39');
      expect(deviceDisplayLabel(d, book), 'AE:C7:03:3F:83:39');
      final e = _dev(ip: '192.168.60.198', mac: 'aa:bb:cc:dd:ee:05', hostname: '');
      expect(deviceDisplayLabel(e, book), '192.168.60.198');
    });

    test('正/负缓存 TTL：过期前不重查，过期后重查（注入时钟）', () async {
      var now = DateTime(2026, 12, 27, 12);
      final dns = await _FakeDns.start(
        nameFor: (ip) => ip == '192.168.60.50' ? 'host-50' : 'bogon',
      );
      addTearDown(dns.close);
      final book = _book(dns, clock: () => now);
      final pos = _dev(ip: '192.168.60.50', mac: 'aa:bb:cc:dd:ee:50');

      var w = _nextNotify(book);
      unawaited(book.sync(<LanDevice>[pos], '192.168.60.2'));
      await w;
      expect(book.nameOf(pos)?.name, 'host-50');
      expect(dns.queries, 1);

      // 30 分钟内不重查
      unawaited(book.sync(<LanDevice>[pos], '192.168.60.2'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(dns.queries, 1);

      // 31 分钟后过期重查
      now = now.add(const Duration(minutes: 31));
      w = _nextNotify(book);
      unawaited(book.sync(<LanDevice>[pos], '192.168.60.2'));
      await w;
      expect(dns.queries, 2);
      expect(book.nameOf(pos)?.name, 'host-50');

      // 负缓存：bogon → 无名字，5 分钟内不重查
      final neg = _dev(ip: '192.168.60.51', mac: 'aa:bb:cc:dd:ee:51');
      w = _nextNotify(book);
      unawaited(book.sync(<LanDevice>[neg], '192.168.60.2'));
      await w;
      expect(book.nameOf(neg), isNull);
      expect(dns.queries, 3);

      unawaited(book.sync(<LanDevice>[neg], '192.168.60.2'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(dns.queries, 3);

      now = now.add(const Duration(minutes: 4));
      unawaited(book.sync(<LanDevice>[neg], '192.168.60.2'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(dns.queries, 3);

      // 累计 6 分钟 > 5 分钟 → 重查
      now = now.add(const Duration(minutes: 2));
      w = _nextNotify(book);
      unawaited(book.sync(<LanDevice>[neg], '192.168.60.2'));
      await w;
      expect(dns.queries, 4);
      expect(book.nameOf(neg), isNull);
    });

    test('同 IP 换 MAC：旧缓存立即失效，新 MAC 重查后生效', () async {
      final dns = await _FakeDns.start(nameFor: (_) => 'realme-Neo8');
      addTearDown(dns.close);
      final book = _book(dns);
      final a = _dev(ip: '192.168.60.188', mac: 'aa:bb:cc:dd:ee:01');
      var w = _nextNotify(book);
      unawaited(book.sync(<LanDevice>[a], '192.168.60.2'));
      await w;
      expect(book.nameOf(a)?.name, 'realme-Neo8');

      final b = _dev(ip: '192.168.60.188', mac: 'aa:bb:cc:dd:ee:02');
      expect(book.nameOf(b), isNull);
      expect(deviceDisplayLabel(b, book), '192.168.60.188');

      w = _nextNotify(book);
      unawaited(book.sync(<LanDevice>[b], '192.168.60.2'));
      await w;
      expect(dns.queries, 2);
      expect(book.nameOf(b)?.name, 'realme-Neo8');
      expect(book.nameOf(a), isNull);
    });

    test('设备消失后缓存被 prune，重新出现会重查', () async {
      final dns = await _FakeDns.start(nameFor: (_) => 'host-a');
      addTearDown(dns.close);
      final book = _book(dns);
      final a = _dev(ip: '192.168.60.88', mac: 'aa:bb:cc:dd:ee:88');
      var w = _nextNotify(book);
      unawaited(book.sync(<LanDevice>[a], '192.168.60.2'));
      await w;
      expect(book.nameOf(a)?.name, 'host-a');

      unawaited(book.sync(const <LanDevice>[], '192.168.60.2'));
      expect(book.nameOf(a), isNull);
      expect(deviceDisplayLabel(a, book), '192.168.60.88');

      w = _nextNotify(book);
      unawaited(book.sync(<LanDevice>[a], '192.168.60.2'));
      await w;
      expect(dns.queries, 2);
    });

    test('clear() 后在途回包作废：不写缓存、不通知', () async {
      final dns = await _FakeDns.start(
        nameFor: (_) => 'slow-host',
        delay: const Duration(milliseconds: 150),
      );
      addTearDown(dns.close);
      final book = _book(dns, udpTimeout: const Duration(milliseconds: 800));
      var notified = 0;
      book.addListener(() => notified++);
      final a = _dev(ip: '192.168.60.188', mac: 'aa:bb:cc:dd:ee:01');
      unawaited(book.sync(<LanDevice>[a], '192.168.60.2'));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(dns.queries, 1);
      book.clear();
      await Future<void>.delayed(const Duration(milliseconds: 260));
      expect(book.nameOf(a), isNull);
      expect(notified, 0);
    });

    test('缓存容量上限（可注入为 2）：超出淘汰最久未用，保留最新两条', () async {
      final dns = await _FakeDns.start(nameFor: (ip) => 'host-${ip.split('.').last}');
      addTearDown(dns.close);
      final book = _book(dns, maxCacheEntries: 2, maxWorkers: 1);
      final d1 = _dev(ip: '192.168.60.31', mac: 'aa:bb:cc:dd:ee:31');
      final d2 = _dev(ip: '192.168.60.32', mac: 'aa:bb:cc:dd:ee:32');
      final d3 = _dev(ip: '192.168.60.33', mac: 'aa:bb:cc:dd:ee:33');
      unawaited(book.sync(<LanDevice>[d1, d2, d3], '192.168.60.2'));
      await _waitUntil(() => book.nameOf(d2) != null && book.nameOf(d3) != null);
      expect(book.nameOf(d3)?.name, 'host-33');
      expect(book.nameOf(d2)?.name, 'host-32');
      expect(book.nameOf(d1), isNull);
    });

    test('多设备同时回包：通知合并（一轮只通知一次）', () async {
      final dns = await _FakeDns.start(nameFor: (ip) => 'host-${ip.split('.').last}');
      addTearDown(dns.close);
      final book = _book(dns, notifyDebounce: const Duration(milliseconds: 100));
      var notified = 0;
      book.addListener(() => notified++);
      final devs = <LanDevice>[
        for (var i = 1; i <= 3; i++) _dev(ip: '192.168.60.4$i', mac: 'aa:bb:cc:dd:ee:4$i'),
      ];
      unawaited(book.sync(devs, '192.168.60.2'));
      await _waitUntil(() => devs.every((d) => book.nameOf(d) != null));
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(notified, 1);
      expect(devs.map((d) => book.nameOf(d)?.name).toList(), <String>['host-41', 'host-42', 'host-43']);
    });

    test('dispose() 后晚到回包不抛异常、不通知，重复 dispose 安全', () async {
      final dns = await _FakeDns.start(
        nameFor: (_) => 'slow-host',
        delay: const Duration(milliseconds: 150),
      );
      addTearDown(dns.close);
      final book = _book(dns, udpTimeout: const Duration(milliseconds: 800));
      var notified = 0;
      book.addListener(() => notified++);
      final a = _dev(ip: '192.168.60.188', mac: 'aa:bb:cc:dd:ee:01');
      unawaited(book.sync(<LanDevice>[a], '192.168.60.2'));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(dns.queries, 1);
      book.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 260));
      expect(notified, 0);
      expect(book.nameOf(a), isNull);
      book.dispose();
    });

    test('反查名清洗：去掉 .lan 后缀', () async {
      final dns = await _FakeDns.start(nameFor: (_) => 'myphone.lan');
      addTearDown(dns.close);
      final book = _book(dns);
      final a = _dev(ip: '192.168.60.70', mac: 'aa:bb:cc:dd:ee:70');
      final w = _nextNotify(book);
      unawaited(book.sync(<LanDevice>[a], '192.168.60.2'));
      await w;
      expect(book.nameOf(a)?.name, 'myphone');
      expect(deviceDisplayLabel(a, book), 'myphone');
    });

    test('不可用 IP / 空 MAC / 有租约名 / 路由器地址非 IPv4：不发包，直接回退', () async {
      final dns = await _FakeDns.start(nameFor: (_) => 'should-not-see');
      addTearDown(dns.close);
      final book = _book(dns);
      final skipped = <LanDevice>[
        _dev(ip: '127.0.0.1', mac: 'aa:bb:cc:dd:ee:71'),
        _dev(ip: '169.254.1.1', mac: 'aa:bb:cc:dd:ee:72'),
        _dev(ip: '224.0.0.1', mac: 'aa:bb:cc:dd:ee:73'),
        _dev(ip: '10.0.0.255', mac: 'aa:bb:cc:dd:ee:74'),
        _dev(ip: '192.168.60.75', mac: ''),
        _dev(ip: '192.168.60.76', mac: 'aa:bb:cc:dd:ee:76', hostname: 'has-name'),
        _dev(ip: '-', mac: 'aa:bb:cc:dd:ee:77'),
      ];
      unawaited(book.sync(skipped, '192.168.60.2'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(dns.queries, 0);
      expect(deviceDisplayLabel(skipped[0], book), '127.0.0.1');

      // 路由器地址是主机名 → dnsCandidates 为空 → 不发包
      final book2 = DeviceNameBook(
        port: dns.port,
        udpTimeout: const Duration(milliseconds: 200),
        serverResolver: dnsCandidates,
      );
      addTearDown(book2.dispose);
      final d = _dev(ip: '192.168.60.78', mac: 'aa:bb:cc:dd:ee:78');
      unawaited(book2.sync(<LanDevice>[d], 'router.local'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(dns.queries, 0);
      expect(deviceDisplayLabel(d, book2), '192.168.60.78');
    });

    test('无回包（静默）：按 udpTimeout 超时转负缓存，不抛异常；负缓存期内不重查', () async {
      final dns = await _FakeDns.start(nameFor: (_) => 'never', silent: true);
      addTearDown(dns.close);
      final book = _book(dns, udpTimeout: const Duration(milliseconds: 150));
      final a = _dev(ip: '192.168.60.60', mac: 'aa:bb:cc:dd:ee:60');
      final sw = Stopwatch()..start();
      final w = _nextNotify(book);
      unawaited(book.sync(<LanDevice>[a], '192.168.60.2'));
      await w;
      expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(120));
      expect(book.nameOf(a), isNull);
      expect(deviceDisplayLabel(a, book), '192.168.60.60');
      expect(dns.queries, 1);

      unawaited(book.sync(<LanDevice>[a], '192.168.60.2'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(dns.queries, 1);
    });

    test('端口关闭：超时返回 null，不抛异常', () async {
      final tmp = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
      final closedPort = tmp.port;
      tmp.close();
      final book = DeviceNameBook(
        port: closedPort,
        udpTimeout: const Duration(milliseconds: 150),
        notifyDebounce: Duration.zero,
        serverResolver: (_) => <InternetAddress>[InternetAddress.loopbackIPv4],
      );
      addTearDown(book.dispose);
      final a = _dev(ip: '192.168.60.61', mac: 'aa:bb:cc:dd:ee:61');
      final w = _nextNotify(book);
      unawaited(book.sync(<LanDevice>[a], '192.168.60.2'));
      await w;
      expect(book.nameOf(a), isNull);
      expect(deviceDisplayLabel(a, book), '192.168.60.61');
    });

    test('两个候选：一个不可达、一个正常 → 仍取到有效应答', () async {
      final dns = await _FakeDns.start(nameFor: (_) => 'cand-host');
      addTearDown(dns.close);
      final deadAddr = InternetAddress('127.0.0.2');
      final book = DeviceNameBook(
        port: dns.port,
        udpTimeout: const Duration(milliseconds: 400),
        notifyDebounce: Duration.zero,
        serverResolver: (_) => <InternetAddress>[deadAddr, InternetAddress.loopbackIPv4],
      );
      addTearDown(book.dispose);
      final a = _dev(ip: '192.168.60.62', mac: 'aa:bb:cc:dd:ee:62');
      final sw = Stopwatch()..start();
      final w = _nextNotify(book);
      unawaited(book.sync(<LanDevice>[a], '192.168.60.2'));
      await w;
      expect(book.nameOf(a)?.name, 'cand-host',
          reason: 'elapsed=${sw.elapsedMilliseconds}ms queries=${dns.queries} asked=${dns.askedIps}');
    });
  });
}

/// 本机 loopback 假 DNS：收到 PTR 查询后按 [nameFor] 合成带压缩指针的 PTR 应答。
class _FakeDns {
  final RawDatagramSocket _socket;
  final String Function(String ip) _nameFor;
  final Duration delay;
  final bool silent;
  int queries = 0;
  final List<String> askedIps = <String>[];
  bool _closed = false;

  _FakeDns._(this._socket, this._nameFor, this.delay, this.silent) {
    _socket.listen((ev) {
      if (ev != RawSocketEvent.read) return;
      while (true) {
        final dg = _socket.receive();
        if (dg == null) break;
        queries++;
        final ip = _ipFromPtrQuery(dg.data);
        if (ip != null) askedIps.add(ip);
        if (silent) continue;
        final resp = _buildResponse(dg.data, _nameFor(ip ?? '0.0.0.0'));
        void send() {
          if (_closed) return;
          _socket.send(resp, dg.address, dg.port);
        }

        if (delay == Duration.zero) {
          send();
        } else {
          Future<void>.delayed(delay, send);
        }
      }
    });
  }

  static Future<_FakeDns> start({
    required String Function(String ip) nameFor,
    Duration delay = Duration.zero,
    bool silent = false,
  }) async {
    final s = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    return _FakeDns._(s, nameFor, delay, silent);
  }

  int get port => _socket.port;

  void close() {
    _closed = true;
    _socket.close();
  }

  static String? _ipFromPtrQuery(Uint8List q) {
    if (q.length < 12) return null;
    var off = 12;
    final labels = <String>[];
    while (off < q.length) {
      final len = q[off];
      if (len == 0) break;
      if (off + 1 + len > q.length) return null;
      labels.add(String.fromCharCodes(q, off + 1, off + 1 + len));
      off += 1 + len;
    }
    if (labels.length < 4) return null;
    return labels.sublist(0, 4).reversed.join('.');
  }

  static Uint8List _buildResponse(Uint8List q, String name) {
    var off = 12;
    while (off < q.length && q[off] != 0) {
      off += 1 + q[off];
    }
    final qEnd = off + 5 > q.length ? q.length : off + 5;
    final b = BytesBuilder();
    b.add(<int>[q[0], q[1], 0x85, 0x80, 0x00, 0x01, 0x00, 0x01, 0, 0, 0, 0]);
    b.add(q.sublist(12, qEnd));
    final rdata = <int>[];
    for (final label in name.split('.')) {
      final codes = label.codeUnits;
      rdata.add(codes.length);
      rdata.addAll(codes);
    }
    rdata.add(0);
    b.add(<int>[0xc0, 0x0c, 0x00, 0x0c, 0x00, 0x01, 0, 0, 0, 0]);
    b.add(<int>[(rdata.length >> 8) & 0xFF, rdata.length & 0xFF]);
    b.add(rdata);
    return b.toBytes();
  }
}
