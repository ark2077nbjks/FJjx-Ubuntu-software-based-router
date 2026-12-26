// 桌面端在线更新（0.8.0）：GitHub Releases 手动检查 + 安装版一键静默更新。
//
// 形态对标 FlClash（GPL-3.0，见 assets/licenses/FlClash-GPL-3.0.txt）：
//   · 安装版（exe 目录存在 Inno Setup 写的 unins000.exe）：查到新版本 → 下载 setup 安装包 →
//     sha256 校验 → 以 /SILENT /SUPPRESSMSGBOXES /NORESTART /SP- /updatefrom=<pid> 启动安装器 →
//     应用随即退出；安装器等旧进程退出后覆盖安装并自动重启（见 windows/packaging/exe/inno_setup.iss）。
//   · 便携版（zip 解压，无 unins000.exe）：不自动替换，改为打开发布页手动下载。
//   · 只做手动检查（用户点按钮），不做启动静默检查。
// 配置在 %APPDATA%\GrayRouterDesk（见 AppConfig），不在安装目录，覆盖安装不丢配置与账号。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';

import 'config.dart';
import 'models.dart';

/// 发布仓库与入口。
const String kRepoSlug = 'ark2077nbjks/FJjx-Ubuntu-software-based-router';
const String kReleasesApiUrl = 'https://api.github.com/repos/$kRepoSlug/releases?per_page=30';
const String kReleasesHtmlUrl = 'https://github.com/$kRepoSlug/releases';

/// 发版资产命名（必须与 tool/pack_release.py 一致）。
String setupAssetName(String version) => 'grayrouter-desk-$version-windows-x64-setup.exe';
String setupShaAssetName(String version) => '${setupAssetName(version)}.sha256';

/// 安卓版安装包资产命名（必须与 tool/pack_release.py --android 一致）：
/// Android 端「下载并更新」下载它 → sha256 校验 → 交系统安装器弹安装界面。
String apkAssetName(String version) => 'grayrouter-desk-$version-android.apk';
String apkShaAssetName(String version) => '${apkAssetName(version)}.sha256';

String _join(String dir, String name) {
  final sep = Platform.pathSeparator;
  final base = dir.endsWith(sep) || dir.endsWith('/') ? dir.substring(0, dir.length - 1) : dir;
  return '$base$sep$name';
}

// ---------------- 纯函数（单测覆盖） ----------------

/// `openwrt-lite-v0.8.3` → `0.8.3`；`openwrt-lite-v0.8.3.1` → `0.8.3.1`。
/// 0.8.3.1 起支持四段（纯前端版本，如 0.8.3.1）；只认正式版 3~4 段数字版本，其它 tag 返回 null。
/// 注意：0.8.3 及更早的客户端只认三段，看不到四段 tag 的新版（那一次需手动安装）。
String? desktopVersionFromTag(String tag) {
  final m = RegExp(r'^openwrt-lite-v(\d+(?:\.\d+){2,3})$').firstMatch(tag.trim());
  return m?.group(1);
}

/// 从 GitHub `/releases` JSON 里挑出版本号最高的正式版：
/// 排除 draft / prerelease，tag 必须是 openwrt-lite-v*，且带 setup 安装包资产。
DeskRelease? pickLatestDesktopRelease(List<dynamic> releases) {
  DeskRelease? best;
  for (final raw in releases) {
    if (raw is! Map) continue;
    if (raw['draft'] == true || raw['prerelease'] == true) continue;
    final tag = '${raw['tag_name'] ?? ''}';
    final ver = desktopVersionFromTag(tag);
    if (ver == null) continue;
    final assets = raw['assets'];
    if (assets is! List) continue;
    DeskAsset? setup;
    DeskAsset? sha;
    DeskAsset? apk;
    DeskAsset? apkSha;
    for (final a in assets) {
      if (a is! Map) continue;
      final name = '${a['name'] ?? ''}';
      final url = '${a['browser_download_url'] ?? ''}';
      if (url.isEmpty) continue;
      final size = a['size'] is int ? a['size'] as int : 0;
      if (name == setupAssetName(ver)) setup = DeskAsset(name: name, url: url, size: size);
      if (name == setupShaAssetName(ver)) sha = DeskAsset(name: name, url: url, size: size);
      if (name == apkAssetName(ver)) apk = DeskAsset(name: name, url: url, size: size);
      if (name == apkShaAssetName(ver)) apkSha = DeskAsset(name: name, url: url, size: size);
    }
    if (setup == null) continue;
    if (best == null || (compareVersion(ver, best.version) ?? 0) > 0) {
      best = DeskRelease(
        tag: tag,
        version: ver,
        notes: '${raw['body'] ?? ''}',
        htmlUrl: '${raw['html_url'] ?? kReleasesHtmlUrl}',
        setup: setup,
        sha256: sha,
        apk: apk,
        apkSha256: apkSha,
      );
    }
  }
  return best;
}

