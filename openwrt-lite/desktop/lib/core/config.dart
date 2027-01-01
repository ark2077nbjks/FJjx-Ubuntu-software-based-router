// 桌面端配置：存 %APPDATA%\GrayRouterDesk\config.json（不存明文密码）。
import 'dart:convert';
import 'dart:io';

/// 桌面端版本（0.8.3.1 起与路由器端组件包版本解耦：组件包版本见 openwrt-lite/VERSION，
/// 纯前端改动只升这里；pubspec.yaml 的 version 按 pub 规范只能是三段+构建号，写 <前三段>+N）。
const String kAppVersion = '0.10.0';

class AppConfig {
  String host;
  int port;
  String user;
  String authType; // 'key' | 'password'
  String keyPath;
  String hostKey; // 已信任的主机密钥指纹（SHA256:...），首次连接自动写入（TOFU）
  bool rememberPassword;

  AppConfig({
    // 0.10.0：默认留空 = 启动/连接时自动发现（网段扫描 + 兼容候选）；旧配置里已保存的 host 照读。
    this.host = '',
    this.port = 22,
    this.user = 'root',
    this.authType = 'key',
    this.keyPath = '',
    this.hostKey = '',
    this.rememberPassword = true,
  });

  bool get useKey => authType != 'password';

  Map<String, dynamic> toJson() => {
        'version': 1,
        'host': host,
        'port': port,
        'user': user,
        'authType': authType,
        'keyPath': keyPath,
        'hostKey': hostKey,
        'rememberPassword': rememberPassword,
      };

  factory AppConfig.fromJson(Map<String, dynamic> j) {
    final cfg = AppConfig();
    cfg.host = (j['host'] as String?)?.trim().isNotEmpty == true ? (j['host'] as String).trim() : cfg.host;
    final p = j['port'];
    cfg.port = p is int ? p : int.tryParse('${p ?? ''}') ?? 22;
    cfg.user = (j['user'] as String?)?.trim().isNotEmpty == true ? (j['user'] as String).trim() : 'root';
    cfg.authType = j['authType'] == 'password' ? 'password' : 'key';
    cfg.keyPath = (j['keyPath'] as String?) ?? '';
    cfg.hostKey = (j['hostKey'] as String?) ?? '';
    cfg.rememberPassword = j['rememberPassword'] != false;
    return cfg;
  }

  /// Android 等移动平台没有 %APPDATA%：由 main() 启动时用 path_provider 取应用私有目录后写入这里。
  static String? dirOverride;

  static String get dirPath {
    final o = dirOverride;
    if (o != null && o.isNotEmpty) return o;
    final env = Platform.environment;
    final appData = env['APPDATA'];
    if (appData != null && appData.isNotEmpty) {
      return '$appData${Platform.pathSeparator}GrayRouterDesk';
    }
    final home = env['HOME'] ?? env['USERPROFILE'] ?? '.';
    return '$home${Platform.pathSeparator}.config${Platform.pathSeparator}GrayRouterDesk';
  }

  static String get filePath => '$dirPath${Platform.pathSeparator}config.json';

  static Future<AppConfig> load() async {
    try {
      final f = File(filePath);
      if (!await f.exists()) return AppConfig();
      final raw = await f.readAsString();
      final j = jsonDecode(raw);
      if (j is Map<String, dynamic>) return AppConfig.fromJson(j);
      if (j is Map) return AppConfig.fromJson(j.cast<String, dynamic>());
    } catch (_) {
      // 配置损坏时退回默认配置，不阻塞启动
    }
    return AppConfig();
  }

  Future<void> save() async {
    try {
      final dir = Directory(dirPath);
      if (!await dir.exists()) await dir.create(recursive: true);
      final f = File(filePath);
      await f.writeAsString(const JsonEncoder.withIndent('  ').convert(toJson()));
    } catch (_) {
      // 写配置失败不影响本次使用（仅下次启动不带记忆）
    }
  }
}
