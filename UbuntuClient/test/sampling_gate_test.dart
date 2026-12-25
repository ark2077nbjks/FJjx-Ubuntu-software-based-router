// 采样闸门 + AppState 定时器开关（批 3：最小化 / 隐藏时暂停采样）。
import 'package:flutter_test/flutter_test.dart';
import 'package:ubuntu_soft_router/core/app_state.dart';
import 'package:ubuntu_soft_router/core/config.dart';

void main() {
  test('samplingGate：总览挂载 && 窗口未隐藏 && 已连接 才采样', () {
    for (final mounted in [false, true]) {
      for (final hidden in [false, true]) {
        for (final connected in [false, true]) {
          expect(
            samplingGate(pageMounted: mounted, windowHidden: hidden, connected: connected),
            mounted && !hidden && connected,
            reason: 'mounted=$mounted hidden=$hidden connected=$connected',
          );
        }
      }
    }
  });

  test('AppState：最小化停定时器、还原恢复；离开总览（stopSampling）也停', () {
    final s = AppState(AppConfig());
    s.connected = true;
    s.startSampling();
    expect(s.samplingActive, isTrue);
    s.setWindowHidden(true);
    expect(s.windowHidden, isTrue);
    expect(s.samplingActive, isFalse);
    s.setWindowHidden(false);
    expect(s.windowHidden, isFalse);
    expect(s.samplingActive, isTrue);
    s.stopSampling();
    expect(s.samplingActive, isFalse);
    // 总览没挂载时（stopSampling 之后），隐藏/还原都不会起定时器。
    s.setWindowHidden(true);
    s.setWindowHidden(false);
    expect(s.samplingActive, isFalse);
    s.dispose();
  });

  test('AppState：未连接时 startSampling 不起定时器', () {
    final s = AppState(AppConfig());
    s.startSampling();
    expect(s.samplingActive, isFalse);
    s.dispose();
  });

  test('AppState：自动刷新总开关关闭即停两个定时器，恢复重新计时', () {
    final s = AppState(AppConfig());
    s.connected = true;
    s.startSampling();
    expect(s.samplingActive, isTrue);
    s.setAutoRefresh(false);
    expect(s.autoRefresh, isFalse);
    expect(s.samplingActive, isFalse);
    s.setWindowHidden(true);
    s.setWindowHidden(false);
    expect(s.samplingActive, isFalse);
    s.setAutoRefresh(true);
    expect(s.autoRefresh, isTrue);
    expect(s.samplingActive, isTrue);
    s.dispose();
  });
}