/// 解析发布资产 `.sha256`（格式 `<64位hex>  <文件名>`，由发版脚本生成）。
/// 返回小写 hex；格式不对、或给了 [expectName] 而文件名不符（防止拿错资产）时返回 null。
String? parseSha256File(String text, {String? expectName}) {
  for (final line in const LineSplitter().convert(text)) {
    final t = line.trim();
    if (t.isEmpty) continue;
    final m = RegExp(r'^([0-9a-fA-F]{64})(?:\s+\*?(.*))?$').firstMatch(t);
    if (m == null) return null;
    final name = (m.group(2) ?? '').trim();
    if (expectName != null && name.isNotEmpty && name != expectName) return null;
    return m.group(1)!.toLowerCase();
  }
  return null;
}

/// 安装版判定：Inno Setup 会在安装目录生成 unins000.exe；便携 zip 没有。
bool installedBuildAt(String exeDir) {
  return File(_join(exeDir, 'unins000.exe')).existsSync();
}

/// 当前进程是不是「安装版」（直接看 exe 旁的 unins000.exe）。
bool get isInstalledWindowsBuild {
  if (!Platform.isWindows) return false;
  return installedBuildAt(File(Platform.resolvedExecutable).parent.path);
}

/// 传给 setup.exe 的参数（与 inno_setup.iss 的 {param:updatefrom} 对应，FlClash 同款）。
/// 0.8.2 起可选 `/LOG=<安装日志>`：排查自动更新失败时看安装器日志，不改变静默接替流程。
List<String> windowsUpdateArguments(int pid, {String? logPath}) {
  return [
    '/SILENT',
    '/SUPPRESSMSGBOXES',
    '/NORESTART',
    '/SP-',
    '/updatefrom=$pid',
    if (logPath != null && logPath.isNotEmpty) '/LOG=$logPath',
  ];
}

/// 下载的安装包放这里：系统临时目录\GrayRouterDeskUpdate（安装器会自己读取并覆盖安装）。
String get updateDownloadDir => _join(Directory.systemTemp.path, 'GrayRouterDeskUpdate');

/// 在线更新排查日志（0.8.3 起）：%TEMP%\GrayRouterDeskUpdate\update-trace.log，逐行追加。
/// 只用于排查「检查/下载/校验/启动安装器」哪一步出了问题；写失败一律忽略，不影响更新流程。
void updateTrace(String msg) {
  try {
    final dir = Directory(updateDownloadDir);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final f = File(_join(dir.path, 'update-trace.log'));
    final ts = DateTime.now().toIso8601String();
    f.writeAsStringSync('$ts  $msg\n', mode: FileMode.append, flush: true);
  } catch (_) {}
}

/// 用系统默认方式打开外链（Windows: cmd start；Android: url_launcher；与 AppState.openWeb 同法）。
Future<void> openExternalUrl(String url) async {
  try {
    if (Platform.isAndroid) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } else if (Platform.isWindows) {
      await Process.run('cmd', ['/c', 'start', '', url]);
    } else if (Platform.isMacOS) {
      await Process.run('open', [url]);
    } else {
      await Process.run('xdg-open', [url]);
    }
  } catch (_) {
    // 打不开浏览器不影响其它功能
  }
}

// ---------------- 数据模型 ----------------

class DeskAsset {
  final String name;
  final String url;
  final int size;

  const DeskAsset({required this.name, required this.url, this.size = 0});
}

/// GitHub release 里挑出来的「可在线更新的桌面端正式版」。
class DeskRelease {
  final String tag;
  final String version;
  final String notes;
  final String htmlUrl;
  final DeskAsset setup;
  final DeskAsset? sha256;

  /// 安卓安装包（该版本发布了安卓包才有；Android 端一键更新用）。
  final DeskAsset? apk;
  final DeskAsset? apkSha256;

  const DeskRelease({
    required this.tag,
    required this.version,
    required this.notes,
    required this.htmlUrl,
    required this.setup,
    this.sha256,
    this.apk,
    this.apkSha256,
  });
}

class DeskUpdateException implements Exception {
  final String message;
  const DeskUpdateException(this.message);

  @override
  String toString() => message;
}

// ---------------- 网络 / 校验（IO） ----------------

const String _ua = 'GrayRouterDesk/$kAppVersion';

