// 更新包操作：内置 tar.gz 上传 -> 解包 -> 调路由器端 component install / component update。
// 安装包查找顺序：<exe>/data/pkg → <exe>/data/flutter_assets/assets/pkg（Flutter 打包产物）→ <exe> → 当前目录/assets/pkg → 仓库 desktop/assets/pkg。
import 'dart:io';

import 'package:flutter/services.dart';

import 'models.dart';
import 'router_api.dart';
import 'router_client.dart';

class PackageOps {
  final RouterApi api;
  PackageOps(this.api);

  RouterClient get client => api.client;

  static String _join(String a, String b) =>
      a.endsWith(Platform.pathSeparator) ? '$a$b' : '$a${Platform.pathSeparator}$b';

  static ({String? tar, String? versionFile}) locate() {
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
      final tar = _join(d, 'openwrt-lite.tar.gz');
      if (File(tar).existsSync()) {
        final ver = _join(d, 'VERSION');
        return (tar: tar, versionFile: File(ver).existsSync() ? ver : null);
      }
    }
    return (tar: null, versionFile: null);
  }

  static Future<String> packageVersion() async {
    if (Platform.isAndroid) {
      // Android：内置包在 Flutter 资产里（无 exe 目录可找）。
      try {
        return (await rootBundle.loadString('assets/pkg/VERSION')).trim();
      } catch (_) {
        return '';
      }
    }
    final loc = locate();
    final vf = loc.versionFile;
    if (vf == null) return '';
    try {
      return (await File(vf).readAsString()).trim();
    } catch (_) {
      return '';
    }
  }

  static Future<Uint8List> _tarBytes() async {
    if (Platform.isAndroid) {
      // Android：直接从 Flutter 资产读内置更新包（构建前已跑 tool/build_pkg_asset.py）。
      final data = await rootBundle.load('assets/pkg/openwrt-lite.tar.gz');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }
    final loc = locate();
    final tar = loc.tar;
    if (tar == null) {
      throw const RouterException(
        '未找到内置更新包（assets/pkg/openwrt-lite.tar.gz）。开发环境请先运行 python tool/build_pkg_asset.py 再构建/运行桌面端。',
        kind: 'package',
      );
    }
    return File(tar).readAsBytes();
  }

  /// 上传安装包到 /tmp/gr-pkg 并解包，返回远端包目录 /tmp/gr-pkg/openwrt-lite。
  /// [onProgress] 在上传期间回调（已发送字节 / 总字节），供界面显示进度条。
  Future<String> uploadPackage({void Function(int sent, int total)? onProgress}) async {
    final bytes = await _tarBytes();
    await client.exec('rm -rf /tmp/gr-pkg /tmp/gr-pkg.tar.gz; mkdir -p /tmp/gr-pkg');
    await client.uploadBytes('/tmp/gr-pkg.tar.gz', bytes, onProgress: onProgress);
    final r = await client.exec(
      'tar -xzf /tmp/gr-pkg.tar.gz -C /tmp/gr-pkg && rm -f /tmp/gr-pkg.tar.gz '
      '&& test -f /tmp/gr-pkg/openwrt-lite/install.sh && echo GR_UNPACK_OK',
    );
    if (!r.out.contains('GR_UNPACK_OK')) {
      await cleanup();
      throw RouterException('路由器解包失败：${r.text}', kind: 'package');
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

  /// 安装/修复单个组件（camo/srun/base）：上传包 → 后端 component install → 清理。
  Future<String> installComponent(String id, {void Function(int sent, int total)? onProgress}) async {
    final remote = await uploadPackage(onProgress: onProgress);
    try {
      return await api.componentInstall(id, remote);
    } finally {
      await cleanup();
    }
  }

  /// 路由器上还没安装基础组件时：上传包后安装全部组件（与 PS 菜单 u 行为一致）。
  Future<String> installFromScratch({void Function(int sent, int total)? onProgress}) async {
    final remote = await uploadPackage(onProgress: onProgress);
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

  /// 更新：上传包 → component update --from <包目录> --expect-version <包版本> [--force] --json。
  Future<UpdateOutcome> update({bool force = false, void Function(int sent, int total)? onProgress}) async {
    final ver = await packageVersion();
    if (ver.isEmpty) {
      throw const RouterException(
        '未内置更新包版本（assets/pkg/VERSION 缺失）。开发环境请先运行 python tool/build_pkg_asset.py。',
        kind: 'package',
      );
    }
    final remote = await uploadPackage(onProgress: onProgress);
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
