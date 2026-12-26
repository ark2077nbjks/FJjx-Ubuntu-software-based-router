// 界面偏好（0.8.4 起）：外观 → 液态玻璃档位 + 页面切换动画档位（设置 → 外观）。
// 0.8.4.1：页面切换动画改为 FlClash 同款三档「无 / 平滑 / 淡出」，旧档位（off/subtle/standard/soft）读取时自动迁移。
// 0.9.1.1：多主题（主题预设 id + 明暗三档 深色/浅色/跟随系统 + 纯黑背景 OLED）；version 2 旧文件读取时自动迁移
//   （旧文件没有这三个字段 → 海峡蓝 + 深色 + 非纯黑，与旧版观感零变化）。
// 存 %APPDATA%\GrayRouterDesk\ui_prefs.json（设备本地偏好，不随 config.json 导出/导入，不含任何连接信息）。
// 默认值 = 极致液态玻璃 + 平滑切换（像手机一样的水平页面滑动，FlClash「滑动」同款）+ 海峡蓝 + 深色。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:prism_ui/prism_ui.dart' show LiquidGlassQuality, ThemeMode;

import 'config.dart';
import 'theme_presets.dart';

/// 液态玻璃档位（对应 prism_ui 的 LiquidGlassQuality，另加关闭）：
///   off      关闭——PrismApp 传 liquidGlass: null，面板/导航退回实色，不跑 liquid_glass.frag 着色器；
///   standard 标准——prism_ui 轻量玻璃（标准折射档，低性能显卡/远程桌面更稳）；
///   ultra    极致——完整 iOS27 液态玻璃着色器（默认，与 0.7.9–0.8.3.1 相同）。
enum GlassMode { off, standard, ultra }

/// 页面切换动画档位（0.8.4.1 起，FlClash 同款三档）：
///   none   无——页签瞬间切换，界面动效时长归零，并向 prism_ui 注入 disableAnimations；
///   smooth 平滑——手机/FlClash「滑动」同款：新旧页随页签顺序整幅水平滑动（300ms，easeOut）；
///   fade   淡出——FlClash「淡入」同款：旧页淡出、新页淡入交叉淡化（220ms，easeInOut）。
enum MotionMode { none, smooth, fade }

/// 明暗档位（0.9.1.1 起，设置 → 外观）：深色 / 浅色 / 跟随系统（Windows 应用主题，实时响应）。
enum ThemeBrightnessMode { dark, light, system }

class UiPrefs extends ChangeNotifier {
  GlassMode glass;
  MotionMode motion;

  /// 主题预设 id（见 core/theme_presets.dart）；未知值读取时回退默认。
  String themeId;

  /// 明暗档位，默认深色（与 0.9.0.1 及以前一致）。
  ThemeBrightnessMode brightnessMode;

  /// 纯黑背景（OLED）：只在深色下把表面改纯黑（prism_ui toPureBlack），浅色不受影响。
  bool pureBlack;

  UiPrefs({
    this.glass = GlassMode.ultra,
    this.motion = MotionMode.smooth,
    String themeId = kDefaultThemeId,
    this.brightnessMode = ThemeBrightnessMode.dark,
    this.pureBlack = false,
  }) : themeId = themePresetById(themeId)?.id ?? kDefaultThemeId;

  /// 测试专用：改写落盘路径。界面测试（appearance_test.dart）指向临时文件，
  /// 避免与 core_test.dart 并行跑时共用真实 %APPDATA% 偏好文件互相干扰；生产恒为 null。
  @visibleForTesting
  static String? debugFilePath;

  static String get filePath =>
      debugFilePath ?? '${AppConfig.dirPath}${Platform.pathSeparator}ui_prefs.json';

  Map<String, dynamic> toJson() => {
        'version': 3,
        'themeId': themeId,
        'brightness': brightnessMode.name,
        'pureBlack': pureBlack,
        'glass': glass.name,
        'motion': motion.name,
      };

  /// 0.8.4 旧动画档位 → 0.8.4.1 三档：
  ///   off→none；subtle（100ms 淡入）→fade；standard（旧默认 200ms 淡入淡出）与 soft（带位移）→smooth（新默认）。
  static const Map<String, MotionMode> _legacyMotion = {
    'off': MotionMode.none,
    'subtle': MotionMode.fade,
    'standard': MotionMode.smooth,
    'soft': MotionMode.smooth,
  };

