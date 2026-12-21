// 核心层纯 Dart 单元测试：解析、版本比较、脱敏、配置往返、在线更新（0.8.0）。
// 运行：flutter test（或 flutter test test/core_test.dart）
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayrouter_desk/core/app_update.dart';
import 'package:grayrouter_desk/core/config.dart';
import 'package:grayrouter_desk/core/models.dart';
import 'package:grayrouter_desk/core/router_api.dart';
import 'package:grayrouter_desk/core/router_client.dart';

void main() {
  group('compareVersion', () {
    test('语义化比较（按数字，不按字符串）', () {
      expect(compareVersion('0.5.0', '0.5.0'), 0);
      expect(compareVersion('0.5.0', '0.10.0'), -1);
      expect(compareVersion('0.10.0', '0.5.0'), 1);
      expect(compareVersion('0.4', '0.4.0'), 0);
      expect(compareVersion('1.0.0.1', '1.0.0'), 1);
      expect(compareVersion(' 0.5.0 ', '0.5.0'), 0);
    });

    test('非法版本返回 null', () {
      expect(compareVersion('', '0.5.0'), isNull);
      expect(compareVersion('v0.5.0', '0.5.0'), isNull);
      expect(compareVersion('0.5.0-rc1', '0.5.0'), isNull);
    });
  });

  group('KV 解析', () {
    const sample = 'MOTD 欢迎\nCHECK mode=ap iface=br-lan has_ipv4=yes online=no config=missing auto=off watch=off srun_ok=yes\nmore';
    test('findKvLine 精确匹配前缀', () {
      expect(findKvLine(sample, 'CHECK'), contains('CHECK mode=ap'));
      expect(findKvLine(sample, 'CHEC'), isNull);
      expect(findKvLine('CHECK', 'CHECK'), 'CHECK');
    });

    test('parseKv 跳过无等号 token', () {
      final m = parseKv(findKvLine(sample, 'CHECK')!);
      expect(m['mode'], 'ap');
      expect(m['iface'], 'br-lan');
      expect(m['srun_ok'], 'yes');
      expect(m.containsKey('CHECK'), isFalse);
    });

    test('SrunCheck 默认值', () {
      const c = SrunCheck.empty;
      expect(c.configOk, isFalse);
      expect(c.autoOn, isFalse);
      expect(c.installed, isFalse);
      final c2 = SrunCheck(parseKv(findKvLine(sample, 'CHECK')!), '');
      expect(c2.mode, 'ap');
      expect(c2.installed, isTrue);
      expect(c2.configOk, isFalse);
    });
  });

  group('脱敏与引号', () {
    test('maskSecrets 隐藏 password/passwd 值', () {
      expect(maskSecrets('password: 123456'), 'password: ******');
      expect(maskSecrets('Password=abc'), 'Password=******');
      expect(maskSecrets('no secret here'), 'no secret here');
      expect(maskSecrets('password: a\npassword: b'), 'password: ******\npassword: ******');
    });

    test('shellQuote 处理单引号与特殊字符', () {
      expect(shellQuote('abc'), "'abc'");
      expect(shellQuote("a'b"), "'a'\\''b'");
      expect(shellQuote('a b; rm -rf /'), "'a b; rm -rf /'");
    });
  });

  group('JSON 容错解析', () {
    test('从含杂输出的文本中截取对象/数组', () {
      expect(tryDecodeJsonObject('MOTD\n{"ok":true,"n":1}\nbye')?['ok'], true);
      expect(tryDecodeJsonObject('no json'), isNull);
      expect(tryDecodeJsonObject(''), isNull);
      expect(tryDecodeJsonArray('x\n[{"id":"base"},{"id":"camo"}]')?.length, 2);
      expect(tryDecodeJsonArray('[]'), isEmpty);
      expect(tryDecodeJsonArray('bad'), isNull);
    });
  });

  group('Capabilities.fromJson', () {
    test('完整字段', () {
      final c = Capabilities.fromJson(jsonDecode('''
      {
        "backend": "grayrouter-owrt", "mode": "ap", "pkg": "apk",
        "os": {"id": "OpenWrt", "release": "25.12.6", "arch": "mipsel_24kc", "kernel": "6.12.112", "model": "Xiaomi Mi Router 4A (100M Edition)"},
        "wan_iface": "br-lan", "wan_ipv4": "192.168.60.2", "lan_ip": "192.168.60.2", "switch": "swconfig",
        "overlay_free_kb": 3932, "mem_avail_kb": 14936,
        "tools": {"nft": true, "nc": true, "swconfig": true, "sha256sum": false}
      }''') as Map<String, dynamic>);
      expect(c.backend, 'grayrouter-owrt');
      expect(c.arch, 'mipsel_24kc');
      expect(c.overlayFreeKb, 3932);
      expect(c.tool('nft'), isTrue);
      expect(c.tool('sha256sum'), isFalse);
      expect(c.tool('missing'), isFalse);
      expect(c.switchText, 'swconfig');
      expect(c.osText, 'OpenWrt 25.12.6（内核 6.12.112，mipsel_24kc）');
    });

    test('缺失字段安全兜底', () {
      final c = Capabilities.fromJson(const <String, dynamic>{});
      expect(c.arch, '');
      expect(c.overlayFreeKb, isNull);
      expect(c.tools, isEmpty);
      expect(c.switchText, '-');
      expect(c.osText, 'OpenWrt ?（内核 ，）');
    });
  });

  group('RouterState', () {
    test('状态布尔映射（R4AC 实测输出）', () {
      final s = RouterState.fromJson(const {
        'base': 'on', 'camo': 'on', 'camo_run': 'on', 'srun': 'on', 'srun_cfg': 'missing',
        'srun_auto': 'off', 'watch': 'off', 'mode': 'ap', 'iface': 'br-lan',
        'has_ipv4': 'yes', 'online': 'no', 'ver': '0.5.0', 'verify': 'ok',
      });
      expect(s.baseOn, isTrue);
      expect(s.camoInstalled && s.camoRunning, isTrue);
      expect(s.srunInstalled, isTrue);
      expect(s.srunCfgOk, isFalse);
      expect(s.srunAutoOn || s.watchRunning, isFalse);
      expect(s.isRouter, isFalse);
      expect(s.modeCn, 'AP 桥接模式');
      expect(s.hasIpv4On, isTrue);
      expect(s.onlineYes, isFalse);
      expect(s.verifyOk, isTrue);
      expect(s.ver, '0.5.0');
    });

    test('空 JSON 不抛异常', () {
      final s = RouterState.fromJson(const {});
      expect(s.modeCn, '未知模式');
      expect(s.baseOn, isFalse);
    });
  });

  group('CheckResult / UpdateOutcome', () {
    test('12 项体检结果', () {
      final r = CheckResult.fromJson(jsonDecode('''
      {"ok": false, "ver": "0.5.0", "expect": "0.5.0", "pass": 7, "warn": 1, "fail": 2, "info": 2,
       "items": [
         {"id":"system","name":"系统","status":"pass","text":"OpenWrt","hint":""},
         {"id":"online","name":"联网","status":"fail","text":"未联网","hint":"检查账号"}
       ]}''') as Map<String, dynamic>);
      expect(r.ok, isFalse);
      expect(r.pass + r.warn + r.fail + r.info, 12);
      expect(r.items.length, 2);
      expect(r.items[1].status, 'fail');
      expect(r.items[1].hint, '检查账号');
    });

    test('更新结果：same-version 与成功更新', () {
      final same = UpdateOutcome.fromJson(const {'ok': true, 'updated': false, 'reason': 'same-version'});
      expect(same.ok, isTrue);
      expect(same.updated, isFalse);
      expect(same.reason, 'same-version');
      expect(same.components, isEmpty);

      final done = UpdateOutcome.fromJson(const {
        'ok': true, 'updated': true, 'from': '0.4.0', 'to': '0.5.0', 'verify': 'ok', 'restored': 'yes',
        'components': ['base', 'camo'],
      });
      expect(done.from, '0.4.0');
      expect(done.to, '0.5.0');
      expect(done.verify, 'ok');
      expect(done.restored, 'yes');
      expect(done.components, ['base', 'camo']);
    });
  });

  group('ComponentInfo / ExecResult / OsProbe', () {
    test('组件支持矩阵字段', () {
      final c = ComponentInfo.fromJson(const {
        'id': 'srun', 'name': '深澜认证组件', 'installed': true, 'running': false,
        'supported': true, 'reason': '', 'need_kb': 3300, 'desc': '深澜认证',
      });
      expect(c.id, 'srun');
      expect(c.installed, isTrue);
      expect(c.supported, isTrue);
      expect(c.needKb, 3300);
    });

    test('ExecResult.text 合并输出', () {
      expect(const ExecResult(0, ' out \n', '').text, 'out');
      expect(const ExecResult(1, 'stdout', 'stderr').text, 'stdout\nstderr');
      expect(const ExecResult(1, '', 'err').text, 'err');
      expect(const ExecResult(0, ' ', '').text, '');
    });

    test('OsProbe', () {
      const p = OsProbe('OpenWrt', '25.12.6', 'mipsel_24kc');
      expect(p.isOpenWrt, isTrue);
      expect(p.text, 'OpenWrt 25.12.6 (mipsel_24kc)');
      expect(const OsProbe('Debian', '12', '').isOpenWrt, isFalse);
    });

    test('formatKb', () {
      expect(formatKb(null), '未知');
      expect(formatKb(512), '512 KB');
      expect(formatKb(3932), '3.8 MB');
      expect(formatKb(2 * 1024 * 1024), '2.00 GB');
    });
  });

  group('AppConfig', () {
    test('默认值', () {
      final c = AppConfig();
      expect(c.host, '192.168.60.2');
      expect(c.port, 22);
      expect(c.user, 'root');
      expect(c.useKey, isTrue);
      expect(c.hostKey, '');
    });

    test('toJson/fromJson 往返', () {
      final c = AppConfig()
        ..host = '10.0.0.1'
        ..port = 2222
        ..user = 'admin'
        ..authType = 'password'
        ..keyPath = r'C:\keys\id_rsa'
        ..hostKey = 'SHA256:abc'
        ..rememberPassword = false;
      final j = c.toJson();
      expect(j['version'], 1);
      expect(j.containsKey('password'), isFalse);
      final d = AppConfig.fromJson(Map<String, dynamic>.from(j));
      expect(d.host, '10.0.0.1');
      expect(d.port, 2222);
      expect(d.user, 'admin');
      expect(d.useKey, isFalse);
      expect(d.keyPath, r'C:\keys\id_rsa');
      expect(d.hostKey, 'SHA256:abc');
      expect(d.rememberPassword, isFalse);
    });

    test('脏数据回退', () {
      final d = AppConfig.fromJson(const {'host': '  ', 'port': 'abc', 'authType': 'weird', 'rememberPassword': 'no'});
      expect(d.host, '192.168.60.2');
      expect(d.port, 22);
      expect(d.authType, 'key');
      expect(d.rememberPassword, isTrue);
    });
  });

  test('kAppVersion 语义化', () {
    expect(RegExp(r'^\d+\.\d+\.\d+$').hasMatch(kAppVersion), isTrue);
  });

  group('在线更新（0.8.0）', () {
    Map<String, dynamic> asset(String name, {int size = 100}) => {
          'name': name,
          'browser_download_url': 'https://example.test/$name',
          'size': size,
        };

    Map<String, dynamic> rel({
      required String tag,
      required List<String> assets,
      bool draft = false,
      bool prerelease = false,
      String body = '',
    }) =>
        {
          'tag_name': tag,
          'draft': draft,
          'prerelease': prerelease,
          'body': body,
          'html_url': 'https://example.test/releases/$tag',
          'assets': [for (final a in assets) asset(a)],
        };

    test('从 release tag 提取桌面端正式版版本号', () {
      expect(desktopVersionFromTag('openwrt-lite-v0.8.1'), '0.8.1');
      expect(desktopVersionFromTag(' openwrt-lite-v1.2.3 '), '1.2.3');
      expect(desktopVersionFromTag('openwrt-lite-v0.8.1-rc1'), isNull);
      expect(desktopVersionFromTag('v0.8.1'), isNull);
      expect(desktopVersionFromTag('openwrt-lite-v0.8'), isNull);
      expect(desktopVersionFromTag(''), isNull);
    });

    test('挑选最高正式版：排除 draft/prerelease/无 setup/其它 tag', () {
      final list = [
        rel(tag: 'openwrt-lite-v0.9.0', assets: [setupAssetName('0.9.0'), setupShaAssetName('0.9.0')], draft: true),
        rel(tag: 'openwrt-lite-v0.8.2', assets: [setupAssetName('0.8.2')], prerelease: true),
        rel(tag: 'openwrt-lite-v1.0.0', assets: ['grayrouter-desk-1.0.0-windows-x64.zip']),
        rel(tag: 'some-other-tag', assets: [setupAssetName('5.0.0')]),
        rel(tag: 'openwrt-lite-v0.8.1', assets: [setupAssetName('0.8.1'), setupShaAssetName('0.8.1')]),
        rel(tag: 'openwrt-lite-v0.7.9', assets: [setupAssetName('0.7.9')]),
      ];
      final pick = pickLatestDesktopRelease(list);
      expect(pick, isNotNull);
      expect(pick!.version, '0.8.1');
      expect(pick.tag, 'openwrt-lite-v0.8.1');
      expect(pick.setup.name, 'grayrouter-desk-0.8.1-windows-x64-setup.exe');
      expect(pick.sha256?.name, 'grayrouter-desk-0.8.1-windows-x64-setup.exe.sha256');
      expect(pick.setup.url, contains(setupAssetName('0.8.1')));
    });

    test('挑选逻辑：没有带 setup 的正式版返回 null', () {
      expect(pickLatestDesktopRelease([]), isNull);
      expect(pickLatestDesktopRelease([rel(tag: 'openwrt-lite-v0.8.0', assets: ['x.zip'])]), isNull);
      expect(
        pickLatestDesktopRelease([rel(tag: 'openwrt-lite-v0.8.0', assets: [setupAssetName('0.8.0')], prerelease: true)]),
        isNull,
      );
    });

    test('资产命名约定（与发版脚本一致）', () {
      expect(setupAssetName('0.8.0'), 'grayrouter-desk-0.8.0-windows-x64-setup.exe');
      expect(setupShaAssetName('0.8.0'), 'grayrouter-desk-0.8.0-windows-x64-setup.exe.sha256');
    });

    test('解析 .sha256 文件', () {
      final h = 'ab' * 32; // 64 位 hex
      const name = 'grayrouter-desk-0.8.0-windows-x64-setup.exe';
      expect(parseSha256File('$h  $name\n', expectName: name), h);
      expect(parseSha256File('${h.toUpperCase()}  $name'), h);
      expect(parseSha256File(h), h); // 只有 hash 也接受
      expect(parseSha256File('$h  other.exe', expectName: name), isNull); // 文件名不符
      expect(parseSha256File('$h  $name', expectName: 'a.zip'), isNull);
      expect(parseSha256File(''), isNull);
      expect(parseSha256File('zzzz  $name'), isNull);
      expect(parseSha256File('${h}0  $name'), isNull); // 65 位
    });

    test('更新参数（与 inno_setup.iss 约定）', () {
      final args = windowsUpdateArguments(4321);
      expect(args, ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-', '/updatefrom=4321']);
      final withLog = windowsUpdateArguments(4321, logPath: r'C:\Temp\gr\install.log');
      expect(withLog.last, r'/LOG=C:\Temp\gr\install.log');
      expect(withLog.length, 6);
    });

    test('安装版判定看 unins000.exe', () {
      final dir = Directory.systemTemp.createTempSync('gr_update_test_');
      try {
        expect(installedBuildAt(dir.path), isFalse);
        File('${dir.path}${Platform.pathSeparator}unins000.exe').writeAsStringSync('x');
        expect(installedBuildAt(dir.path), isTrue);
      } finally {
        dir.deleteSync(recursive: true);
      }
    });
  });
}