/// 安卓原生安装通道（android/app/src/main/kotlin/.../MainActivity.kt）：
/// canRequestInstall / openInstallSettings / installApk。
const MethodChannel _installApkChannel = MethodChannel('com.grayrouter.grayrouter_desk/install');

String _friendlyError(Object? e) {
  if (e is DeskUpdateException) return e.message;
  if (e is TimeoutException) return '连接 GitHub 超时，请检查网络后重试';
  if (e is HandshakeException) return '与 GitHub 的 TLS 握手失败，请检查网络或系统时间后重试';
  if (e is SocketException) {
    final m = e.message.isNotEmpty ? e.message : (e.osError?.message ?? '网络不可达');
    return '无法连接 GitHub：$m';
  }
  if (e is HttpException) return 'HTTP 错误：${e.message}';
  if (e is FormatException) return 'GitHub 响应解析失败：${e.message}';
  return '$e';
}

/// GET 文本（GitHub API / .sha256 文件），带 UA、超时与重试。
Future<String> _getText(
  String url, {
  int attempts = 3,
  Duration timeout = const Duration(seconds: 25),
}) async {
  Object? last;
  for (var i = 0; i < attempts; i++) {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(timeout);
      req.headers.set(HttpHeaders.userAgentHeader, _ua);
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join().timeout(timeout);
      if (resp.statusCode == 200) return body;
      if (resp.statusCode == 404) throw DeskUpdateException('GitHub 返回 404（$url）');
      if (resp.statusCode == 403) {
        throw const DeskUpdateException('GitHub API 拒绝了请求（403，可能触发匿名访问限流），请稍后再试');
      }
      throw DeskUpdateException('GitHub 返回 HTTP ${resp.statusCode}');
    } on DeskUpdateException {
      rethrow;
    } catch (e) {
      last = e;
    } finally {
      client.close(force: true);
    }
    if (i + 1 < attempts) {
      await Future<void>.delayed(Duration(milliseconds: 1200 * (i + 1)));
    }
  }
  throw DeskUpdateException(_friendlyError(last));
}

/// 下载文件到 [destPath]（先写 .part 再改名），带重试与进度回调。
Future<void> _downloadTo(
  String url,
  String destPath, {
  int attempts = 3,
  void Function(int received, int total)? onProgress,
}) async {
  Object? last;
  for (var i = 0; i < attempts; i++) {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 25);
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 25));
      req.headers.set(HttpHeaders.userAgentHeader, _ua);
      final resp = await req.close().timeout(const Duration(seconds: 25));
      if (resp.statusCode != 200) {
        throw DeskUpdateException('下载失败：GitHub 返回 HTTP ${resp.statusCode}');
      }
      final total = resp.contentLength > 0 ? resp.contentLength : 0;
      var received = 0;
      final tmp = File('$destPath.part');
      if (await tmp.exists()) await tmp.delete();
      final sink = tmp.openWrite();
      try {
        await for (final chunk in resp.timeout(const Duration(seconds: 30))) {
          sink.add(chunk);
          received += chunk.length;
          onProgress?.call(received, total);
        }
      } finally {
        await sink.close();
      }
      final target = File(destPath);
      if (await target.exists()) await target.delete();
      await tmp.rename(destPath);
      return;
    } on DeskUpdateException {
      rethrow;
    } catch (e) {
      last = e;
    } finally {
      client.close(force: true);
    }
    if (i + 1 < attempts) {
      await Future<void>.delayed(Duration(milliseconds: 1500 * (i + 1)));
    }
  }
  throw DeskUpdateException('下载失败：${_friendlyError(last)}');
}

/// 流式计算文件 sha256（小写 hex）。
Future<String> sha256OfFile(String path) async {
  final digest = await sha256.bind(File(path).openRead()).first;
  return digest.toString();
}

// ---------------- 状态机 ----------------

enum DeskUpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  verifying,
  launching,
  failed,
}

/// 在线更新状态机：只由用户点击驱动（不启动静默检查）。
class DeskUpdateController extends ChangeNotifier {
  DeskUpdateController({this.currentVersion = kAppVersion});

  /// 当前运行的桌面端版本（单测可注入）。
  final String currentVersion;

  DeskUpdatePhase phase = DeskUpdatePhase.idle;
  DeskRelease? release;
  String? error;
  int received = 0;
  int total = 0;
  DateTime? checkedAt;

  bool _lastWasDownload = false;
  DateTime _lastTick = DateTime.fromMillisecondsSinceEpoch(0);

