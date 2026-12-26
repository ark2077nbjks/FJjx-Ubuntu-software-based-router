// 外观配置（纯 Dart，不依赖 Flutter/UI）：主题模式取值、落盘字符串与中文标签。
// config.json 的 themeMode 字段使用 storageKey；未知/旧配置缺省 = 深色（保持原界面）。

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
