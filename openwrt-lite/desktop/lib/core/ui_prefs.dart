// 界面偏好（0.8.4）：外观 → 液态玻璃档位 + 页面切换动画档位（设置 → 外观）。
// 存 %APPDATA%\GrayRouterDesk\ui_prefs.json（设备本地偏好，不随 config.json 导出/导入，不含任何连接信息）。
// 默认值 = 0.8.3.1 的现状（极致玻璃 + 200ms 淡入淡出），老用户升级后观感不变。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:prism_ui/prism_ui.dart' show LiquidGlassQuality;

import 'config.dart';

/// 液态玻璃档位（对应 prism_ui 的 LiquidGlassQuality，另加关闭）：
///   off      关闭——PrismApp 传 liquidGlass: null，面板/导航退回实色，不跑 liquid_glass.frag 着色器；
///   standard 标准——prism_ui 轻量玻璃（标准折射档，低性能显卡/远程桌面更稳）；
///   ultra    极致——完整 iOS27 液态玻璃着色器（默认，与 0.7.9–0.8.3.1 相同）。
enum GlassMode { off, standard, ultra }

/// 页面切换动画档位（外壳页签切换 / 详情面板等界面动效的强度）：
///   off      关闭——页签瞬间切换，所有界面动效时长归零，并向 prism_ui 注入 disableAnimations；
///   subtle   精简——100ms 淡入；
///   standard 标准——200ms 淡入淡出（默认，与 FlClash FadePageRoute 一致）；
///   soft     柔和——320ms 淡入 + 轻微上移。
enum MotionMode { off, subtle, standard, soft }

class UiPrefs extends ChangeNotifier {
  GlassMode glass;
  MotionMode motion;

  UiPrefs({this.glass = GlassMode.ultra, this.motion = MotionMode.standard});

  /// 测试专用：改写落盘路径。界面测试（appearance_test.dart）指向临时文件，
  /// 避免与 core_test.dart 并行跑时共用真实 %APPDATA% 偏好文件互相干扰；生产恒为 null。
  @visibleForTesting
  static String? debugFilePath;

  static String get filePath =>
      debugFilePath ?? '${AppConfig.dirPath}${Platform.pathSeparator}ui_prefs.json';

  Map<String, dynamic> toJson() => {'version': 1, 'glass': glass.name, 'motion': motion.name};

  factory UiPrefs.fromJson(Map<String, dynamic> j) {
    var g = GlassMode.ultra;
    for (final v in GlassMode.values) {
      if (v.name == j['glass']) g = v;
    }
    var m = MotionMode.standard;
    for (final v in MotionMode.values) {
      if (v.name == j['motion']) m = v;
    }
    return UiPrefs(glass: g, motion: m);
  }

  static Future<UiPrefs> load() async {
    try {
      final f = File(filePath);
      if (!await f.exists()) return UiPrefs();
      final raw = await f.readAsString();
      final j = jsonDecode(raw);
      if (j is Map<String, dynamic>) return UiPrefs.fromJson(j);
      if (j is Map) return UiPrefs.fromJson(j.cast<String, dynamic>());
    } catch (_) {
      // 文件损坏或字段非法时退回默认（与 config.json 一致，不阻塞启动）
    }
    return UiPrefs();
  }

  Future<void> save() async {
    try {
      final dir = Directory(AppConfig.dirPath);
      if (!await dir.exists()) await dir.create(recursive: true);
      await File(filePath).writeAsString(const JsonEncoder.withIndent('  ').convert(toJson()));
    } catch (_) {
      // 写偏好失败不影响本次使用（仅下次启动不保持）
    }
  }

  Future<void> setGlass(GlassMode v) async {
    if (v == glass) return;
    glass = v;
    notifyListeners();
    await save();
  }

  Future<void> setMotion(MotionMode v) async {
    if (v == motion) return;
    motion = v;
    notifyListeners();
    await save();
  }

  Future<void> resetDefaults() async {
    if (glass == GlassMode.ultra && motion == MotionMode.standard) return;
    glass = GlassMode.ultra;
    motion = MotionMode.standard;
    notifyListeners();
    await save();
  }

  // ---------------- 派生值（界面只读这些） ----------------

  /// 传给 PrismApp(liquidGlass:)：off → null（关闭玻璃），其余对应 prism_ui 档位。
  LiquidGlassQuality? get prismLiquidGlass => switch (glass) {
        GlassMode.off => null,
        GlassMode.standard => LiquidGlassQuality.standard,
        GlassMode.ultra => LiquidGlassQuality.ultra,
      };

  /// 页签切换动画时长；off = Duration.zero（外壳直接不包切换动画）。
  Duration get pageDuration => switch (motion) {
        MotionMode.off => Duration.zero,
        MotionMode.subtle => const Duration(milliseconds: 100),
        MotionMode.standard => const Duration(milliseconds: 200),
        MotionMode.soft => const Duration(milliseconds: 320),
      };

  /// 页面切换是否带轻微位移（仅「柔和」档）。
  bool get pageSlide => motion == MotionMode.soft;

  /// 其它界面动效（详情面板 250ms 等）按时长缩放；off → 0。
  Duration scale(Duration base) => switch (motion) {
        MotionMode.off => Duration.zero,
        MotionMode.subtle => Duration(microseconds: (base.inMicroseconds * 0.5).round()),
        MotionMode.standard => base,
        MotionMode.soft => Duration(microseconds: (base.inMicroseconds * 1.3).round()),
      };
}
