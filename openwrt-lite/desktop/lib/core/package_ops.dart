// 更新包操作（0.10.0 通用化）：内置切片（assets/pkg/index.json + <arch>-<bucket>.tar.gz）上传 -> 解包
// -> 调路由器端 component install / component update。按目标设备架构与系统版本选择切片，未收录回退 base-only。
// 索引查找顺序：<exe>/data/pkg → <exe>/data/flutter_assets/assets/pkg（Flutter 打包产物）→ 当前目录/assets/pkg → 仓库 desktop/assets/pkg → <exe>。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'models.dart';
import 'router_api.dart';
import 'router_client.dart';

/// 系统版本 → 二进制桶：x.y 满足 x>24 || (x==24 && y>=10) → '2410'，否则 '2305'；
/// 解析失败按 '2410'（较新 ABI 兜底；老设备会由安装前 --version 预检给出明确提示）。
String bucketFor(String release) {
  final m = RegExp(r'^\s*(\d+)\.(\d+)').firstMatch(release);
  if (m == null) return '2410';
  final x = int.tryParse(m.group(1)!) ?? 24;
  final y = int.tryParse(m.group(2)!) ?? 10;
  if (x > 24 || (x == 24 && y >= 10)) return '2410';
  return '2305';
}

/// 从 index.json 选切片文件名：slices["<arch>-<bucket>"]，没有则 fallback（base-only）；都没有返回 null。
String? pickSlice(Map<String, dynamic> index, String arch, String release) {
  final a = arch.trim();
  final slices = index['slices'];
  if (a.isNotEmpty && slices is Map) {
    final direct = slices['$a-${bucketFor(release)}'];
    if (direct is String && direct.trim().isNotEmpty) return direct.trim();
  }
  final fb = index['fallback'];
  if (fb is String && fb.trim().isNotEmpty) return fb.trim();
  return null;
}

class PackageOps {
  final RouterApi api;
  PackageOps(this.api);

  RouterClient get client => api.client;

  static String _join(String a, String b) =>
      a.endsWith(Platform.pathSeparator) ? '$a$b' : '$a${Platform.pathSeparator}$b';

  static const _missingIndexHint = '未找到内置更新包索引（assets/pkg/index.json）。开发环境请先运行 python tool/build_pkg_asset.py 再构建/运行桌面端。';

  /// 查找 index.json 所在目录（Android 走 Flutter 资产，不用这里）。
  static ({String? index, String? dir}) locate() {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final cwd = Directory.current.path;
    final dataDir = _join(exeDir, 'data');
    final dirs = <String>[
      _join(dataDir, 'pkg'),
      _join(_join(_join(dataDir, 'flutter_assets'), 'assets'), 'pkg'),
      _join(_join(cwd, 'assets'), 'pkg'),
      _join(_join(_join(_join(cwd, 'openwrt-lite'), 'desktop'), 'assets'), 'pkg'),
      exeDir,
    ];
    for (final d in dirs) {
      final idx = _join(d, 'index.json');
      if (File(idx).existsSync()) return (index: idx, dir: d);
    }
    return (index: null, dir: null);
  }

  /// 读取内置索引（index.json）；缺失或损坏返回 null。
  static Future<Map<String, dynamic>?> loadIndex() async {
    try {
      String raw;
      if (Platform.isAndroid) {
        raw = await rootBundle.loadString('assets/pkg/index.json');
      } else {
        final idx = locate().index;
        if (idx == null) return null;
        raw = await File(idx).readAsString();
      }
      final j = jsonDecode(raw);
      if (j is Map<String, dynamic>) return j;
      if (j is Map) return j.cast<String, dynamic>();
    } catch (_) {
      // 缺失或损坏按无索引处理
    }
    return null;
  }

  /// 内置组件包版本（index.json 的 version）；缺失返回空串。
  static Future<String> packageVersion() async {
    final idx = await loadIndex();
    if (idx == null) return '';
    return '${idx['version'] ?? ''}'.trim();
  }

