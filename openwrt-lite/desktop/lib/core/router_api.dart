// 路由器端命令的类型化封装：全部走 grayrouter-owrt 的 --json / 固定文本输出。
// 业务规则只在路由器端一份；这里只做调用、解析与脱敏。
import 'models.dart';
import 'router_client.dart';

class RouterApi {
  final RouterClient client;
  RouterApi(this.client);

  static String? _jsonStr(Object? v) => v == null ? null : '$v';

  Future<OsProbe> probeOs() async {
    final r = await client.exec(
      "if [ -r /etc/openwrt_release ]; then . /etc/openwrt_release 2>/dev/null; fi; "
      "printf 'GR_OS=%s|%s|%s\\n' \"\$DISTRIB_ID\" \"\$DISTRIB_RELEASE\" \"\$DISTRIB_ARCH\"",
    );
    for (final line in r.out.split('\n')) {
      final t = line.trim();
      if (t.startsWith('GR_OS=')) {
        final parts = t.substring(6).split('|');
        String at(int i) => i < parts.length ? parts[i].trim() : '';
        return OsProbe(at(0), at(1), at(2));
      }
    }
    return const OsProbe('', '', '');
  }

  /// 0.5.0+ 后端才有 capabilities；未安装基础组件（命令不存在）返回 null。
  Future<Capabilities?> capabilitiesOrNull() async {
    final r = await client.exec('grayrouter-owrt capabilities --json');
    final j = tryDecodeJsonObject(r.out);
    if (r.code != 0 || j == null) return null;
    return Capabilities.fromJson(j);
  }

  Future<RouterState> status() async {
    final r = await client.exec('grayrouter-owrt component status --json');
    final j = tryDecodeJsonObject(r.out);
    if (j == null) {
      throw RouterException('读取组件状态失败（rc=${r.code}）：${r.text}', code: r.code);
    }
    return RouterState.fromJson(j);
  }

  Future<List<ComponentInfo>> listComponents() async {
    final r = await client.exec('grayrouter-owrt component list --json');
    final a = tryDecodeJsonArray(r.out);
    if (a == null) return const <ComponentInfo>[];
    return a.map(ComponentInfo.fromJson).toList(growable: false);
  }

  Future<CheckResult> checkConfig({String expectVersion = ''}) async {
    var cmd = 'grayrouter-owrt check-config --json';
    if (expectVersion.isNotEmpty) cmd += ' --expect-version ${shellQuote(expectVersion)}';
    final r = await client.exec(cmd);
    final j = tryDecodeJsonObject(r.out);
    if (j == null || !j.containsKey('items')) {
      throw RouterException('配置体检失败（rc=${r.code}）：${r.text}', code: r.code);
    }
    // 注意：有不足项时返回码为 1，不是错误
    return CheckResult.fromJson(j);
  }

  Future<String> camoStatus() => _text('grayrouter-owrt camo status');

  /// 连接设备（0.7.7）：Wi-Fi 关联站点 + ARP 邻居合并（按 MAC 去重）。
  /// 旧版本路由器端无该命令 → 返回空列表。
  Future<List<LanDevice>> devices() async {
    final r = await client.exec('grayrouter-owrt devices --json');
    final j = tryDecodeJsonObject(r.out);
    if (r.code != 0 || j == null || j['ok'] != true) return const <LanDevice>[];
    final list = j['devices'];
    if (list is! List) return const <LanDevice>[];
    return [for (final e in list) if (e is Map) LanDevice.fromJson(e.cast<String, dynamic>())];
  }

  /// 伪装模块注册表（未来新增伪装模块后桌面端自动出现）。
  Future<List<CamoModule>> camoModules() async {
    final r = await client.exec('grayrouter-owrt camo modules --json');
    final j = tryDecodeJsonObject(r.out);
    if (j == null || j['ok'] != true) return const <CamoModule>[];
    final list = j['modules'];
    if (list is! List) return const <CamoModule>[];
    return [for (final e in list) if (e is Map) CamoModule.fromJson(e.cast<String, dynamic>())];
  }

  /// 网络模式切换（router on / off / confirm）。
  /// 0.10.0+：`router on/off --json` 返回 {ok,switched,reason,switch,new_lan_ip}；
  /// 旧组件（0.8.5）不认 --json 只回文本：从「`http://<ip>/`」兜底解析新 LAN 地址。
  Future<RouterSwitchResult> routerOn() => _routerSwitch('router on');
  Future<RouterSwitchResult> routerOff() => _routerSwitch('router off');
  Future<String> routerConfirm() => _checked('grayrouter-owrt router confirm');

  Future<RouterSwitchResult> _routerSwitch(String sub) async {
    final r = await client.exec('grayrouter-owrt $sub --json');
    final j = tryDecodeJsonObject(r.out);
    if (j != null && (r.code == 0 || j['ok'] == true)) {
      return RouterSwitchResult.fromJson(j);
    }
    if (r.code != 0) {
      throw RouterException(r.text.isNotEmpty ? r.text : '网络模式切换失败（rc=${r.code}）', code: r.code);
    }
    final m = RegExp(r'http://([0-9]{1,3}(?:\.[0-9]{1,3}){3})').firstMatch(r.text);
    return RouterSwitchResult(ok: true, switched: true, newLanIp: m?.group(1) ?? '', message: r.text);
  }
  Future<String> camoOn() => _checked('grayrouter-owrt camo on');
  Future<String> camoOff() => _checked('grayrouter-owrt camo off');

  Future<SrunCheck> srunCheck() async {
    final r = await client.exec('grayrouter-owrt srun check');
    final line = findKvLine(r.out, 'CHECK');
    final map = line == null ? <String, String>{} : parseKv(line);
    return SrunCheck(map, r.text);
  }

