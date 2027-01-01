// 数据模型：与路由器端 grayrouter-owrt 的 --json / KV 输出一一对应。
// 解析函数保持纯 Dart（不依赖 Flutter），可用 `dart test` 直接测。

String _s(Object? v) => v == null ? '' : '$v';
double? _d(Object? v) => v == null ? null : double.tryParse('$v');
List<String> _dns(Object? v) {
  if (v is! List) return const <String>[];
  return [for (final e in v) if (e != null) '$e'];
}

int? _i(Object? v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse('${v ?? ''}');
}

class ExecResult {
  final int code;
  final String out;
  final String err;
  const ExecResult(this.code, this.out, this.err);

  /// 合并输出：优先 stdout，stderr 有内容时一并带上（用于提示/日志）。
  String get text {
    final o = out.trim();
    final e = err.trim();
    if (o.isNotEmpty && e.isNotEmpty) return '$o\n$e';
    return o.isNotEmpty ? o : e;
  }
}

class Capabilities {
  final String backend;
  final String mode;
  final String osId;
  final String osRelease;
  final String arch;
  final String kernel;
  final String model;
  final String pkg;
  final String wanIface;
  final String wanIpv4;
  final String lanIp;
  final String switchStyle;
  final int? overlayFreeKb;
  final int? memAvailKb;
  final int? overlayUsedKb;
  final int? overlayTotalKb;
  final int? memTotalKb;
  final int? memCachedKb;
  final int? memBuffersKb;
  final int? memSlabKb;
  final String gateway;
  final List<String> dns;
  final double? load1;
  final double? load5;
  final double? load15;
  final int? uptimeS;
  final int? procs;
  final int? conntrack;
  final int? leases;
  final int? statIdle;
  final int? statTotal;
  final String netIface;
  final int? netRxBytes;
  final int? netTxBytes;
  final List<ProcMem> procsDetail;
  final List<NetDevBytes> netDevs;
  final Map<String, bool> tools;

  // ---- 0.10.0 通用化新增字段（旧组件 0.8.5 没有：解析时走旧默认，不抛错） ----
  /// LAN 接口名（lan_iface）；旧组件为空。
  final String lanIface;

  /// UA 改写后端标识（camo_provider，如 ua2f）；旧组件默认 ua2f。
  final String camoProvider;

  /// 各组件在本机/本安装包内是否可用：base / camo / srun；旧组件默认全部可用。
  final Map<String, bool> components;

  /// 组件不可用原因（components_reason）；可用时为空串。
  final Map<String, String> componentsReason;

  /// 是否支持自动模式切换（mode_switch）；旧组件按 switch，用 swconfig 时视为支持。
  final bool modeSwitch;

  /// 能力提供者：l3 / ua / mode_switch / pkg；旧组件按 0.8.5 事实合成。
  final Map<String, String> providers;

  /// 已实现能力模块清单（modules）；旧组件为空。
  final List<String> modules;

  const Capabilities({
    required this.backend,
    required this.mode,
    required this.osId,
    required this.osRelease,
    required this.arch,
    required this.kernel,
    required this.model,
    required this.pkg,
    required this.wanIface,
    required this.wanIpv4,
    required this.lanIp,
    required this.switchStyle,
    required this.overlayFreeKb,
    required this.memAvailKb,
    this.overlayUsedKb,
    this.overlayTotalKb,
    this.memTotalKb,
    this.memCachedKb,
    this.memBuffersKb,
    this.memSlabKb,
    this.gateway = '',
    this.dns = const <String>[],
    this.load1,
    this.load5,
    this.load15,
    this.uptimeS,
    this.procs,
    this.conntrack,
    this.leases,
    this.statIdle,
    this.statTotal,
    this.netIface = '',
    this.netRxBytes,
    this.netTxBytes,
    this.procsDetail = const <ProcMem>[],
    this.netDevs = const <NetDevBytes>[],
    this.lanIface = '',
    this.camoProvider = 'ua2f',
    this.components = const <String, bool>{'base': true, 'camo': true, 'srun': true},
    this.componentsReason = const <String, String>{},
    this.modeSwitch = false,
    this.providers = const <String, String>{},
    this.modules = const <String>[],
    required this.tools,
  });

  /// 某组件在本机是否可用（缺省按可用处理，兼容旧组件）。
  bool componentSupported(String id) => components[id] != false;

