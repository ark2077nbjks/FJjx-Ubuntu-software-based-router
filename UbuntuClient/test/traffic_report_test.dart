// 流量历史趋势（traffic-report）解析单测：BOM、缺字段、坏日期、坏 JSON、排序、空数据。
import 'package:flutter_test/flutter_test.dart';
import 'package:ubuntu_soft_router/core/models.dart';

void main() {
  test('TrafficReport.parse 解析 traffic-report JSON（排序 + 总计 + label）', () {
    const text = '{"days":[{"date":"20261221","up":300,"down":1200,"rows":5},'
        '{"date":"20261220","up":100,"down":800,"rows":3}],'
        '"month_up":400,"month_down":2000,"total_up":400,"total_down":2000,"file_count":2}';
    final r = TrafficReport.parse(text)!;
    expect(r.days.map((d) => d.date).toList(), ['20261220', '20261221']);
    expect(r.days.first.label, '12-20');
    expect(r.totalUp, 400);
    expect(r.totalDown, 2000);
  });

  test('TrafficReport.parse 去 BOM、缺字段按 0、坏行跳过、坏 JSON 返回 null', () {
    const withBom = '\uFEFF{"days":[{"date":"20261222","up":"5","down":null},{"date":"bad","up":1},'
        '{"x":1},3],"total_up":"7"}';
    final r = TrafficReport.parse(withBom)!;
    expect(r.days.length, 1);
    expect(r.days.single.up, 5);
    expect(r.days.single.down, 0);
    expect(r.totalUp, 7);
    expect(r.totalDown, 0);

    expect(TrafficReport.parse('not json'), isNull);
    expect(TrafficReport.parse(''), isNull);
    expect(TrafficReport.parse('   '), isNull);
    expect(TrafficReport.parse('[]'), isNull);
    final empty = TrafficReport.parse('{"days":[],"total_up":0,"total_down":0}')!;
    expect(empty.days, isEmpty);
  });
}
