// 连接探测（自动发现·轻量）纯函数单测：错误分类 / IPv4 / ARP 解析 / 候选合并。
import 'package:flutter_test/flutter_test.dart';
import 'package:ubuntu_soft_router/core/net_probe.dart';

void main() {
  test('classifyProbeError：耗时 + 文本 + errno 三合一分类', () {
    expect(classifyProbeError(timedOut: true), ProbeStatus.timeout);
    expect(classifyProbeError(code: 10060), ProbeStatus.timeout); // Windows WSAETIMEDOUT
    expect(classifyProbeError(code: 110), ProbeStatus.timeout); // Linux ETIMEDOUT
    expect(classifyProbeError(message: 'Connection timed out'), ProbeStatus.timeout);
    expect(classifyProbeError(code: 10061), ProbeStatus.refused);
    expect(classifyProbeError(message: 'Connection refused'), ProbeStatus.refused);
    expect(classifyProbeError(code: 111), ProbeStatus.refused);
    expect(classifyProbeError(code: 10065), ProbeStatus.unreachable);
    expect(classifyProbeError(code: 10051), ProbeStatus.unreachable);
    expect(classifyProbeError(code: 113), ProbeStatus.unreachable);
    expect(classifyProbeError(code: 101), ProbeStatus.unreachable);
    expect(classifyProbeError(code: 999, message: 'boom'), ProbeStatus.error);
  });

  test('firstIpv4：取第一个合法 IPv4，跳过非法', () {
    expect(firstIpv4('abc 999.1.1.1 then 192.168.50.1.'), '192.168.50.1');
    expect(firstIpv4('no ip here'), isNull);
    expect(firstIpv4('  \r\n 10.149.0.1 '), '10.149.0.1');
  });

  test('parseArpIps：过滤广播/网络/组播，去重保序', () {
    const out = '''
接口: 192.168.50.23 --- 0x9
  Internet 地址         物理地址              类型
  192.168.50.1          aa-bb-cc-dd-ee-ff     动态
  192.168.50.255        ff-ff-ff-ff-ff-ff     静态
  224.0.0.22            01-00-5e-00-00-16     静态
  192.168.60.1          aa-bb-cc-dd-ee-01     动态
  192.168.50.1          aa-bb-cc-dd-ee-ff     动态
  10.0.0.0              aa-bb-cc-dd-ee-02     动态
''';
    expect(parseArpIps(out), ['192.168.50.1', '192.168.60.1']);
    expect(parseArpIps(''), isEmpty);
  });

  test('mergeCandidateSeeds：按 host:port 去重，保留高优先级，按来源排序', () {
    final merged = mergeCandidateSeeds(const [
      CandidateSeed(host: '192.168.50.1', port: 22, source: CandidateSource.arp),
      CandidateSeed(host: '192.168.60.1', port: 22, source: CandidateSource.history),
      CandidateSeed(host: '192.168.50.1', port: 22, source: CandidateSource.gateway),
      CandidateSeed(host: '192.168.60.1', port: 2222, source: CandidateSource.known),
      CandidateSeed(host: '192.168.50.2', port: 22, source: CandidateSource.arp),
    ]);
    expect(merged.map((e) => '${e.host}:${e.port}:${e.source.name}').toList(), [
      '192.168.60.1:22:history',
      '192.168.60.1:2222:known',
      '192.168.50.1:22:gateway',
      '192.168.50.2:22:arp',
    ]);
  });

  test('来源标签 / ProbeResult 状态文案', () {
    expect(candidateSourceLabel(CandidateSource.gateway), '默认网关');
    expect(candidateSourceLabel(CandidateSource.mdns), 'mDNS 服务');
    expect(candidateSourceLabel(CandidateSource.scan), '局域网扫描');
    const ok = ProbeResult(
      host: 'h',
      port: 22,
      status: ProbeStatus.ok,
      latencyMs: 12,
      banner: 'SSH-2.0-OpenSSH_9.6p1 Ubuntu-3ubuntu13',
    );
    expect(ok.ok, isTrue);
    expect(ok.isUbuntu, isTrue);
    expect(ok.statusText, '12 ms');
    expect(const ProbeResult(host: 'h', port: 22, status: ProbeStatus.timeout).statusText, contains('超时'));
  });

  test('subnetHosts：/24 → 254 个（排除自身 253 个）；/16 收敛到 /24；/25 → 126；非法 → 空', () {
    final all24 = subnetHosts('192.168.60.52');
    expect(all24.length, 254);
    expect(all24.first, '192.168.60.1');
    expect(all24.last, '192.168.60.254');
    final noSelf = subnetHosts('192.168.60.52', prefix: 24, excludeIp: '192.168.60.52');
    expect(noSelf.length, 253);
    expect(noSelf.contains('192.168.60.52'), isFalse);
    expect(subnetHosts('10.1.2.3', prefix: 16).length, 254); // 大网收敛到 /24
    expect(subnetHosts('192.168.1.5', prefix: 25).length, 126);
    expect(subnetHosts('192.168.1.5', prefix: 30).length, 2);
    expect(subnetHosts('bad'), isEmpty);
  });

  test('isPrivateIpv4 / pickScanAddress：只认私网，优先网关同 /24 的地址', () {
    expect(isPrivateIpv4('192.168.1.1'), isTrue);
    expect(isPrivateIpv4('10.0.0.1'), isTrue);
    expect(isPrivateIpv4('172.16.0.1'), isTrue);
    expect(isPrivateIpv4('172.31.255.1'), isTrue);
    expect(isPrivateIpv4('172.32.0.1'), isFalse);
    expect(isPrivateIpv4('8.8.8.8'), isFalse);
    expect(pickScanAddress(['10.149.31.48', '192.168.60.52'], gateway: '192.168.60.1'), '192.168.60.52');
    expect(pickScanAddress(['10.0.0.5']), '10.0.0.5');
    expect(pickScanAddress(['8.8.8.8', '169.254.1.2'], gateway: '8.8.8.4'), isNull);
  });

  test('scanSubnet：并发不超过上限、只返回 TCP 通的', () async {
    var inflight = 0;
    var peak = 0;
    final hosts = [for (var i = 1; i <= 20; i++) '10.0.0.$i'];
    final res = await scanSubnet(
      hosts: hosts,
      port: 22,
      concurrency: 4,
      timeout: const Duration(milliseconds: 5),
      probe: (String h, int p, Duration t) async {
        inflight++;
        if (inflight > peak) peak = inflight;
        await Future<void>.delayed(const Duration(milliseconds: 2));
        inflight--;
        final n = int.parse(h.split('.').last);
        return ProbeResult(host: h, port: p, status: n.isEven ? ProbeStatus.ok : ProbeStatus.timeout);
      },
    );
    expect(peak, lessThanOrEqualTo(4));
    expect(res.length, 10);
    expect(res.every((r) => r.ok), isTrue);
    expect(res.first.host, '10.0.0.2'); // 按地址排序
  });

  test('scanSubnet：isCancelled → 提前停，不会跑满全部地址', () async {
    var calls = 0;
    final hosts = [for (var i = 1; i <= 50; i++) '10.0.0.$i'];
    final res = await scanSubnet(
      hosts: hosts,
      port: 22,
      concurrency: 2,
      timeout: const Duration(milliseconds: 5),
      isCancelled: () => calls >= 4,
      probe: (String h, int p, Duration t) async {
        calls++;
        return ProbeResult(host: h, port: p, status: ProbeStatus.ok);
      },
    );
    expect(calls, lessThan(50));
    expect(res.length, calls);
  });
}