  factory Capabilities.fromJson(Map<String, dynamic> j) {
    final os = (j['os'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final tj = (j['tools'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final tools = <String, bool>{};
    tj.forEach((k, v) => tools[k] = v == true);
    final pdj = (j['procs_detail'] as List?) ?? const <Object?>[];
    final ndj = (j['net_devs'] as List?) ?? const <Object?>[];
    final pkgName = _s(j['pkg']);
    final switchName = _s(j['switch']);
    Map<String, dynamic> asMap(Object? v) =>
        v is Map ? v.cast<String, dynamic>() : const <String, dynamic>{};
    Map<String, bool> parseBools(Object? v) => {
          for (final e in asMap(v).entries) e.key: e.value == true,
        };
    Map<String, String> parseStrs(Object? v) => {
          for (final e in asMap(v).entries) e.key: _s(e.value),
        };
    final comps = parseBools(j['components']);
    final reasons = parseStrs(j['components_reason']);
    final provRaw = parseStrs(j['providers']);
    final provs = provRaw.isNotEmpty
        ? provRaw
        : <String, String>{
            'l3': 'nft',
            'ua': 'ua2f',
            'mode_switch': switchName,
            'pkg': pkgName,
          };
    final modRaw = j['modules'];
    final mods = modRaw is List ? [for (final e in modRaw) _s(e)] : const <String>[];
    return Capabilities(
      backend: _s(j['backend']),
      mode: _s(j['mode']),
      osId: _s(os['id']),
      osRelease: _s(os['release']),
      arch: _s(os['arch']),
      kernel: _s(os['kernel']),
      model: _s(os['model']),
      pkg: _s(j['pkg']),
      wanIface: _s(j['wan_iface']),
      wanIpv4: _s(j['wan_ipv4']),
      lanIp: _s(j['lan_ip']),
      switchStyle: switchName,
      lanIface: _s(j['lan_iface']),
      camoProvider: _s(j['camo_provider']).isEmpty ? 'ua2f' : _s(j['camo_provider']),
      components: comps.isEmpty
          ? const <String, bool>{'base': true, 'camo': true, 'srun': true}
          : comps,
      componentsReason: reasons,
      modeSwitch: j['mode_switch'] is bool ? j['mode_switch'] == true : switchName == 'swconfig',
      providers: provs,
      modules: mods,
      overlayFreeKb: _i(j['overlay_free_kb']),
      memAvailKb: _i(j['mem_avail_kb']),
      overlayUsedKb: _i(j['overlay_used_kb']),
      overlayTotalKb: _i(j['overlay_total_kb']),
      memTotalKb: _i(j['mem_total_kb']),
      memCachedKb: _i(j['mem_cached_kb']),
      memBuffersKb: _i(j['mem_buffers_kb']),
      memSlabKb: _i(j['mem_slab_kb']),
      gateway: _s(j['gateway']),
      dns: _dns(j['dns']),
      load1: _d(j['load1']),
      load5: _d(j['load5']),
      load15: _d(j['load15']),
      uptimeS: _i(j['uptime_s']),
      procs: _i(j['procs']),
      conntrack: _i(j['conntrack']),
      leases: _i(j['leases']),
      statIdle: _i(j['stat_idle']),
      statTotal: _i(j['stat_total']),
      netIface: _s(j['net_iface']),
      netRxBytes: _i(j['net_rx_bytes']),
      netTxBytes: _i(j['net_tx_bytes']),
      procsDetail: pdj
          .whereType<Map>()
          .map((e) => ProcMem(name: _s(e['name']), rssKb: _i(e['rss_kb']) ?? 0))
          .toList(growable: false),
      netDevs: ndj
          .whereType<Map>()
          .map((e) => NetDevBytes(
                name: _s(e['name']),
                rxBytes: _i(e['rx_bytes']) ?? 0,
                txBytes: _i(e['tx_bytes']) ?? 0,
              ))
          .toList(growable: false),
      tools: tools,
    );
  }

  bool tool(String name) => tools[name] == true;

  /// 例如：OpenWrt 25.12.6（内核 6.12.112，mipsel_24kc）
  String get osText {
    final rel = osRelease.isEmpty ? '?' : osRelease;
    return 'OpenWrt $rel（内核 $kernel，$arch）';
  }

  String get switchText => switchStyle == 'swconfig' ? 'swconfig' : (switchStyle.isEmpty ? '-' : switchStyle);
}

class OsProbe {
  final String id;
  final String release;
  final String arch;
  const OsProbe(this.id, this.release, this.arch);
  bool get isOpenWrt => id == 'OpenWrt';
  String get text => '$id $release ${arch.isEmpty ? '' : '($arch)'}'.trim();
}

/// 进程内存明细（capabilities.procs_detail，按 RSS 降序取 Top）。
class ProcMem {
  final String name;
  final int rssKb;
  const ProcMem({required this.name, required this.rssKb});
}

/// 逐接口累计收发字节（capabilities.net_devs，不含 lo）。
class NetDevBytes {
  final String name;
  final int rxBytes;
  final int txBytes;
  const NetDevBytes({required this.name, required this.rxBytes, required this.txBytes});
}

// ---------------- 卡片右侧详情面板的数据 Spec（0.7.1，FlClash 仪表盘同款交互） ----------------

/// 详情面板的一行：标签 + 数值 + 可选小注释 + 可选进度条（0..100）。
class GrDetailRow {
  final String label;
  final String value;
  final String? note;
  final double? percent;
  const GrDetailRow({required this.label, required this.value, this.note, this.percent});
}

/// 详情面板的一个分组小节（如「内存分布」「进程占用 Top」）。
class GrDetailSection {
  final String title;
  final List<GrDetailRow> rows;
  const GrDetailSection({required this.title, required this.rows});
}

/// 卡片详情 Spec：title 为面板标题；build 为取数闭包，面板随轮询实时重建。
typedef GrDetailSections = List<GrDetailSection> Function();

class GrDetailSpec {
  final String title;
  final GrDetailSections build;

  /// 面板顶部的主操作按钮（如「打开体检页」）；低频入口统一收进面板。
  final GrDetailPanelAction? action;
  const GrDetailSpec({required this.title, required this.build, this.action});
}

/// 详情面板顶部的主操作按钮（如「打开体检页」）。
class GrDetailPanelAction {
  final String label;
  final void Function() onTap;
  const GrDetailPanelAction({required this.label, required this.onTap});
}

/// 连接设备（capabilities.devices / `devices --json`，0.7.7）：
/// type = wifi | wired；band = 2.4G | 5G | -；signal = dBm 或 -；
/// AP 模式 DHCP 在上级，hostname 为 -。
class LanDevice {
  final String type;
  final String band;
  final String iface;
  final String mac;
  final String signal;
  final String connected;
  final String ip;
  final String hostname;

  const LanDevice({
    required this.type,
    required this.band,
    required this.iface,
    required this.mac,
    required this.signal,
    required this.connected,
    required this.ip,
    required this.hostname,
  });

  factory LanDevice.fromJson(Map<String, dynamic> j) => LanDevice(
        type: _s(j['type']),
        band: _s(j['band']),
        iface: _s(j['iface']),
        mac: _s(j['mac']),
        signal: _s(j['signal']),
        connected: _s(j['connected']),
        ip: _s(j['ip']),
        hostname: _s(j['hostname']),
      );

  bool get isWifi => type == 'wifi';
  String get label => hostname != '-' && hostname.isNotEmpty
      ? hostname
      : (ip != '-' ? ip : mac);
}

class RouterState {
  final String base;
  final String camo;
  final String camoRun;
  final String srun;
  final String srunCfg;
  final String srunAuto;
  final String watch;
  final String mode;
  final String iface;
  final String hasIpv4;
  final String online;
  final String ver;
  final String verify;

  const RouterState({
    required this.base,
    required this.camo,
    required this.camoRun,
    required this.srun,
    required this.srunCfg,
    required this.srunAuto,
    required this.watch,
    required this.mode,
    required this.iface,
    required this.hasIpv4,
    required this.online,
    required this.ver,
    required this.verify,
  });

  factory RouterState.fromJson(Map<String, dynamic> j) => RouterState(
        base: _s(j['base']),
        camo: _s(j['camo']),
        camoRun: _s(j['camo_run']),
        srun: _s(j['srun']),
        srunCfg: _s(j['srun_cfg']),
        srunAuto: _s(j['srun_auto']),
        watch: _s(j['watch']),
        mode: _s(j['mode']),
        iface: _s(j['iface']),
        hasIpv4: _s(j['has_ipv4']),
        online: _s(j['online']),
        ver: _s(j['ver']),
        verify: _s(j['verify']),
      );

  bool get baseOn => base == 'on';
  bool get camoInstalled => camo == 'on';
  bool get camoRunning => camoRun == 'on';
  bool get srunInstalled => srun == 'on';
  bool get srunCfgOk => srunCfg == 'ok';
  bool get srunAutoOn => srunAuto == 'on';
  bool get watchRunning => watch == 'on';
  bool get isRouter => mode == 'router';
  bool get hasIpv4On => hasIpv4 == 'yes';
  bool get onlineYes => online == 'yes';
  bool get verifyOk => verify == 'ok';

  String get modeCn {
    if (mode == 'router') return 'router 路由模式';
    if (mode == 'ap') return 'AP 桥接模式';
    return mode.isEmpty ? '未知模式' : mode;
  }
}

class ComponentInfo {
  final String id;
  final String name;
  final bool installed;
  final bool running;
  final bool supported;
  final String reason;
  final int needKb;
  final String desc;

  const ComponentInfo({
    required this.id,
    required this.name,
    required this.installed,
    required this.running,
    required this.supported,
    required this.reason,
    required this.needKb,
    required this.desc,
  });

  factory ComponentInfo.fromJson(Map<String, dynamic> j) => ComponentInfo(
        id: _s(j['id']),
        name: _s(j['name']),
        installed: j['installed'] == true,
        running: j['running'] == true,
        supported: j['supported'] == true,
        reason: _s(j['reason']),
        needKb: _i(j['need_kb']) ?? 0,
        desc: _s(j['desc']),
      );
}

class CheckItem {
  final String id;
  final String name;
  final String status; // pass | warn | fail | info
  final String text;
  final String hint;

  const CheckItem({
    required this.id,
    required this.name,
    required this.status,
    required this.text,
    required this.hint,
  });

  factory CheckItem.fromJson(Map<String, dynamic> j) => CheckItem(
        id: _s(j['id']),
        name: _s(j['name']),
        status: _s(j['status']),
        text: _s(j['text']),
        hint: _s(j['hint']),
      );
}

class CheckResult {
  final bool ok;
  final String ver;
  final String expect;
  final int pass;
  final int warn;
  final int fail;
  final int info;
  final List<CheckItem> items;

  const CheckResult({
    required this.ok,
    required this.ver,
    required this.expect,
    required this.pass,
    required this.warn,
    required this.fail,
    required this.info,
    required this.items,
  });

  factory CheckResult.fromJson(Map<String, dynamic> j) {
    final raw = (j['items'] as List?) ?? const <Object?>[];
    final items = raw
        .whereType<Map>()
        .map((e) => CheckItem.fromJson(e.cast<String, dynamic>()))
        .toList(growable: false);
    return CheckResult(
      ok: j['ok'] == true,
      ver: _s(j['ver']),
      expect: _s(j['expect']),
      pass: _i(j['pass']) ?? 0,
      warn: _i(j['warn']) ?? 0,
      fail: _i(j['fail']) ?? 0,
      info: _i(j['info']) ?? 0,
      items: items,
    );
  }
}

/// 网络模式切换结果（router on/off --json，0.10.0+）。
/// 旧组件（0.8.5）不认 --json，只回文本：switched=true、newLanIp 从文本里的 `http://<ip>/` 兜底解析。
class RouterSwitchResult {
  final bool ok;
  final bool switched;

  /// 未切换原因（如 unsupported-switch）；成功切换时为空。
  final String reason;

  /// 当前网络结构（swconfig / dsa / none）。
  final String switchStyle;

  /// 切换后的新 LAN 地址（拿不到为空串）。
  final String newLanIp;

  /// 原始输出文本（旧组件兜底/提示用）。
  final String message;

  const RouterSwitchResult({
    required this.ok,
    required this.switched,
    this.reason = '',
    this.switchStyle = '',
    this.newLanIp = '',
    this.message = '',
  });

  factory RouterSwitchResult.fromJson(Map<String, dynamic> j) => RouterSwitchResult(
        ok: j['ok'] != false,
        switched: j['switched'] == true,
        reason: _s(j['reason']),
        switchStyle: _s(j['switch']),
        newLanIp: _s(j['new_lan_ip']),
        message: '',
      );
}

/// 伪装模块注册表（camo modules --json）：桌面端按清单动态渲染分项。
class CamoModule {
  final String id;
  final String name;
  final bool implemented;
  final String desc;

  /// 运行状态（0.10.0+：on / off）；旧组件无该字段为空串，此时退回 camo status 文本判定。
  final String state;

  const CamoModule({
    required this.id,
    required this.name,
    required this.implemented,
    required this.desc,
    this.state = '',
  });

  bool get on => state == 'on';

  factory CamoModule.fromJson(Map<String, dynamic> j) => CamoModule(
        id: _s(j['id']),
        name: _s(j['name']),
        implemented: j['implemented'] == true,
        desc: _s(j['desc']),
        state: _s(j['state']),
      );
}

/// 校园网门户检测结果（srun detect --json）。
class SrunDetect {
  final String mode;
  final String iface;
  final String ip;
  final int? code;
  final bool direct;
  final String portalUrl;
  final String portalHost;
  final String message;

  const SrunDetect({
    required this.mode,
    required this.iface,
    required this.ip,
    required this.code,
    required this.direct,
    required this.portalUrl,
    required this.portalHost,
    required this.message,
  });
}

class SrunCheck {
  final Map<String, String> map;
  final String text;
  const SrunCheck(this.map, this.text);
  static const empty = SrunCheck(<String, String>{}, '');

  String get config => map['config'] ?? 'missing';
  bool get configOk => config == 'ok';
  String get domain => map['domain'] ?? '';
  String get username => map['username'] ?? '';
  String get usertype => map['usertype'] ?? '';
  String get mode => map['mode'] ?? '';
  String get iface => map['iface'] ?? '';
  String get auto => map['auto'] ?? 'off';
  String get watch => map['watch'] ?? 'off';
  String get srunOk => map['srun_ok'] ?? 'no';
  bool get installed => srunOk == 'yes';
  bool get autoOn => auto == 'on';
  bool get watchRunning => watch == 'on';
}

class UpdateOutcome {
  final bool ok;
  final bool updated;
  final String reason;
  final String message;
  final Map<String, dynamic> raw;

  const UpdateOutcome({
    required this.ok,
    required this.updated,
    required this.reason,
    required this.message,
    required this.raw,
  });

  factory UpdateOutcome.fromJson(Map<String, dynamic> j) => UpdateOutcome(
        ok: j['ok'] == true,
        updated: j['updated'] == true,
        reason: _s(j['reason']),
        message: _s(j['message']),
        raw: j,
      );

  String get from => _s(raw['from']);
  String get to => _s(raw['to']);
  String get verify => _s(raw['verify']);
  String get restored => _s(raw['restored']);
  List<String> get components {
    final c = raw['components'];
    if (c is List) return c.map((e) => '$e').toList(growable: false);
    return const <String>[];
  }
}

/// 从多行文本中取出以 `prefix ` 开头的机器可读 KV 行。
String? findKvLine(String text, String prefix) {
  for (final line in text.split('\n')) {
    final t = line.trim();
    if (t == prefix || t.startsWith('$prefix ')) return t;
  }
  return null;
}

/// 解析 `k=v k2=v2` 形式的 KV 行（值里不含空格）。
Map<String, String> parseKv(String line) {
  final out = <String, String>{};
  for (final part in line.split(' ')) {
    final i = part.indexOf('=');
    if (i > 0) out[part.substring(0, i)] = part.substring(i + 1);
  }
  return out;
}

/// 语义化版本比较：0.5.0 < 0.10.0；无法解析返回 null。
int? compareVersion(String a, String b) {
  final ra = _versionParts(a);
  final rb = _versionParts(b);
  if (ra == null || rb == null) return null;
  final n = ra.length > rb.length ? ra.length : rb.length;
  for (var i = 0; i < n; i++) {
    final x = i < ra.length ? ra[i] : 0;
    final y = i < rb.length ? rb[i] : 0;
    if (x != y) return x < y ? -1 : 1;
  }
  return 0;
}

List<int>? _versionParts(String v) {
  final t = v.trim();
  if (t.isEmpty || !RegExp(r'^\d+(\.\d+)*$').hasMatch(t)) return null;
  return t.split('.').map(int.parse).toList(growable: false);
}

String formatKb(int? kb) {
  if (kb == null) return '未知';
  if (kb >= 1024 * 1024) return '${(kb / (1024 * 1024)).toStringAsFixed(2)} GB';
  if (kb >= 1024) return '${(kb / 1024).toStringAsFixed(1)} MB';
  return '$kb KB';
}
