import 'package:flutter_test/flutter_test.dart';
import 'package:ubuntu_soft_router/core/models.dart';

void main() {
  test('LogSource.parseSources：id|title|size|mtime', () {
    const msg = 'file:grayrouter-watch.log|grayrouter-watch.log|123|2026-12-22 12:00:00\n'
        'unit:grayrouter-watch.service|grayrouter-watch.service|0|journal\n'
        '\n';
    final list = LogSource.parseSources(msg);
    expect(list.length, 2);
    expect(list[0].id, 'file:grayrouter-watch.log');
    expect(list[0].size, 123);
    expect(list[0].isUnit, isFalse);
    expect(list[1].isUnit, isTrue);
    expect(LogSource.parseSources(''), isEmpty);
  });
}