  Future<String> srunSet({
    required String domain,
    required String username,
    required String userType,
    required String password,
  }) async {
    final cmd = 'grayrouter-owrt srun set --domain ${shellQuote(domain)} '
        '--username ${shellQuote(username)} --user-type ${shellQuote(userType)} --password-stdin';
    final r = await client.exec(cmd, stdinText: '$password\n');
    if (r.code != 0) {
      throw RouterException(r.text.isNotEmpty ? r.text : '写入深澜账号失败（rc=${r.code}）', code: r.code);
    }
    return maskSecrets(r.text);
  }

  /// 返回脱敏后的输出（成功/失败都返回文本，由界面展示）。
  Future<String> srunLogin() async {
    final r = await client.exec('grayrouter-owrt srun login --debug');
    return maskSecrets(r.text);
  }

  Future<String> srunAutoOn() => _checked('grayrouter-owrt srun auto on');
  Future<String> srunAutoOff() => _checked('grayrouter-owrt srun auto off');

  /// 校园网门户地址自动检测（srun detect --json）。
  /// 返回 null 表示路由器端不支持（旧版脚本）或输出无法解析。
  Future<SrunDetect?> srunDetect() async {
    final r = await client.exec('grayrouter-owrt srun detect --json');
    if (r.code != 0) {
      throw RouterException(r.text.isNotEmpty ? r.text : '门户检测失败（rc=${r.code}）', code: r.code);
    }
    final j = tryDecodeJsonObject(r.out);
    if (j == null) return null;
    if (j['ok'] != true) {
      throw RouterException(_jsonStr(j['message']) ?? '门户检测失败', kind: 'remote');
    }
    final code = j['code'];
    return SrunDetect(
      mode: _jsonStr(j['mode']) ?? '',
      iface: _jsonStr(j['iface']) ?? '',
      ip: _jsonStr(j['ip']) ?? '',
      code: code is int ? code : null,
      direct: j['direct'] == true,
      portalUrl: _jsonStr(j['portal_url']) ?? '',
      portalHost: _jsonStr(j['portal_host']) ?? '',
      message: _jsonStr(j['message']) ?? '',
    );
  }

  Future<String> logs() async {
    const cmd = "echo '--- 最近一次认证结果 ---'; cat /tmp/grayrouter-srun.last 2>/dev/null || echo '(暂无记录)'; "
        "echo; echo '--- 认证输出（最近 30 行，已脱敏）---'; "
        "if [ -f /tmp/grayrouter-srun.log ]; then sed -e 's/password.*/password: ******/g' -e 's/passwd.*/passwd: ******/g' /tmp/grayrouter-srun.log | tail -n 30; else echo '(暂无输出日志)'; fi; "
        "echo; echo '--- 自动守护日志（最近 15 行）---'; tail -n 15 /tmp/grayrouter-srun-watch.log 2>/dev/null || echo '(暂无守护日志)'";
    final r = await client.exec(cmd);
    return maskSecrets(r.text);
  }

  Future<String> diag() async {
    final r = await client.exec('grayrouter-owrt diag');
    return r.text;
  }

  Future<String> componentInstall(String id, String remotePkgDir) async {
    final r = await client.exec('GR_PKG_DIR=$remotePkgDir grayrouter-owrt component install $id');
    if (r.code != 0) {
      throw RouterException(r.text.isNotEmpty ? r.text : '安装失败（rc=${r.code}）', code: r.code);
    }
    return r.text;
  }

  Future<String> componentRemove(String id, {bool purge = false}) async {
    final cmd = 'grayrouter-owrt component remove $id${purge ? ' --purge-config' : ''}';
    final r = await client.exec(cmd);
    if (r.code != 0) {
      throw RouterException(r.text.isNotEmpty ? r.text : '卸载失败（rc=${r.code}）', code: r.code);
    }
    return r.text;
  }

  /// 导出配置（0.7.2）：路由器端把 /etc/grayrouter-owrt + UA 改写后端配置打成 tar.gz
  /// 直接输出到 stdout，桌面端经 execBytes 读原始字节（不按文本解码）。
  Future<({String file, List<int> bytes})> configExport() async {
    final r = await client.execBytes('grayrouter-owrt config export');
    if (!r.ok || !r.gzip || r.out.isEmpty) {
      throw RouterException('导出失败（rc=${r.code}）：${r.err}', code: r.code);
    }
    return (file: 'grayrouter-config.tar.gz', bytes: r.out);
  }

  /// 导入配置（0.7.2）：remotePath 为已上传到路由器 /tmp 的 tar.gz 路径。
  Future<String> configImport(String remotePath) async {
    final r = await client.exec('grayrouter-owrt config import --from ${shellQuote(remotePath)} --json');
    final j = tryDecodeJsonObject(r.out);
    if (r.code != 0 || j == null || j['ok'] != true) {
      throw RouterException('导入失败（rc=${r.code}）：${r.text}', code: r.code);
    }
    return _jsonStr(j['message']) ?? r.text;
  }

  Future<String> _text(String cmd) async {
    final r = await client.exec(cmd);
    if (r.code != 0) {
      throw RouterException(r.text.isNotEmpty ? r.text : '命令失败（rc=${r.code}）', code: r.code);
    }
    return r.text;
  }

  Future<String> _checked(String cmd) => _text(cmd);
}

/// 把输出里的密码打码（与 PS 端一致）。
/// 注意：Dart 的 replaceAll 不支持 $1 捕获组，必须用 replaceAllMapped。
String maskSecrets(String s) => s.replaceAllMapped(
      RegExp(r'(password\s*[:=]\s*)\S+', caseSensitive: false),
      (m) => '${m[1]}******',
    );
