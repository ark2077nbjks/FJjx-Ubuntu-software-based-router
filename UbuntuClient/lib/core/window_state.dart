// F4（B6）：无边框窗口初始化 + 窗口几何记忆（window.json，exe 同目录）。
//
// 兜底（按方案）：
//  - window_manager 任何一步失败 → catch → setTitleBarStyle(normal) 用回系统标题栏
//  - window.json 坏 / 缺失 / 尺寸 < 最小 → 当没有，走默认居中 1280×720
//  - 记住的位置不在任何显示器可视区（换屏/拔屏）→ 不 setBounds，回默认居中
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

/// 默认尺寸（同 main.cpp 初始 1280×720）；最小 1000×640。
const Size kGrDefaultWindowSize = Size(1280, 720);
const Size kGrMinWindowSize = Size(1000, 640);

/// 窗口几何（存 window.json）。
/// 约定：x/y/w/h 始终记「正常（还原）状态」的几何；最大化时只把 maximized 置 true。
/// 这样最大化后还原、或重启后再取消最大化，都能回到最大化前的尺寸（同 Windows 自身行为）。
class GrWindowGeometry {
  final double x, y, w, h;
  final bool maximized;
  const GrWindowGeometry({required this.x, required this.y, required this.w, required this.h, this.maximized = false});

  Map<String, dynamic> toJson() => {'x': x, 'y': y, 'w': w, 'h': h, 'maximized': maximized};

  static GrWindowGeometry? fromJson(Object? m) {
    if (m is! Map) return null;
    final x = m['x'], y = m['y'], w = m['w'], h = m['h'];
    if (x is! num || y is! num || w is! num || h is! num) return null;
    if (w < kGrMinWindowSize.width || h < kGrMinWindowSize.height) return null;
    if (!w.isFinite || !h.isFinite || !x.isFinite || !y.isFinite) return null;
    return GrWindowGeometry(
      x: x.toDouble(),
      y: y.toDouble(),
      w: w.toDouble(),
      h: h.toDouble(),
      maximized: m['maximized'] == true,
    );
  }
}

class GrWindowStore {
  static File get file =>
      File('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}window.json');

  static GrWindowGeometry? read() {
    try {
      if (!file.existsSync()) return null;
      return GrWindowGeometry.fromJson(jsonDecode(file.readAsStringSync()));
    } catch (_) {
      return null;
    }
  }

  static void write(GrWindowGeometry g) {
    try {
      file.writeAsStringSync(jsonEncode(g.toJson()), flush: true);
    } catch (_) {
      // 写失败不影响使用
    }
  }
}

/// 和任一显示器的可视区交集 ≥100×50 才算“看得见”。
Future<bool> _visibleOnSomeDisplay(GrWindowGeometry g) async {
  try {
    final displays = await screenRetriever.getAllDisplays();
    if (displays.isEmpty) return true;
    for (final d in displays) {
      final pos = d.visiblePosition ?? Offset.zero;
      final size = d.visibleSize ?? d.size;
      final left = (g.x > pos.dx) ? g.x : pos.dx;
      final top = (g.y > pos.dy) ? g.y : pos.dy;
      final right = (g.x + g.w < pos.dx + size.width) ? g.x + g.w : pos.dx + size.width;
      final bottom = (g.y + g.h < pos.dy + size.height) ? g.y + g.h : pos.dy + size.height;
      if (right - left >= 100 && bottom - top >= 50) return true;
    }
    return false;
  } catch (_) {
    return true; // 拿不到显示器信息就不挡它
  }
}

GrWindowSaver? _saver;

/// 应用启动时调用：window_manager 初始化 + 显示 + 恢复上次几何 + 开始监听保存。
Future<void> initGrWindow() async {
  try {
    await windowManager.ensureInitialized();
    const options = WindowOptions(
      size: kGrDefaultWindowSize,
      minimumSize: kGrMinWindowSize,
      center: true,
      title: 'Ubuntu Soft Router',
      titleBarStyle: TitleBarStyle.hidden,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
    final g = GrWindowStore.read();
    if (g != null && await _visibleOnSomeDisplay(g)) {
      await windowManager.setBounds(Rect.fromLTWH(g.x, g.y, g.w, g.h));
      // 先摆正常几何再最大化：取消最大化时 Windows 会回到这个正常几何。
      if (g.maximized) await windowManager.maximize();
    }
    _saver ??= GrWindowSaver()..attach();
  } catch (_) {
    // 兜底：退回系统标题栏（不崩溃、功能不受影响）
    try {
      await windowManager.setTitleBarStyle(TitleBarStyle.normal);
    } catch (_) {}
    try {
      await windowManager.show();
    } catch (_) {}
  }
}

/// 几何保存：move/resize/maximize 事件 500ms 防抖 + 2 秒轮询比对兜底
/// （window_manager 的 moved/resized 只在鼠标拖拽结束发；程序化 setBounds / 多屏变化靠轮询兜）。
class GrWindowSaver with WindowListener {
  Timer? _timer;
  GrWindowGeometry? _last; // 最近一次写盘的内容（防重复写）
  GrWindowGeometry? _normal; // 最近一次非最大化（还原）几何
  bool _attached = false;

  void attach() {
    if (_attached) return;
    _attached = true;
    windowManager.addListener(this);
    final g = GrWindowStore.read();
    _last = g;
    _normal = g;
    Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_check()));
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 500), () => unawaited(_check()));
  }

  Future<void> _check() async {
    try {
      // 最小化时 getBounds 是 -32000 之类的占位值，不能写盘（否则下次读出来作废）。
      if (await windowManager.isMinimized()) return;
      final max = await windowManager.isMaximized();
      GrWindowGeometry g;
      if (max) {
        final n = _normal;
        if (n != null) {
          g = GrWindowGeometry(x: n.x, y: n.y, w: n.w, h: n.h, maximized: true);
        } else {
          final b = await windowManager.getBounds();
          g = GrWindowGeometry(x: b.left, y: b.top, w: b.width, h: b.height, maximized: true);
        }
      } else {
        final b = await windowManager.getBounds();
        if (b.width < kGrMinWindowSize.width || b.height < kGrMinWindowSize.height) return;
        g = GrWindowGeometry(x: b.left, y: b.top, w: b.width, h: b.height);
        _normal = g;
      }
      final l = _last;
      if (l != null && l.x == g.x && l.y == g.y && l.w == g.w && l.h == g.h && l.maximized == g.maximized) return;
      _last = g;
      GrWindowStore.write(g);
    } catch (_) {}
  }

  @override
  void onWindowMove() => _schedule();

  @override
  void onWindowResize() => _schedule();

  @override
  void onWindowMoved() => _schedule();

  @override
  void onWindowResized() => _schedule();

  @override
  void onWindowMaximize() => _schedule();

  @override
  void onWindowUnmaximize() => _schedule();
}
