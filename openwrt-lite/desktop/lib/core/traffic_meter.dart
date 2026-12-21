// 流量计量（0.8.3.1）：桌面端 1Hz 轻量采样，复刻 FlClash 仪表盘上传/下载曲线。
//
// 数据来源：经现有 SSH 通道执行 `cat /proc/net/dev`（路由器上约 0.01s），
// 读取 capabilities 里 net_iface 指定的出口接口累计字节，相邻样本差分得到 B/s。
// 不调用 grayrouter-owrt capabilities（单次 1.4s+），路由器端无需任何改动。
//
// 曲线窗口与 FlClash 对齐（FlClash lib/common/constant.dart trafficSampleLength = 30，
// lib/views/dashboard/widgets/traffic.dart _minSpeedScale = 8 KiB/s）：
// 30 个 1Hz 样本滚动；最小满量程 8 KiB/s，空闲噪声贴近基线。
//
// 通知独立性：采样结果只通过本 ChangeNotifier 通知（仪表盘卡片局部重建），
// 不走 AppState.notifyListeners，避免 Shell 根 AnimatedBuilder 每秒整页重建。
import 'dart:async';

import 'package:flutter/foundation.dart';

/// FlClash 同款曲线参数（trafficSampleLength / _minSpeedScale）。
const int kTrafficWindow = 30;
const double kTrafficMinScale = 8 * 1024.0;

/// 一次可信采样的最大间隔：超过视为暂停/操作后恢复，只重取基线不补点（不出尖刺）。
const Duration kTrafficMaxGap = Duration(milliseconds: 2500);

/// /proc/net/dev 中单个接口的累计收发字节。
class NetDevCounters {
  final String name;
  final int rxBytes;
  final int txBytes;
  const NetDevCounters(this.name, this.rxBytes, this.txBytes);
}

/// 纯函数：解析 /proc/net/dev（只取 rx_bytes 与 tx_bytes 两列）。
/// 格式：`iface: rx_bytes rx_packets ... tx_bytes ...`（冒号后第 1、9 个计数）。
/// 表头行与字段不足的行忽略；解析失败的接口不出现。
Map<String, NetDevCounters> parseProcNetDev(String text) {
  final out = <String, NetDevCounters>{};
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    final i = line.indexOf(':');
    if (i <= 0) continue;
    final name = line.substring(0, i).trim();
    if (name.isEmpty || name.contains('|')) continue;
    final cols = line.substring(i + 1).trim().split(RegExp(r'\s+'));
    if (cols.length < 10) continue;
    final rx = int.tryParse(cols[0]);
    final tx = int.tryParse(cols[8]);
    if (rx == null || tx == null) continue;
    out[name] = NetDevCounters(name, rx, tx);
  }
  return out;
}

/// 往返速率（B/s）纯函数：Δ字节 × 1000 / Δ毫秒；计数器回绕/重置（负增量）按 0 处理。
double trafficRateBps(int deltaBytes, int elapsedMs) {
  if (elapsedMs <= 0 || deltaBytes <= 0) return 0;
  return deltaBytes * 1000.0 / elapsedMs;
}

/// 上传/下载实时计量：30 点滚动窗口 + revision（prism_ui LineChart 增量重绘约定）。
/// 生命周期由 AppState 持有；仪表盘挂载时 [watch]、离开时 [unwatch] 才开/停采样。
class TrafficMeter extends ChangeNotifier {
  TrafficMeter({
    required this.readNetDev,
    required this.ifaceOf,
    required this.canSample,
    this.interval = const Duration(seconds: 1),
  });

  final Future<String?> Function() readNetDev;
  final String? Function() ifaceOf;
  final bool Function() canSample;
  final Duration interval;

  final List<double> _up = List<double>.filled(kTrafficWindow, 0);
  final List<double> _down = List<double>.filled(kTrafficWindow, 0);
  int _revision = 0;
  double? _latestUp;
  double? _latestDown;
  bool _disposed = false;

