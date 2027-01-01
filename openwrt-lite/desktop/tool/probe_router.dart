// 核心层真机联调工具（不依赖 Flutter GUI）：
//   dart run tool/probe_router.dart <私钥路径> [host] [--upload]
// 验证 dartssh2 连接、TOFU 指纹、JSON 解析、更新包上传（可选）。
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:grayrouter_desk/core/package_ops.dart';
import 'package:grayrouter_desk/core/router_api.dart';
import 'package:grayrouter_desk/core/router_client.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    print('用法: dart run tool/probe_router.dart <私钥路径> [host] [--upload]');
    exit(2);
  }
  final keyPath = args[0];
  final host = args.length > 1 && !args[1].startsWith('--') ? args[1] : '192.168.60.2';
  final doUpload = args.contains('--upload');

  final pem = await File(keyPath).readAsString();
  String? newFp;
  final client = SshRouterClient(
    SshConnectOptions(host: host, port: 22, user: 'root', privateKeyPem: pem),
    onNewFingerprint: (fp) {
      newFp = fp;
      print('[TOFU] 新主机指纹: $fp');
    },
  );
  final api = RouterApi(client);
  final pkgOps = PackageOps(api);
  try {
    await client.ensureConnected();
    final probe = await api.probeOs();
    print('probe: id=${probe.id} release=${probe.release} arch=${probe.arch} openwrt=${probe.isOpenWrt}');
    final caps = await api.capabilitiesOrNull();
    if (caps == null) {
      print('capabilities: 未安装基础组件');
      return;
    }
    print('caps: mode=${caps.mode} arch=${caps.arch} kernel=${caps.kernel} model=${caps.model} pkg=${caps.pkg} '
        'wan=${caps.wanIface} switch=${caps.switchStyle} overlayFreeKb=${caps.overlayFreeKb} memAvailKb=${caps.memAvailKb} tools=${caps.tools}');
    final st = await api.status();
    print('state: base=${st.base} camo=${st.camo} camoRun=${st.camoRun} srun=${st.srun} srunCfg=${st.srunCfg} '
        'auto=${st.srunAuto} watch=${st.watch} mode=${st.mode} iface=${st.iface} hasIpv4=${st.hasIpv4} online=${st.online} ver=${st.ver} verify=${st.verify}');
    final list = await api.listComponents();
    for (final c in list) {
      print('component: ${c.id} ${c.name} installed=${c.installed} running=${c.running} supported=${c.supported} needKb=${c.needKb}');
    }
    final pkgVer = await PackageOps.packageVersion();
    print('packageVersion=$pkgVer (index: ${PackageOps.locate().index})');
    final chk = await api.checkConfig(expectVersion: pkgVer);
    print('check: ok=${chk.ok} p/w/f/i=${chk.pass}/${chk.warn}/${chk.fail}/${chk.info} items=${chk.items.length} '
        'sum=${chk.pass + chk.warn + chk.fail + chk.info}');
    final camoTxt = await api.camoStatus();
    print('camoStatus lines=${camoTxt.split('\n').length}');
    final sc = await api.srunCheck();
    print('srunCheck: map=${sc.map}');
    final logs = await api.logs();
    print('logs len=${logs.length}');
    final diag = await api.diag();
    print('diag len=${diag.length}');
    if (doUpload) {
      final t0 = DateTime.now();
      final remote = await pkgOps.uploadPackage();
      final ms = DateTime.now().difference(t0).inMilliseconds;
      final r = await client.exec('du -sk /tmp/gr-pkg/openwrt-lite | cut -f1; ls /tmp/gr-pkg/openwrt-lite | tr "\\n" " "');
      print('upload: remote=$remote ${ms}ms size_kb_lines=${r.out.trim()}');
      await pkgOps.cleanup();
      final chk2 = await client.exec('test -d /tmp/gr-pkg && echo LEFT || echo CLEAN');
      print('cleanup: ${chk2.out.trim()}');
    }
    print('PROBE_OK newFp=$newFp');
  } on RouterException catch (e) {
    print('ROUTER_ERROR kind=${e.kind} code=${e.code}: ${e.message}');
    exitCode = 1;
  } finally {
    await client.close();
  }
}
