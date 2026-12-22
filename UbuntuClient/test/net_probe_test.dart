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
}