  int _watchers = 0;
  Timer? _timer;
  bool _inFlight = false;
  int? _lastRx;
  int? _lastTx;
  DateTime? _lastAt;

  /// 上传/下载窗口样本（旧→新，长度固定 [kTrafficWindow]）。
  List<double> get upSamples => _up;
  List<double> get downSamples => _down;

  /// 每追加一个样本 +1；清空归零（prism_ui LineChart 据此做增量重绘/重置）。
  int get revision => _revision;
  double? get latestUp => _latestUp;
  double? get latestDown => _latestDown;

  /// 窗口内峰值（B/s），FlClash SpeedCard 标题行的「峰值」同款。
  double get peakUp => _peak(_up);
  double get peakDown => _peak(_down);

  bool get sampling => _timer != null;

  static double _peak(List<double> v) {
    var m = 0.0;
    for (final x in v) {
      if (x > m) m = x;
    }
    return m;
  }

  /// 仪表盘可见：首次 watch 起 1Hz 定时器；重复 watch/unwatch 按计数配对。
  void watch() {
    if (_disposed) return;
    _watchers++;
    _ensureTimer();
  }

  void unwatch() {
    if (_watchers > 0) _watchers--;
    if (_watchers == 0) {
      _timer?.cancel();
      _timer = null;
      _dropBaseline();
    }
  }

  void _ensureTimer() {
    if (_disposed || _watchers == 0 || _timer != null) return;
    _timer = Timer.periodic(interval, (_) => _tick());
  }

  /// 清空窗口与基线（断连/换路由器时调用）。
  void clear() {
    _dropBaseline();
    final had = _revision != 0 || _latestUp != null || _latestDown != null;
    for (var i = 0; i < kTrafficWindow; i++) {
      _up[i] = 0;
      _down[i] = 0;
    }
    _latestUp = null;
    _latestDown = null;
    _revision = 0;
    if (had && !_disposed) notifyListeners();
  }

  void _dropBaseline() {
    _lastRx = null;
    _lastTx = null;
    _lastAt = null;
  }

  Future<void> _tick() async {
    if (_disposed || _inFlight) return;
    // 操作进行中（刷新/安装/上传）或未连接：不占用 SSH 串行队列，只丢基线。
    if (!canSample()) {
      _dropBaseline();
      return;
    }
    final iface = ifaceOf();
    if (iface == null || iface.isEmpty) {
      _dropBaseline();
      return;
    }
    _inFlight = true;
    try {
      final text = await readNetDev();
      if (text == null || _disposed) return;
      final dev = parseProcNetDev(text)[iface];
      if (dev == null) {
        _dropBaseline();
        return;
      }
      final now = DateTime.now();
      final lastAt = _lastAt;
      final lastRx = _lastRx;
      final lastTx = _lastTx;
      // 无论本次能否出速率，都把当前计数记为下一次的基线（暂停恢复后首样本只取基线）。
      _lastAt = now;
      _lastRx = dev.rxBytes;
      _lastTx = dev.txBytes;
      if (lastAt == null || lastRx == null || lastTx == null) return;
      final ms = now.difference(lastAt).inMilliseconds;
      if (ms <= 0 || ms > kTrafficMaxGap.inMilliseconds) return;
      final down = trafficRateBps(dev.rxBytes - lastRx, ms);
      final up = trafficRateBps(dev.txBytes - lastTx, ms);
      _append(up, down);
    } catch (_) {
      // SSH 失败不翻转连接状态（由界面刷新/操作路径统一处理连接错误），这里只丢基线。
      _dropBaseline();
    } finally {
      _inFlight = false;
    }
  }

  void _append(double up, double down) {
    // 固定窗口滑动：丢弃最旧样本，追加最新样本。
    for (var i = 0; i < kTrafficWindow - 1; i++) {
      _up[i] = _up[i + 1];
      _down[i] = _down[i + 1];
    }
    _up[kTrafficWindow - 1] = up;
    _down[kTrafficWindow - 1] = down;
    _latestUp = up;
    _latestDown = down;
    _revision++;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