  factory UiPrefs.fromJson(Map<String, dynamic> j) {
    var g = GlassMode.ultra;
    for (final v in GlassMode.values) {
      if (v.name == j['glass']) g = v;
    }
    var m = MotionMode.smooth;
    final raw = j['motion'];
    for (final v in MotionMode.values) {
      if (v.name == raw) m = v;
    }
    if (raw is String) m = _legacyMotion[raw] ?? m;
    // 0.9.1.1：v2 旧文件没有下列字段（或值非法）→ 默认主题/深色/非纯黑，旧用户观感不变。
    final theme = themePresetById(j['themeId'])?.id ?? kDefaultThemeId;
    var b = ThemeBrightnessMode.dark;
    for (final v in ThemeBrightnessMode.values) {
      if (v.name == j['brightness']) b = v;
    }
    final pb = j['pureBlack'] == true;
    return UiPrefs(glass: g, motion: m, themeId: theme, brightnessMode: b, pureBlack: pb);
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

  /// 切换主题预设；未知 id 回退默认（海峡蓝）。同值不通知、不写盘。
  Future<void> setTheme(String id) async {
    final v = themePresetById(id)?.id ?? kDefaultThemeId;
    if (v == themeId) return;
    themeId = v;
    notifyListeners();
    await save();
  }

  Future<void> setBrightnessMode(ThemeBrightnessMode v) async {
    if (v == brightnessMode) return;
    brightnessMode = v;
    notifyListeners();
    await save();
  }

  Future<void> setPureBlack(bool v) async {
    if (v == pureBlack) return;
    pureBlack = v;
    notifyListeners();
    await save();
  }

  /// 全部外观偏好是否都是出厂默认（海峡蓝 + 深色 + 非纯黑 + 极致玻璃 + 平滑动画）。
  bool get isDefault =>
      glass == GlassMode.ultra &&
      motion == MotionMode.smooth &&
      themeId == kDefaultThemeId &&
      brightnessMode == ThemeBrightnessMode.dark &&
      !pureBlack;

  Future<void> resetDefaults() async {
    if (isDefault) return;
    glass = GlassMode.ultra;
    motion = MotionMode.smooth;
    themeId = kDefaultThemeId;
    brightnessMode = ThemeBrightnessMode.dark;
    pureBlack = false;
    notifyListeners();
    await save();
  }

  // ---------------- 派生值（界面只读这些） ----------------

  /// 当前主题预设（themeId 恒为合法 id，见构造与 fromJson 的回退）。
  ThemePreset get themePreset => themePresetById(themeId) ?? kDefaultThemePreset;

  /// 传给 PrismApp(themeMode:)：深色/浅色/跟随系统（跟随系统读 Windows 应用主题，由 PrismApp 实时响应）。
  ThemeMode get prismThemeMode => switch (brightnessMode) {
        ThemeBrightnessMode.dark => ThemeMode.dark,
        ThemeBrightnessMode.light => ThemeMode.light,
        ThemeBrightnessMode.system => ThemeMode.system,
      };

  /// 传给 PrismApp(liquidGlass:)：off → null（关闭玻璃），其余对应 prism_ui 档位。
  LiquidGlassQuality? get prismLiquidGlass => switch (glass) {
        GlassMode.off => null,
        GlassMode.standard => LiquidGlassQuality.standard,
        GlassMode.ultra => LiquidGlassQuality.ultra,
      };

  /// 是否关闭全部界面动效（「无」档）：注入 disableAnimations，自有动效时长归零。
  bool get animationsDisabled => motion == MotionMode.none;

  /// 页签切换动画时长（与 GrPageMotion / FlClash 同款参数）：无为 0；平滑 300ms；淡出 220ms。
  Duration get pageDuration => switch (motion) {
        MotionMode.none => Duration.zero,
        MotionMode.smooth => const Duration(milliseconds: 300),
        MotionMode.fade => const Duration(milliseconds: 220),
      };

  /// 其它界面动效（详情面板/侧栏展开 250ms 等）：「无」档归零，平滑/淡出保持基准。
  Duration scale(Duration base) => motion == MotionMode.none ? Duration.zero : base;
}
