// 主题：与 FlClash 相同的 prism_ui 设计系统（种子色 + ColorStyle + 亮/暗由 prism_ui HCT 算法生成）。
// 0.9.1.1 起支持多主题预设（见 core/theme_presets.dart，设置 → 外观切换）：
//   - 默认仍是海峡蓝 #007AFF vivid 深色（与 0.9.0.1 及以前一致，老用户观感不变）；
//   - 「纯黑背景（OLED）」只改深色表面（prism_ui toPureBlack），浅色不受影响；
//   - 相同 (种子, 风格, 亮度, 纯黑) 复用同一 ThemeData 实例：避免每帧重建，也让 PrismApp 内置的
//     ThemeCrossFade 只在主题真的变化时才做一次性快照淡出（玻璃/动画档位变化不触发）。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/theme_presets.dart';

/// FlClash 默认主色（= 默认预设「海峡蓝」的种子色）。
const Color kGrSeed = Color(0xFF007AFF);

const List<String> _kFontFallback = [
  'Microsoft YaHei UI',
  'Microsoft YaHei',
  'PingFang SC',
  'Noto Sans CJK SC',
  'sans-serif',
];

final Map<(int, int, int, bool), ThemeData> _grThemeCache = {};

/// 构造 GrayRouter 桌面端主题：预设 + 亮度（+ 深色纯黑）。
/// 结果按 (种子色, 风格, 亮度, 纯黑) 缓存，同一组合恒返回同一实例。
ThemeData buildGrTheme(Brightness brightness, {ThemePreset? preset, bool pureBlack = false}) {
  final p = preset ?? kDefaultThemePreset;
  final key = (p.seed.toARGB32(), p.style.index, brightness.index, pureBlack);
  final hit = _grThemeCache[key];
  if (hit != null) return hit;
  final scheme = seededColorScheme(seedColor: p.seed, brightness: brightness, style: p.style);
  final theme = ThemeData(
    // toPureBlack 只在 深色 + isPureBlack 时生效；浅色原样返回。
    colorScheme: scheme.toPureBlack(pureBlack),
    fontFamily: 'Segoe UI',
    fontFamilyFallback: _kFontFallback,
  );
  _grThemeCache[key] = theme;
  return theme;
}