  bool get busy =>
      phase == DeskUpdatePhase.checking ||
      phase == DeskUpdatePhase.downloading ||
      phase == DeskUpdatePhase.verifying ||
      phase == DeskUpdatePhase.launching;

  /// Android 版查到的新正式版带了 APK 资产可一键更新；Windows 安装版可一键静默更新；
  /// 其余（便携 zip / 没带 APK 的版本）改为打开发布页。
  bool get canSelfUpdate => isInstalledWindowsBuild || (Platform.isAndroid && release?.apk != null);

  /// 查到的正式版是否比当前版本新。
  bool get hasUpdate {
    final r = release;
    if (r == null) return false;
    final cmp = compareVersion(r.version, currentVersion);
    return cmp != null && cmp > 0;
  }

  /// 下载进度 0..1；服务器没给 content-length 且资产 size 未知时为 null（不定进度条）。
  double? get progress => total > 0 ? (received / total).clamp(0.0, 1.0) : null;

  /// 手动检查 GitHub 最新正式版（不改动安装，仅查询）。
  Future<void> check() async {
    if (busy) return;
    updateTrace('check: begin (current=$currentVersion)');
    phase = DeskUpdatePhase.checking;
    error = null;
    _lastWasDownload = false;
    notifyListeners();
    try {
      final body = await _getText(kReleasesApiUrl);
      final decoded = jsonDecode(body);
      if (decoded is! List) throw const DeskUpdateException('GitHub Releases 响应格式异常');
      release = pickLatestDesktopRelease(decoded);
      checkedAt = DateTime.now();
      phase = hasUpdate ? DeskUpdatePhase.available : DeskUpdatePhase.upToDate;
      updateTrace('check: done phase=$phase release=${release?.version} setup=${release?.setup.name}');
    } on DeskUpdateException catch (e) {
      updateTrace('check: failed $e');
      error = e.message;
      phase = DeskUpdatePhase.failed;
    } catch (e) {
      updateTrace('check: error $e');
      error = '检查更新失败：${_friendlyError(e)}';
      phase = DeskUpdatePhase.failed;
    }
    notifyListeners();
  }

  /// 下载 → sha256 校验 → 启动安装器 → 退出应用（安装器负责覆盖安装并重启）。
  Future<void> downloadAndInstall() async {
    final rel = release;
    if (rel == null || busy) return;
    _lastWasDownload = true;
    error = null;
    received = 0;
    total = rel.setup.size > 0 ? rel.setup.size : 0;
    phase = DeskUpdatePhase.downloading;
    notifyListeners();
    if (Platform.isAndroid) {
      await _downloadAndInstallApk(rel);
      return;
    }
    try {
      final dir = Directory(updateDownloadDir);
      await dir.create(recursive: true);
      final exePath = _join(dir.path, rel.setup.name);
      updateTrace(
        'update: begin ver=${rel.version} asset=${rel.setup.name} size=${rel.setup.size} url=${rel.setup.url}',
      );
      await _downloadTo(rel.setup.url, exePath, onProgress: (r, t) {
        received = r;
        if (t > 0) total = t;
        final now = DateTime.now();
        if (now.difference(_lastTick) > const Duration(milliseconds: 150)) {
          _lastTick = now;
          notifyListeners();
        }
      });
      updateTrace('update: download finished received=$received total=$total');

      // 发布同时带 .sha256 资产；有就强制校验，没有则跳过（记录在下载结果里由 UI 说明）。
      final shaAsset = rel.sha256;
      if (shaAsset != null) {
        phase = DeskUpdatePhase.verifying;
        notifyListeners();
        updateTrace('update: verifying sha asset=${shaAsset.name} url=${shaAsset.url}');
        final shaText = await _getText(shaAsset.url);
        final expect = parseSha256File(shaText, expectName: rel.setup.name);
        if (expect == null) {
          throw DeskUpdateException('sha256 校验文件内容不正确（${shaAsset.name}），已中止更新');
        }
        final actual = await sha256OfFile(exePath);
        updateTrace('update: sha expect=${expect.substring(0, 12)} actual=${actual.substring(0, 12)} match=${actual == expect}');
        if (actual != expect) {
          try {
            await File(exePath).delete();
          } catch (_) {}
          throw const DeskUpdateException('sha256 校验失败：安装包可能下载不完整，已删除，请重试');
        }
      }

      phase = DeskUpdatePhase.launching;
      notifyListeners();
      // inno_setup.iss 用 /updatefrom=<pid> 等本进程退出（WaitForUpdatingApp），随后静默覆盖安装，
      // 最后按 IsAppUpdate 自动重启应用。
      final args = windowsUpdateArguments(pid, logPath: _join(updateDownloadDir, 'install.log'));
      updateTrace('update: launching exe=$exePath args=$args');
      final proc = await Process.start(exePath, args);
      updateTrace('update: Process.start returned pid=${proc.pid}');
      unawaited(proc.exitCode.then((c) => updateTrace('update: installer exited code=$c')));
      try {
        await windowManager.destroy();
        updateTrace('update: windowManager.destroy returned');
      } catch (e) {
        updateTrace('update: destroy threw $e -> exit(0)');
        exit(0);
      }
    } on DeskUpdateException catch (e) {
      updateTrace('update: failed $e');
      error = e.message;
      phase = DeskUpdatePhase.failed;
      notifyListeners();
    } catch (e) {
      updateTrace('update: error $e');
      error = '下载更新失败：${_friendlyError(e)}';
      phase = DeskUpdatePhase.failed;
      notifyListeners();
    }
  }

