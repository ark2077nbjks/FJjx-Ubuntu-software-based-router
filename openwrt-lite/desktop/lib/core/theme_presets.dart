// 主题预设（0.9.1.1 起，纯前端）：设置 → 外观 的多主题来源。
// 只存「种子色 + 风格」：整套界面角色色由 prism_ui 的 HCT 种子算法现场生成，不逐色还原开源色板；
// source 只标注取色来源（开源配色项目，许可见 openwrt-lite/THIRD_PARTY.md 与各仓库原文）。
import 'dart:ui' show Color;

import 'package:prism_ui/prism_ui.dart' show ColorStyle;

class ThemePreset {
  /// 持久化 id（ui_prefs.json 的 themeId），发布后不可改名（只可新增）。
  final String id;

  /// 界面显示名。
  final String name;

  /// 取色来源署名（界面「当前：…」一行与文档用）。
  final String source;

  /// 种子色：交给 prism_ui seededColorScheme 生成亮/暗两套角色色。
  final Color seed;

  /// prism_ui 的调色风格（vivid / tinted / soft / monochrome）。
  final ColorStyle style;

  const ThemePreset({
    required this.id,
    required this.name,
    required this.source,
    required this.seed,
    required this.style,
  });
}

/// 默认主题 id：海峡蓝（= 0.9.0.1 及以前的唯一主题，老用户观感不变）。
const String kDefaultThemeId = 'strait_blue';

/// 默认主题：ui_prefs 缺 themeId、或 themeId 未知时一律回退到它。
const ThemePreset kDefaultThemePreset = ThemePreset(
  id: 'strait_blue',
  name: '海峡蓝',
  source: 'FlClash 默认主色',
  seed: Color(0xFF007AFF),
  style: ColorStyle.vivid,
);

/// 内置主题预设（8 套，顺序即界面展示顺序）。
const List<ThemePreset> kThemePresets = [
  kDefaultThemePreset,
  ThemePreset(
    id: 'aurora_cyan',
    name: '极光青',
    source: '取色自 Nord（MIT）',
    seed: Color(0xFF88C0D0),
    style: ColorStyle.tinted,
  ),
  ThemePreset(
    id: 'dusk_purple',
    name: '暮紫',
    source: '取色自 Catppuccin Mocha Mauve（MIT）',
    seed: Color(0xFFCBA6F7),
    style: ColorStyle.tinted,
  ),
  ThemePreset(
    id: 'sakura_pink',
    name: '樱粉',
    source: '取色自 Catppuccin Mocha Pink（MIT）',
    seed: Color(0xFFF5C2E7),
    style: ColorStyle.soft,
  ),
  ThemePreset(
    id: 'sunset_orange',
    name: '落日橙',
    source: '取色自 Dracula Orange（MIT）',
    seed: Color(0xFFFFB86C),
    style: ColorStyle.vivid,
  ),
  ThemePreset(
    id: 'amber',
    name: '琥珀',
    source: '取色自 Gruvbox（MIT）',
    seed: Color(0xFFD79921),
    style: ColorStyle.tinted,
  ),
  ThemePreset(
    id: 'moss_green',
    name: '苔绿',
    source: '取色自 Catppuccin Mocha Green（MIT）',
    seed: Color(0xFFA6E3A1),
    style: ColorStyle.soft,
  ),
  ThemePreset(
    id: 'graphite',
    name: '石墨',
    source: '中性灰（单色风格）',
    seed: Color(0xFF8E8E93),
    style: ColorStyle.monochrome,
  ),
];

/// 按 id 找内置主题；null / 未知 id 返回 null（调用方回退到 [kDefaultThemePreset]）。
ThemePreset? themePresetById(String? id) {
  if (id == null) return null;
  for (final p in kThemePresets) {
    if (p.id == id) return p;
  }
  return null;
}
