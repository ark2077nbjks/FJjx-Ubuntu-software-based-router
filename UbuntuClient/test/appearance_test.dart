// 外观偏好：config.json 的 themeMode 解析、缺省/非法值回退、落盘字段与 AppState 切换。
import 'package:flutter_test/flutter_test.dart';
import 'package:ubuntu_soft_router/core/app_state.dart';
import 'package:ubuntu_soft_router/core/appearance.dart';
import 'package:ubuntu_soft_router/core/config.dart';

void main() {
  test('主题模式取值、标签与落盘键一一对应', () {
    expect(GrThemeMode.dark.storageKey, 'dark');
    expect(GrThemeMode.light.storageKey, 'light');
    expect(GrThemeMode.system.storageKey, 'system');
    expect(GrThemeMode.dark.label, '深色');
    expect(GrThemeMode.light.label, '浅色');
    expect(GrThemeMode.system.label, '跟随系统');
  });

  test('themeMode 缺省/未知值回退深色，大小写与空白归一', () {
    expect(grThemeModeFromStorage(null), GrThemeMode.dark);
    expect(grThemeModeFromStorage(''), GrThemeMode.dark);
    expect(grThemeModeFromStorage('nope'), GrThemeMode.dark);
    expect(grThemeModeFromStorage('light'), GrThemeMode.light);
    expect(grThemeModeFromStorage(' SYSTEM '), GrThemeMode.system);
  });

  test('AppConfig 旧配置缺 themeMode 时默认深色，新配置可往返', () {
    final old = AppConfig.fromJson({'host': '192.168.60.1', 'port': 22, 'user': 'zy-star'});
    expect(old.themeMode, 'dark');
    final light = AppConfig.fromJson({...old.toJson(), 'themeMode': 'light'});
    expect(light.themeMode, 'light');
    final sys = AppConfig.fromJson({...old.toJson(), 'themeMode': 'system'});
    expect(sys.toJson()['themeMode'], 'system');
    final invalid = AppConfig.fromJson({...old.toJson(), 'themeMode': 'neon'});
    expect(invalid.themeMode, 'dark');
  });

  test('主题预设 6 套取值与标签完整，缺省/未知值回退深海蓝，大小写与空白归一', () {
    expect(GrThemePreset.values.length, 6);
    expect(GrThemePreset.deepSea.storageKey, 'deep_sea');
    expect(GrThemePreset.deepSea.label, '深海蓝');
    expect(GrThemePreset.turquoise.storageKey, 'turquoise');
    expect(GrThemePreset.tundra.label, '苔原绿');
    expect(GrThemePreset.amber.label, '琥珀');
    expect(GrThemePreset.crimson.label, '绯霞');
    expect(GrThemePreset.violet.label, '暮山紫');
    expect(grThemePresetFromStorage(null), GrThemePreset.deepSea);
    expect(grThemePresetFromStorage('nope'), GrThemePreset.deepSea);
    expect(grThemePresetFromStorage(' VIOLET '), GrThemePreset.violet);
  });

  test('AppConfig 旧配置缺 themePreset 时默认深海蓝，新配置可往返并校验非法值', () {
    final old = AppConfig.fromJson({'host': '192.168.60.1', 'port': 22, 'user': 'zy-star'});
    expect(old.themePreset, 'deep_sea');
    expect(old.toJson()['themePreset'], 'deep_sea');
    final violet = AppConfig.fromJson({...old.toJson(), 'themePreset': 'violet'});
    expect(violet.themePreset, 'violet');
    expect(violet.toJson()['themePreset'], 'violet');
    final invalid = AppConfig.fromJson({...old.toJson(), 'themePreset': 'neon'});
    expect(invalid.themePreset, 'deep_sea');
    // 旧配置缺 themeMode 同样保留深色。
    expect(old.themeMode, 'dark');
  });

  test('AppState.setThemePreset 更新配置并通知，重复设置不重复通知', () {
    final state = AppState(AppConfig());
    var notices = 0;
    state.addListener(() => notices++);
    expect(state.themePreset, GrThemePreset.deepSea);
    state.setThemePreset(GrThemePreset.amber);
    expect(state.themePreset, GrThemePreset.amber);
    expect(state.config.themePreset, 'amber');
    expect(notices, 1);
    state.setThemePreset(GrThemePreset.amber);
    expect(notices, 1);
    state.setThemePreset(GrThemePreset.violet);
    expect(notices, 2);
    state.dispose();
  });

  test('AppState.setThemeMode 更新内存配置并通知，重复设置不重复通知', () {
    final state = AppState(AppConfig());
    var notices = 0;
    state.addListener(() => notices++);
    expect(state.themeMode, GrThemeMode.dark);
    state.setThemeMode(GrThemeMode.light);
    expect(state.themeMode, GrThemeMode.light);
    expect(state.config.themeMode, 'light');
    expect(notices, 1);
    state.setThemeMode(GrThemeMode.light);
    expect(notices, 1);
    state.setThemeMode(GrThemeMode.system);
    expect(state.themeMode, GrThemeMode.system);
    expect(notices, 2);
    state.dispose();
  });
}
