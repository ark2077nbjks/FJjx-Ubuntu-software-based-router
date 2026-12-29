// 外观配置（纯 Dart，不依赖 Flutter/UI）：主题模式与主题预设取值、落盘字符串与中文标签。
// config.json 的 themeMode / themePreset 字段使用 storageKey；未知/旧配置缺省 = 深色 + 深海蓝。

enum GrThemeMode { dark, light, system }

extension GrThemeModeX on GrThemeMode {
  String get storageKey => switch (this) {
        GrThemeMode.dark => 'dark',
        GrThemeMode.light => 'light',
        GrThemeMode.system => 'system',
      };

  String get label => switch (this) {
        GrThemeMode.dark => '深色',
        GrThemeMode.light => '浅色',
        GrThemeMode.system => '跟随系统',
      };
}

GrThemeMode grThemeModeFromStorage(Object? raw) {
  return switch (raw?.toString().trim().toLowerCase()) {
    'light' => GrThemeMode.light,
    'system' => GrThemeMode.system,
    _ => GrThemeMode.dark,
  };
}

/// 内置主题预设：6 套，均提供深/浅两套显式调色板（见 ui/theme_presets.dart）。
enum GrThemePreset { deepSea, turquoise, tundra, amber, crimson, violet }

extension GrThemePresetX on GrThemePreset {
  String get storageKey => switch (this) {
        GrThemePreset.deepSea => 'deep_sea',
        GrThemePreset.turquoise => 'turquoise',
        GrThemePreset.tundra => 'tundra',
        GrThemePreset.amber => 'amber',
        GrThemePreset.crimson => 'crimson',
        GrThemePreset.violet => 'violet',
      };

  String get label => switch (this) {
        GrThemePreset.deepSea => '深海蓝',
        GrThemePreset.turquoise => '松石青',
        GrThemePreset.tundra => '苔原绿',
        GrThemePreset.amber => '琥珀',
        GrThemePreset.crimson => '绯霞',
        GrThemePreset.violet => '暮山紫',
      };

  String get description => switch (this) {
        GrThemePreset.deepSea => '默认 · 稳定蓝灰',
        GrThemePreset.turquoise => '冷静 · 青蓝',
        GrThemePreset.tundra => '自然 · 松绿',
        GrThemePreset.amber => '暖调 · 琥珀',
        GrThemePreset.crimson => '醒目 · 绯红',
        GrThemePreset.violet => '克制 · 暮紫',
      };
}

GrThemePreset grThemePresetFromStorage(Object? raw) {
  return switch (raw?.toString().trim().toLowerCase()) {
    'turquoise' => GrThemePreset.turquoise,
    'tundra' => GrThemePreset.tundra,
    'amber' => GrThemePreset.amber,
    'crimson' => GrThemePreset.crimson,
    'violet' => GrThemePreset.violet,
    _ => GrThemePreset.deepSea,
  };
}