  /// Android 一键更新：确认「安装未知应用」权限 → 下载 APK → sha256 校验 →
  /// 调系统安装器弹安装界面（用户点「安装」，系统覆盖安装后重启应用）。
  Future<void> _downloadAndInstallApk(DeskRelease rel) async {
    final apk = rel.apk;
    try {
      if (apk == null) {
        throw const DeskUpdateException('这个版本没有发布安卓安装包，请点「打开发布页」下载');
      }
      total = apk.size > 0 ? apk.size : 0;
      received = 0;
      final allowed = await _installApkChannel.invokeMethod<bool>('canRequestInstall') ?? true;
      if (!allowed) {
        // Android 8+ 首次更新需先允许「安装未知应用」：跳到系统设置页，回来后重试。
        await _installApkChannel.invokeMethod<void>('openInstallSettings');
        throw const DeskUpdateException('请先允许本应用「安装未知应用」，返回后再点「下载并更新」');
      }
      final tmp = await getTemporaryDirectory();
      await tmp.create(recursive: true);
      final apkPath = _join(tmp.path, 'grayrouter-desk-update.apk');
      updateTrace(
        'android update: begin ver=${rel.version} asset=${apk.name} size=${apk.size} url=${apk.url}',
      );
      await _downloadTo(apk.url, apkPath, onProgress: (r, t) {
        received = r;
        if (t > 0) total = t;
        final now = DateTime.now();
        if (now.difference(_lastTick) > const Duration(milliseconds: 150)) {
          _lastTick = now;
          notifyListeners();
        }
      });
      updateTrace('android update: download finished received=$received total=$total');

      final shaAsset = rel.apkSha256;
      if (shaAsset != null) {
        phase = DeskUpdatePhase.verifying;
        notifyListeners();
        final shaText = await _getText(shaAsset.url);
        final expect = parseSha256File(shaText, expectName: apk.name);
        if (expect == null) {
          throw DeskUpdateException('sha256 校验文件内容不正确（${shaAsset.name}），已中止更新');
        }
        final actual = await sha256OfFile(apkPath);
        updateTrace('android update: sha expect=${expect.substring(0, 12)} actual=${actual.substring(0, 12)} match=${actual == expect}');
        if (actual != expect) {
          try {
            await File(apkPath).delete();
          } catch (_) {}
          throw const DeskUpdateException('sha256 校验失败：安装包可能下载不完整，已删除，请重试');
        }
      }

      phase = DeskUpdatePhase.launching;
      notifyListeners();
      updateTrace('android update: launching installer apk=$apkPath');
      await _installApkChannel.invokeMethod<bool>('installApk', {'path': apkPath});
    } on DeskUpdateException catch (e) {
      updateTrace('android update: failed $e');
      error = e.message;
      phase = DeskUpdatePhase.failed;
      notifyListeners();
    } on PlatformException catch (e) {
      updateTrace('android update: platform error $e');
      error = '调起系统安装器失败：${e.message ?? e.code}';
      phase = DeskUpdatePhase.failed;
      notifyListeners();
    } catch (e) {
      updateTrace('android update: error $e');
      error = '下载更新失败：${_friendlyError(e)}';
      phase = DeskUpdatePhase.failed;
      notifyListeners();
    }
  }

  /// 失败后「重试」：上次是下载就重试下载，否则重新检查。
  Future<void> retry() async {
    if (busy) return;
    if (_lastWasDownload && release != null && hasUpdate) {
      await downloadAndInstall();
    } else {
      await check();
    }
  }

  /// 打开发布页（便携版手动下载 / 失败兜底）。
  Future<void> openReleasePage() => openExternalUrl(kReleasesHtmlUrl);
}
