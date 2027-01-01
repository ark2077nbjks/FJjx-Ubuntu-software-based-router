// 核心层纯 Dart 单元测试：解析、版本比较、脱敏、配置往返、在线更新（0.8.0）。
// 运行：flutter test（或 flutter test test/core_test.dart）
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayrouter_desk/core/app_update.dart';
import 'package:grayrouter_desk/core/config.dart';
import 'package:grayrouter_desk/core/models.dart';
import 'package:grayrouter_desk/core/package_ops.dart';
import 'package:grayrouter_desk/core/router_api.dart';
import 'package:grayrouter_desk/core/router_client.dart';
import 'package:grayrouter_desk/core/theme_presets.dart';
import 'package:grayrouter_desk/core/traffic_meter.dart';
import 'package:grayrouter_desk/core/ui_prefs.dart';
import 'package:prism_ui/prism_ui.dart' show LiquidGlassQuality, ThemeMode;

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
      // 0.10.0 新字段：旧组件（0.8.5）没有这些键时走旧默认，不抛错
      expect(c.lanIface, '');
      expect(c.camoProvider, 'ua2f');
      expect(c.components['base'], isTrue);
      expect(c.components['camo'], isTrue);
      expect(c.components['srun'], isTrue);
      expect(c.componentSupported('camo'), isTrue);
      expect(c.modeSwitch, isFalse);
      expect(c.providers['l3'], 'nft');
      expect(c.providers['ua'], 'ua2f');
      expect(c.modules, isEmpty);
    });

    test('旧组件 swconfig 默认支持自动切换；新组件按 mode_switch 字段', () {
      final old = Capabilities.fromJson(const {'switch': 'swconfig', 'pkg': 'opkg'});
      expect(old.modeSwitch, isTrue);
      expect(old.providers['mode_switch'], 'swconfig');
      final dsa = Capabilities.fromJson(const {
        'switch': 'dsa',
        'mode_switch': false,
        'components': {'base': true, 'camo': false, 'srun': true},
        'components_reason': {'camo': '本机架构 riscv64 未内置 UA2F 二进制'},
        'providers': {'l3': 'nft', 'ua': 'ua2f', 'mode_switch': 'none', 'pkg': 'apk'},
        'modules': ['l3_ttl', 'l3_ipid', 'l3_ntp', 'ua'],
      });
      expect(dsa.modeSwitch, isFalse);
      expect(dsa.componentSupported('camo'), isFalse);
      expect(dsa.componentsReason['camo'], contains('riscv64'));
      expect(dsa.providers['pkg'], 'apk');
      expect(dsa.modules, contains('ua'));
    });
  });

  group('切片选择（0.10.0 通用化）', () {
    test('bucketFor：24.10+ 用 2410，23.05 及更早用 2305，解析失败按 2410', () {
      expect(bucketFor('25.12.5'), '2410');
      expect(bucketFor('25.12.6'), '2410');
      expect(bucketFor('24.10.8'), '2410');
      expect(bucketFor('24.10'), '2410');
      expect(bucketFor('24.10.0-rc1'), '2410');
      expect(bucketFor('23.05.5'), '2305');
      expect(bucketFor('23.05'), '2305');
      expect(bucketFor('19.07.3'), '2305');
      expect(bucketFor(''), '2410');
      expect(bucketFor('weird'), '2410');
    });

    test('pickSlice：命中架构切片，未收录回退 base-only，两缺返回 null', () {
      const idx = <String, dynamic>{
        'schema': 1,
        'version': '0.8.6',
        'slices': {
          'mipsel_24kc-2305': 'mipsel_24kc-2305.tar.gz',
          'x86_64-2410': 'x86_64-2410.tar.gz',
        },
        'fallback': 'base-only.tar.gz',
      };
      expect(pickSlice(idx, 'mipsel_24kc', '23.05.5'), 'mipsel_24kc-2305.tar.gz');
      expect(pickSlice(idx, 'x86_64', '25.12.5'), 'x86_64-2410.tar.gz');
      expect(pickSlice(idx, 'riscv64_generic', '24.10.1'), 'base-only.tar.gz');
      expect(pickSlice(idx, '', '25.12.5'), 'base-only.tar.gz');
      expect(pickSlice(const <String, dynamic>{'slices': <String, dynamic>{}}, 'x86_64', '25.12'), isNull);
    });

    test('CamoModule.state 与 RouterSwitchResult 解析', () {
      final m = CamoModule.fromJson(const {'id': 'ua', 'name': 'UA 改写（ua2f）', 'implemented': true, 'state': 'on', 'desc': ''});
      expect(m.id, 'ua');
      expect(m.on, isTrue);
      final off = CamoModule.fromJson(const {'id': 'ttl', 'implemented': true, 'state': 'off'});
      expect(off.on, isFalse);
      expect(off.state, 'off');
      // 旧组件无 state：state 为空串、on=false（界面退回 camo status 文本判定）
      final old = CamoModule.fromJson(const {'id': 'ua2f', 'implemented': true});
      expect(old.state, '');
      expect(old.on, isFalse);

      final sw = RouterSwitchResult.fromJson(const {
        'ok': true, 'switched': false, 'reason': 'unsupported-switch', 'switch': 'dsa', 'new_lan_ip': null,
      });
      expect(sw.ok, isTrue);
      expect(sw.switched, isFalse);
      expect(sw.reason, 'unsupported-switch');
      expect(sw.newLanIp, '');
      final ok = RouterSwitchResult.fromJson(const {'ok': true, 'switched': true, 'new_lan_ip': '192.168.168.1'});
      expect(ok.switched, isTrue);
      expect(ok.newLanIp, '192.168.168.1');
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
      // 0.10.0：默认留空 = 连接时自动发现（旧配置里已保存的 host 照读，由下方往返测试覆盖）
      expect(c.host, '');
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
      expect(d.host, '');
      expect(d.port, 22);
      expect(d.authType, 'key');
      expect(d.rememberPassword, isTrue);
    });
  });

  test('kAppVersion 语义化', () {
    // 0.8.3.1 起桌面端允许四段纯前端版本（3~4 段数字）。
    expect(RegExp(r'^\d+\.\d+\.\d+(\.\d+)?$').hasMatch(kAppVersion), isTrue);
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
      // 0.8.3.1 起：四段纯前端版本 tag 也认
      expect(desktopVersionFromTag('openwrt-lite-v0.8.3.1'), '0.8.3.1');
      expect(desktopVersionFromTag('openwrt-lite-v0.8.3.1.2'), isNull);
      expect(desktopVersionFromTag('openwrt-lite-v0.8.1-rc1'), isNull);
      expect(desktopVersionFromTag('v0.8.1'), isNull);
      expect(desktopVersionFromTag('openwrt-lite-v0.8'), isNull);
      expect(desktopVersionFromTag(''), isNull);
    });

    test('四段纯前端版本可被在线更新识别且高于对应三段版本', () {
      final list = [
        rel(tag: 'openwrt-lite-v0.8.3', assets: [setupAssetName('0.8.3'), setupShaAssetName('0.8.3')]),
        rel(tag: 'openwrt-lite-v0.8.3.1', assets: [setupAssetName('0.8.3.1'), setupShaAssetName('0.8.3.1')]),
      ];
      final pick = pickLatestDesktopRelease(list)!;
      expect(pick.version, '0.8.3.1');
      expect(pick.tag, 'openwrt-lite-v0.8.3.1');
      expect(pick.setup.name, 'grayrouter-desk-0.8.3.1-windows-x64-setup.exe');
      expect(pick.sha256?.name, 'grayrouter-desk-0.8.3.1-windows-x64-setup.exe.sha256');
      expect(compareVersion('0.8.3.1', '0.8.3'), 1);
      expect(compareVersion('0.8.3.1', '0.8.3.1'), 0);
      expect(compareVersion('0.8.3.2', '0.8.3.1'), 1);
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
      expect(apkAssetName('0.9.1.3'), 'grayrouter-desk-0.9.1.3-android.apk');
      expect(apkShaAssetName('0.9.1.3'), 'grayrouter-desk-0.9.1.3-android.apk.sha256');
    });

    test('挑选逻辑：带安卓 APK 资产的正式版会带出 apk/apkSha256（安卓一键更新用）', () {
      final list = [
        rel(tag: 'openwrt-lite-v0.9.1.3', assets: [setupAssetName('0.9.1.3'), setupShaAssetName('0.9.1.3')]),
        rel(tag: 'openwrt-lite-v0.9.1.4', assets: [
          setupAssetName('0.9.1.4'),
          setupShaAssetName('0.9.1.4'),
          apkAssetName('0.9.1.4'),
          apkShaAssetName('0.9.1.4'),
        ]),
      ];
      final pick = pickLatestDesktopRelease(list)!;
      expect(pick.version, '0.9.1.4');
      expect(pick.apk?.name, 'grayrouter-desk-0.9.1.4-android.apk');
      expect(pick.apkSha256?.name, 'grayrouter-desk-0.9.1.4-android.apk.sha256');
      // 旧版本没带 APK：字段为 null（安卓端退回「打开发布页下载」）
      final old = pickLatestDesktopRelease(list.take(1).toList())!;
      expect(old.apk, isNull);
      expect(old.apkSha256, isNull);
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

  group('TrafficMeter 流量曲线计量（0.8.3.1）', () {
    const sample = 'Inter-|   Receive                                                |  Transmit\n'
        ' face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n'
        '    lo: 1000 10 0 0 0 0 0 0 2000 20 0 0 0 0 0 0\n'
        ' br-lan: 123456 100 0 0 0 0 0 0 654321 200 0 0 0 0 0 0\n'
        '  eth0: 7 1 0 0 0 0 0 0 9 1 0 0 0 0 0 0\n';

    test('解析 /proc/net/dev：取 rx/tx 两列并忽略表头/坏行', () {
      final m = parseProcNetDev(sample);
      expect(m.keys, containsAll(<String>['lo', 'br-lan', 'eth0']));
      expect(m['br-lan']!.rxBytes, 123456);
      expect(m['br-lan']!.txBytes, 654321);
      expect(m['eth0']!.rxBytes, 7);
      expect(m['eth0']!.txBytes, 9);
      expect(parseProcNetDev('').isEmpty, isTrue);
      expect(parseProcNetDev('garbage line').isEmpty, isTrue);
      expect(parseProcNetDev(' br0: 1 2 3').isEmpty, isTrue); // 字段不足
    });

    test('速率换算：负增量（计数器回绕）与零时长按 0', () {
      expect(trafficRateBps(1000, 1000), 1000);
      expect(trafficRateBps(2048, 500), 4096);
      expect(trafficRateBps(-5, 1000), 0);
      expect(trafficRateBps(100, 0), 0);
    });

    test('1Hz 采样：差分出速率、固定 30 点窗口、revision 递增，清空归零可重来', () async {
      var rx = 1000;
      var tx = 500;
      final meter = TrafficMeter(
        readNetDev: () async {
          rx += 2048; // 每个样本 +2 KiB 接收
          tx += 1024; // +1 KiB 发送
          return 'h1\nh2\n br-lan: $rx 1 0 0 0 0 0 0 $tx 1 0 0 0 0 0 0\n';
        },
        ifaceOf: () => 'br-lan',
        canSample: () => true,
        interval: const Duration(milliseconds: 40),
      );
      meter.watch();
      try {
        await Future<void>.delayed(const Duration(milliseconds: 900));
        expect(meter.revision, greaterThanOrEqualTo(2));
        expect(meter.latestUp, isNotNull);
        expect(meter.latestUp!, greaterThan(0));
        expect(meter.latestDown!, greaterThan(meter.latestUp!)); // 接收增量更大
        expect(meter.upSamples.length, kTrafficWindow);
        expect(meter.downSamples.length, kTrafficWindow);
        expect(meter.peakDown, greaterThanOrEqualTo(meter.latestDown!));
        expect(meter.peakUp, greaterThanOrEqualTo(meter.latestUp!));
        meter.clear();
        expect(meter.revision, 0);
        expect(meter.latestUp, isNull);
        expect(meter.latestDown, isNull);
        expect(meter.peakUp, 0);
        expect(meter.upSamples.every((v) => v == 0), isTrue);
        expect(meter.downSamples.every((v) => v == 0), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 250));
        expect(meter.revision, greaterThanOrEqualTo(1)); // 清空后从 1 重新累计
      } finally {
        meter.dispose();
      }
    });

    test('不可采样（未连接/操作中）与未知接口：不产生样本', () async {
      var allow = false;
      var iface = 'br-lan';
      final meter = TrafficMeter(
        readNetDev: () async => ' br-lan: 10 1 0 0 0 0 0 0 20 1 0 0 0 0 0 0\n',
        ifaceOf: () => iface,
        canSample: () => allow,
        interval: const Duration(milliseconds: 30),
      );
      meter.watch();
      try {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(meter.revision, 0);
        allow = true;
        iface = 'wan'; // caps 里还没有该接口
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(meter.revision, 0);
        iface = 'br-lan';
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(meter.revision, greaterThanOrEqualTo(1));
      } finally {
        meter.dispose();
      }
    });

    test('watch/unwatch 配对：全部离开后停止采样定时器', () async {
      final meter = TrafficMeter(
        readNetDev: () async => ' br-lan: 10 1 0 0 0 0 0 0 20 1 0 0 0 0 0 0\n',
        ifaceOf: () => 'br-lan',
        canSample: () => true,
        interval: const Duration(milliseconds: 30),
      );
      meter.watch();
      meter.watch();
      expect(meter.sampling, isTrue);
      meter.unwatch();
      expect(meter.sampling, isTrue); // 还有 1 个观察者
      meter.unwatch();
      expect(meter.sampling, isFalse);
      meter.dispose();
    });
  });

  group('UiPrefs 外观偏好（0.8.4 / 0.8.4.1 / 0.9.1.1 多主题）', () {
    test('默认 = 极致玻璃 + 平滑切换 + 海峡蓝 + 深色 + 非纯黑（与 0.9.0.1 观感一致）', () {
      final p = UiPrefs();
      expect(p.glass, GlassMode.ultra);
      expect(p.motion, MotionMode.smooth);
      expect(p.themeId, kDefaultThemeId);
      expect(p.themePreset.name, '海峡蓝');
      expect(p.brightnessMode, ThemeBrightnessMode.dark);
      expect(p.pureBlack, isFalse);
      expect(p.isDefault, isTrue);
      expect(p.prismThemeMode, ThemeMode.dark);
      expect(p.prismLiquidGlass, LiquidGlassQuality.ultra);
      expect(p.animationsDisabled, isFalse);
      expect(p.pageDuration, const Duration(milliseconds: 300));
      expect(p.scale(const Duration(milliseconds: 250)), const Duration(milliseconds: 250));
      p.dispose();
    });

    test('JSON 往返（version 3）；0.8.4 旧动画档位与 v2 旧文件自动迁移；未知/缺省回落默认', () {
      final j = UiPrefs(
        glass: GlassMode.off,
        motion: MotionMode.fade,
        themeId: 'dusk_purple',
        brightnessMode: ThemeBrightnessMode.light,
        pureBlack: true,
      ).toJson();
      expect(j['version'], 3);
      expect(j['themeId'], 'dusk_purple');
      expect(j['brightness'], 'light');
      expect(j['pureBlack'], isTrue);
      expect(j['motion'], 'fade');
      final back = UiPrefs.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
      expect(back.glass, GlassMode.off);
      expect(back.motion, MotionMode.fade);
      expect(back.themeId, 'dusk_purple');
      expect(back.brightnessMode, ThemeBrightnessMode.light);
      expect(back.pureBlack, isTrue);
      for (final m in MotionMode.values) {
        expect(UiPrefs.fromJson(<String, dynamic>{'motion': m.name}).motion, m);
      }
      for (final b in ThemeBrightnessMode.values) {
        expect(UiPrefs.fromJson(<String, dynamic>{'brightness': b.name}).brightnessMode, b);
      }
      for (final t in kThemePresets) {
        expect(UiPrefs.fromJson(<String, dynamic>{'themeId': t.id}).themeId, t.id);
      }
      // 0.8.4 旧动画档位迁移：off→none；subtle→fade；standard（旧默认）与 soft→smooth（新默认）。
      expect(UiPrefs.fromJson(<String, dynamic>{'motion': 'off'}).motion, MotionMode.none);
      expect(UiPrefs.fromJson(<String, dynamic>{'motion': 'subtle'}).motion, MotionMode.fade);
      expect(UiPrefs.fromJson(<String, dynamic>{'motion': 'standard'}).motion, MotionMode.smooth);
      expect(UiPrefs.fromJson(<String, dynamic>{'motion': 'soft'}).motion, MotionMode.smooth);
      // 0.9.1.1：v2 旧文件（没有主题/明暗/纯黑字段）→ 海峡蓝 + 深色 + 非纯黑，旧用户观感不变。
      final legacy = UiPrefs.fromJson(<String, dynamic>{'version': 2, 'glass': 'standard', 'motion': 'fade'});
      expect(legacy.themeId, 'strait_blue');
      expect(legacy.brightnessMode, ThemeBrightnessMode.dark);
      expect(legacy.pureBlack, isFalse);
      expect(legacy.glass, GlassMode.standard);
      expect(legacy.motion, MotionMode.fade);
      final bad = UiPrefs.fromJson(<String, dynamic>{
        'glass': 'neon',
        'motion': 3,
        'themeId': 'no_such_theme',
        'brightness': 7,
        'pureBlack': 'yes',
      });
      expect(bad.glass, GlassMode.ultra);
      expect(bad.motion, MotionMode.smooth);
      expect(bad.themeId, kDefaultThemeId);
      expect(bad.brightnessMode, ThemeBrightnessMode.dark);
      expect(bad.pureBlack, isFalse);
      final empty = UiPrefs.fromJson(<String, dynamic>{});
      expect(empty.glass, GlassMode.ultra);
      expect(empty.motion, MotionMode.smooth);
      expect(empty.themeId, kDefaultThemeId);
      expect(empty.brightnessMode, ThemeBrightnessMode.dark);
      expect(empty.pureBlack, isFalse);
      // 构造器：未知主题 id 回退默认，合法 id 保留。
      expect(UiPrefs(themeId: 'neon').themeId, kDefaultThemeId);
      expect(UiPrefs(themeId: 'amber').themeId, 'amber');
    });

    test('档位映射：玻璃/明暗 → PrismApp，动画 → 时长/动效开关', () {
      expect(UiPrefs(glass: GlassMode.off).prismLiquidGlass, isNull);
      expect(UiPrefs(glass: GlassMode.standard).prismLiquidGlass, LiquidGlassQuality.standard);
      expect(UiPrefs(glass: GlassMode.ultra).prismLiquidGlass, LiquidGlassQuality.ultra);

      expect(UiPrefs(brightnessMode: ThemeBrightnessMode.dark).prismThemeMode, ThemeMode.dark);
      expect(UiPrefs(brightnessMode: ThemeBrightnessMode.light).prismThemeMode, ThemeMode.light);
      expect(UiPrefs(brightnessMode: ThemeBrightnessMode.system).prismThemeMode, ThemeMode.system);

      final none = UiPrefs(motion: MotionMode.none);
      expect(none.animationsDisabled, isTrue);
      expect(none.pageDuration, Duration.zero);
      expect(none.scale(const Duration(milliseconds: 250)), Duration.zero);

      final smooth = UiPrefs(motion: MotionMode.smooth);
      expect(smooth.animationsDisabled, isFalse);
      expect(smooth.pageDuration, const Duration(milliseconds: 300));
      expect(smooth.scale(const Duration(milliseconds: 250)), const Duration(milliseconds: 250));

      final fade = UiPrefs(motion: MotionMode.fade);
      expect(fade.animationsDisabled, isFalse);
      expect(fade.pageDuration, const Duration(milliseconds: 220));
      expect(fade.scale(const Duration(milliseconds: 250)), const Duration(milliseconds: 250));
    });

    test('setGlass/setMotion/setTheme/setBrightnessMode/setPureBlack 通知并写盘，同值不通知，resetDefaults 回默认', () async {
      final f = File(UiPrefs.filePath);
      final had = f.existsSync();
      final backup = had ? f.readAsStringSync() : null;
      final p = UiPrefs();
      var n = 0;
      p.addListener(() => n++);
      try {
        await p.setGlass(GlassMode.standard);
        await p.setMotion(MotionMode.none);
        await p.setTheme('dusk_purple');
        await p.setBrightnessMode(ThemeBrightnessMode.light);
        await p.setPureBlack(true);
        expect(n, 5);
        expect(p.isDefault, isFalse);
        final loaded = await UiPrefs.load();
        expect(loaded.glass, GlassMode.standard);
        expect(loaded.motion, MotionMode.none);
        expect(loaded.themeId, 'dusk_purple');
        expect(loaded.brightnessMode, ThemeBrightnessMode.light);
        expect(loaded.pureBlack, isTrue);
        // 同值：不通知。
        await p.setMotion(MotionMode.none);
        await p.setTheme('dusk_purple');
        await p.setBrightnessMode(ThemeBrightnessMode.light);
        await p.setPureBlack(true);
        expect(n, 5);
        // 未知主题 id：回退默认（与从「暮紫」切到默认等价，会通知一次）。
        await p.setTheme('no_such_theme');
        expect(p.themeId, kDefaultThemeId);
        expect(n, 6);
        await p.resetDefaults();
        expect(n, 7);
        expect(p.isDefault, isTrue);
        expect(p.glass, GlassMode.ultra);
        expect(p.motion, MotionMode.smooth);
        expect(p.themeId, kDefaultThemeId);
        expect(p.brightnessMode, ThemeBrightnessMode.dark);
        expect(p.pureBlack, isFalse);
        final l2 = await UiPrefs.load();
        expect(l2.glass, GlassMode.ultra);
        expect(l2.motion, MotionMode.smooth);
        expect(l2.themeId, kDefaultThemeId);
        expect(l2.brightnessMode, ThemeBrightnessMode.dark);
        expect(l2.pureBlack, isFalse);
        loaded.dispose();
        l2.dispose();
      } finally {
        p.dispose();
        if (had) {
          f.writeAsStringSync(backup!);
        } else if (f.existsSync()) {
          f.deleteSync();
        }
      }
    });
  });
}
