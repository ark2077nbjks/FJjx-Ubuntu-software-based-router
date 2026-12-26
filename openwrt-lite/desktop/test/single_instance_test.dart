// 单实例互斥体（0.9.1.3）：Windows 下同名第二次获取失败，释放后可重新获取；不同名互不影响。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayrouter_desk/core/single_instance.dart';

void main() {
  test('命名互斥体阻止第二次获取，释放后可再次获取', () async {
    if (!Platform.isWindows) return;
    final name = r'Local\GrdSingleInstanceTest-' '$pid-${DateTime.now().microsecondsSinceEpoch}';
    final first = SingleInstance(mutexName: name, waitForWindow: false);
    final second = SingleInstance(mutexName: name, waitForWindow: false);
    try {
      expect(await first.tryAcquire(), isTrue);
      expect(first.held, isTrue);
      expect(await second.tryAcquire(), isFalse);
      expect(second.held, isFalse);
      first.release();
      expect(first.held, isFalse);
      expect(await second.tryAcquire(), isTrue);
      expect(second.held, isTrue);
    } finally {
      first.release();
      second.release();
    }
  });

  test('不同互斥体名互不影响', () async {
    if (!Platform.isWindows) return;
    final base = '$pid-${DateTime.now().microsecondsSinceEpoch}';
    final a = SingleInstance(mutexName: r'Local\GrdSingleInstanceTest-A-' + base, waitForWindow: false);
    final b = SingleInstance(mutexName: r'Local\GrdSingleInstanceTest-B-' + base, waitForWindow: false);
    try {
      expect(await a.tryAcquire(), isTrue);
      expect(await b.tryAcquire(), isTrue);
    } finally {
      a.release();
      b.release();
    }
  });

  test('默认互斥体名与会话级前缀（Local\\）', () {
    expect(SingleInstance.defaultMutexName.startsWith(r'Local\'), isTrue);
    expect(SingleInstance.defaultMutexName, contains('GrayRouterDesk'));
    expect(SingleInstance.defaultWindowTitle, 'GrayRouter Desk');
  });
}
