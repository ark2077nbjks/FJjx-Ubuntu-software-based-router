import 'dart:io';

/// 打开系统默认浏览器；仅允许 http/https。P1 不引入额外依赖（Windows 走 cmd start）。
Future<bool> openExternalUrl(String url) async {
  final u = Uri.tryParse(url.trim());
  if (u == null || !(u.scheme == 'http' || u.scheme == 'https')) return false;
  try {
    if (Platform.isWindows) {
      final r = await Process.run('cmd', ['/c', 'start', '', u.toString()]);
      return r.exitCode == 0;
    }
    if (Platform.isMacOS) {
      final r = await Process.run('open', [u.toString()]);
      return r.exitCode == 0;
    }
    final r = await Process.run('xdg-open', [u.toString()]);
    return r.exitCode == 0;
  } catch (_) {
    return false;
  }
}