  /// 按架构 + 系统版本选片并读出字节；返回 (bytes, name)。
  static Future<({Uint8List bytes, String name})> _slice(String arch, String release) async {
    final idx = await loadIndex();
    if (idx == null) {
      throw const RouterException(_missingIndexHint, kind: 'package');
    }
    final name = pickSlice(idx, arch, release);
    if (name == null) {
      throw RouterException(
        '内置更新包索引里没有可用切片（arch=${arch.isEmpty ? '未知' : arch}，fallback 缺失）。请重新运行 python tool/build_pkg_asset.py。',
        kind: 'package',
      );
    }
    if (Platform.isAndroid) {
      try {
        final data = await rootBundle.load('assets/pkg/$name');
        return (bytes: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), name: name);
      } catch (_) {
        throw RouterException('内置切片缺失：assets/pkg/$name（请重新运行 python tool/build_pkg_asset.py 再构建）。', kind: 'package');
      }
    }
    final dir = locate().dir;
    final f = dir == null ? null : File(_join(dir, name));
    if (f == null || !f.existsSync()) {
      throw RouterException('内置切片缺失：$name（请重新运行 python tool/build_pkg_asset.py 再构建）。', kind: 'package');
    }
    return (bytes: await f.readAsBytes(), name: name);
  }

  /// 对外：按架构 + 系统版本读取切片字节。
  static Future<Uint8List> sliceBytes(String arch, String release) async => (await _slice(arch, release)).bytes;

  /// 目标架构/系统版本：优先用调用方给的（来自已连接的 capabilities），缺省用 probeOs 现场读 /etc/openwrt_release。
  Future<({String arch, String release})> _resolveTarget(String arch, String release) async {
    if (arch.trim().isNotEmpty) return (arch: arch.trim(), release: release.trim());
    final p = await api.probeOs();
    return (arch: p.arch.trim(), release: p.release.trim());
  }

  /// 上传对应切片到 /tmp/gr-pkg 并解包，返回远端包目录 /tmp/gr-pkg/openwrt-lite。
  /// [onProgress] 在上传期间回调（已发送字节 / 总字节），供界面显示进度条。
  Future<String> uploadPackage({
    String arch = '',
    String release = '',
    void Function(int sent, int total)? onProgress,
  }) async {
    final t = await _resolveTarget(arch, release);
    final sl = await _slice(t.arch, t.release);
    await client.exec('rm -rf /tmp/gr-pkg /tmp/gr-pkg.tar.gz; mkdir -p /tmp/gr-pkg');
    await client.uploadBytes('/tmp/gr-pkg.tar.gz', sl.bytes, onProgress: onProgress);
    final r = await client.exec(
      'tar -xzf /tmp/gr-pkg.tar.gz -C /tmp/gr-pkg && rm -f /tmp/gr-pkg.tar.gz '
      '&& test -f /tmp/gr-pkg/openwrt-lite/install.sh && echo GR_UNPACK_OK',
    );
    if (!r.out.contains('GR_UNPACK_OK')) {
      await cleanup();
      throw RouterException('路由器解包失败（切片 ${sl.name}）：${r.text}', kind: 'package');
    }
    return '/tmp/gr-pkg/openwrt-lite';
  }

  Future<void> cleanup() async {
    try {
      await client.exec('rm -rf /tmp/gr-pkg /tmp/gr-pkg.tar.gz');
    } catch (_) {
      // 清理失败不影响结果
    }
  }

  /// 安装/修复单个组件（camo/srun/base）：上传对应切片 → 后端 component install → 清理。
  Future<String> installComponent(
    String id, {
    String arch = '',
    String release = '',
    void Function(int sent, int total)? onProgress,
  }) async {
    final remote = await uploadPackage(arch: arch, release: release, onProgress: onProgress);
    try {
      return await api.componentInstall(id, remote);
    } finally {
      await cleanup();
    }
  }

  /// 路由器上还没安装基础组件时：上传对应切片后安装全部组件（与 PS 菜单 u 行为一致）。
  Future<String> installFromScratch({
    String arch = '',
    String release = '',
    void Function(int sent, int total)? onProgress,
  }) async {
    final remote = await uploadPackage(arch: arch, release: release, onProgress: onProgress);
    try {
      final r = await client.exec('sh $remote/install.sh --component all --install-deps');
      if (r.code != 0) {
        throw RouterException(r.text.isNotEmpty ? r.text : '安装失败（rc=${r.code}）', code: r.code);
      }
      return r.text;
    } finally {
      await cleanup();
    }
  }

  /// 更新：上传对应切片 → component update --from <包目录> --expect-version <索引版本> [--force] --json。
  Future<UpdateOutcome> update({
    bool force = false,
    String arch = '',
    String release = '',
    void Function(int sent, int total)? onProgress,
  }) async {
    final ver = await packageVersion();
    if (ver.isEmpty) {
      throw const RouterException(
        '未内置更新包版本（assets/pkg/index.json 缺失）。开发环境请先运行 python tool/build_pkg_asset.py。',
        kind: 'package',
      );
    }
    final remote = await uploadPackage(arch: arch, release: release, onProgress: onProgress);
    try {
      final r = await client.exec(
        'grayrouter-owrt component update --from $remote --expect-version ${shellQuote(ver)}'
        '${force ? ' --force' : ''} --json',
      );
      final j = tryDecodeJsonObject(r.out);
      if (j == null) {
        throw RouterException('更新返回无法解析（rc=${r.code}）：${r.text}', code: r.code);
      }
      return UpdateOutcome.fromJson(j);
    } finally {
      await cleanup();
    }
  }
}
