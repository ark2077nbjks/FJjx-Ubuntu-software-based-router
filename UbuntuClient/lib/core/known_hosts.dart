import 'dart:convert';
import 'dart:io';

/// 主机指纹判定（纯函数，便于单测）。
enum HostKeyVerdict { ok, firstSeen, changed }

HostKeyVerdict checkHostKey(String? known, String seen) {
  if (known == null || known.isEmpty) return HostKeyVerdict.firstSeen;
  return known == seen ? HostKeyVerdict.ok : HostKeyVerdict.changed;
}

/// 已信任的 SSH 主机指纹（exe 同目录 known_hosts.json，TOFU）。
/// 结构：`{"host:port": {"type": "ssh-ed25519", "fp": "SHA256:..."}}`（键是 主机:端口）
class KnownHosts {
  static File get _file =>
      File('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}known_hosts.json');

  static String _key(String host, int port) => '$host:$port';

  static Map<String, dynamic> _load() {
    try {
      if (!_file.existsSync()) return <String, dynamic>{};
      final raw = jsonDecode(_file.readAsStringSync());
      if (raw is Map<String, dynamic>) return raw;
    } catch (_) {
      // 坏文件 → 当没有（重新走首见确认）
    }
    return <String, dynamic>{};
  }

  static void _save(Map<String, dynamic> m) {
    try {
      _file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(m));
    } catch (_) {
      // 写不了不致命：下次还会再问一次
    }
  }

  /// 已记录指纹的键（`host:port`）——连接页「自动查找」的候选来源之一。
  static List<String> keys() => _load().keys.toList(growable: false);

  /// 记录的主机指纹（`SHA256:...`）；没有 → null。
  static String? lookup(String host, int port) {
    final e = _load()[_key(host, port)];
    if (e is Map) {
      final fp = e['fp'];
      if (fp is String && fp.isNotEmpty) return fp;
    }
    return null;
  }

  static void trust(String host, int port, String type, String fp) {
    final m = _load();
    m[_key(host, port)] = {'type': type, 'fp': fp};
    _save(m);
  }

  static void forget(String host, int port) {
    final m = _load();
    if (m.remove(_key(host, port)) != null) _save(m);
  }
}
