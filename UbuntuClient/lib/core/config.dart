import 'dart:convert';
import 'dart:io';

import 'appearance.dart';

/// 连接配置（落盘到 exe 同目录 config.json；密码不落盘）。
class AppConfig {
  String host;
  int port;
  String user;
  String keyPath;
  bool autoConnect; // 启动时自动连接（config.json 的 autoConnect）
  String themeMode; // 外观模式：dark / light / system（缺省 dark，保持旧界面）
  String themePreset; // 主题预设：deep_sea / turquoise / tundra / amber / crimson / violet（缺省 deep_sea）

  /// 仅内存，不写进 config.json。
  String password;

  AppConfig({
    this.host = '192.168.60.1',
    this.port = 22,
    this.user = '',
    this.keyPath = '',
    this.autoConnect = false,
    this.themeMode = 'dark',
    this.themePreset = 'deep_sea',
    this.password = '',
  });

  Map<String, dynamic> toJson() => {
        'host': host,
        'port': port,
        'user': user,
        'keyPath': keyPath,
        'autoConnect': autoConnect,
        'themeMode': grThemeModeFromStorage(themeMode).storageKey,
        'themePreset': grThemePresetFromStorage(themePreset).storageKey,
      };

  factory AppConfig.fromJson(Map<String, dynamic> m) => AppConfig(
        host: (m['host'] ?? '192.168.60.1').toString(),
        port: (m['port'] is num) ? (m['port'] as num).toInt() : 22,
        user: (m['user'] ?? '').toString(),
        keyPath: (m['keyPath'] ?? '').toString(),
        autoConnect: m['autoConnect'] == true,
        themeMode: grThemeModeFromStorage(m['themeMode']).storageKey,
        themePreset: grThemePresetFromStorage(m['themePreset']).storageKey,
      );

  static File get _file =>
      File('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}config.json');

  static AppConfig load() {
    try {
      if (_file.existsSync()) {
        final raw = jsonDecode(_file.readAsStringSync());
        if (raw is Map<String, dynamic>) return AppConfig.fromJson(raw);
      }
    } catch (_) {
      // 读不到/坏文件 → 用默认值
    }
    return AppConfig();
  }

  void save() {
    try {
      _file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(toJson()));
    } catch (_) {
      // 存不了不致命（内存里仍可用）
    }
  }
}
