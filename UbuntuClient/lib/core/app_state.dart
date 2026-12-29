import 'dart:async';

import 'package:flutter/foundation.dart';

import 'appearance.dart';
import 'config.dart';
import 'device_type.dart';
import 'ctl_client.dart';
import 'docker.dart';
import 'host_stats.dart';
import 'known_hosts.dart';
import 'net_probe.dart';
import 'models.dart';
import 'ssh_client.dart';
import 'wifi_scan.dart';

/// 总览页一条 SSH 采集的只读命令（分节输出，见 HostStats.parse）。
/// 只读：/proc、free、df、thermal、band.env、systemctl is-active、/sys/class/net、
/// ping 223.5.5.5、ip neigh。不改路由器任何配置。
const String hostProbeCommand = r'''
echo "##META"
hostname
. /etc/os-release 2>/dev/null; echo "OS=${PRETTY_NAME:-}"
uname -r
echo "##UPTIME"
cat /proc/uptime
cat /proc/loadavg
nproc
echo "##MEM"
LC_ALL=C free -b | sed -n '2,3p'
echo "##DISK"
LC_ALL=C df -B1 / | tail -1
echo "##TEMP"
for z in /sys/class/thermal/thermal_zone*/temp; do cat "$z" 2>/dev/null; done
echo
echo "##BAND"
cat /etc/grayrouter/band.env 2>/dev/null
echo "##UNITS"
systemctl is-active ua3f grayrouter-ctl.path grayrouter-watch.timer grayrouter-wanfail.timer grayrouter-beacon.timer grayrouter-audit.timer grayrouter-traffic.timer 2>/dev/null | tr '\n' ' '
echo
echo "##NICS"
for i in /sys/class/net/*; do n=${i##*/}; [ -e "$i/device" ] || continue; sp=$(cat "$i/speed" 2>/dev/null); car=$(cat "$i/carrier" 2>/dev/null); echo "$n|${sp:--}|${car:--}"; done
echo "##NETDEV"
cat /proc/net/dev
echo "##PING"
LC_ALL=C ping -c1 -W2 223.5.5.5 2>/dev/null | sed -n 's/.*time=\([0-9.]*\) ms.*/\1/p' | head -1
echo "##CLIENTS"
ip neigh show 2>/dev/null | awk '$1 ~ /^192\.168\./ && $NF ~ /^(REACHABLE|DELAY|PROBE)$/ {print $1}' | sort -u | wc -l
''';

/// 无线页一条 SSH 只读探针（分节输出，见 WirelessInfo.parse）：
/// `band.env` / `iw dev <if> info` / `iw dev <if> station dump` / `iw reg get` / `guard status`。
const String wirelessProbeCommand = r'''
echo "##BAND"
cat /etc/grayrouter/band.env 2>/dev/null
echo "##WIFI"
for d in /sys/class/net/*; do n=${d##*/}; [ -d "$d/wireless" ] || continue; echo "IF=$n"; iw dev "$n" info 2>/dev/null; done
echo "##STA"
for d in /sys/class/net/*; do n=${d##*/}; [ -d "$d/wireless" ] || continue; echo "IF=$n"; iw dev "$n" station dump 2>/dev/null; done
echo "##REG"
iw reg get 2>/dev/null | head -3
echo "##GUARD"
/usr/local/bin/grayrouter-guard.sh status 2>/dev/null
''';

/// 系统页 SSH 只读探针：脚本版本（可能没有）+ ctl 脚本里是否有某些命令（旧机缺）。
const String systemProbeCommand = r'''
echo "##VERSION"
cat /var/lib/grayrouter/VERSION 2>/dev/null
echo "##CAPS"
CTL=/usr/local/bin/grayrouter-ctl.sh
for c in script-update script-rollback scriptpack-version-set panic prefer checkip preview restore-scripts wifi-scan; do grep -qE "^  $c[)]" "$CTL" 2>/dev/null && echo "$c=1" || echo "$c=0"; done
''';

/// 实时速率跟踪：每 2 秒采一次 /proc/net/dev（取 WAN 口 rx=下载 / tx=上传）。
class SpeedTracker {
  static const int capacity = 60;

  final List<double> up = <double>[];
  final List<double> down = <double>[];
  int upRev = 0;
  int downRev = 0;
  double upTotal = 0;
  double downTotal = 0;
  double upPeak = 0;
  double downPeak = 0;

  Map<String, NetDevCounters>? _prev;
  DateTime? _at;

  bool get hasBaseline => _at != null;

  /// 重新开始计时（保留已画曲线 / 累计 / 峰值，只重置差分基线）。
  void rebase() {
    _prev = null;
    _at = null;
  }

  void reset() {
    up.clear();
    down.clear();
    upRev = 0;
    downRev = 0;
    upTotal = 0;
    downTotal = 0;
    upPeak = 0;
    downPeak = 0;
    _prev = null;
    _at = null;
  }

  /// 返回 true 表示新增了一个采样点（可刷新界面）。第一次调用只记基线。
  bool add(
    Map<String, NetDevCounters> snap,
    DateTime now, {
    String? wanIf,
    Set<String>? physical,
  }) {
    final prev = _prev;
    final at = _at;
    if (prev == null || at == null) {
      _prev = snap;
      _at = now;
      return false;
    }
    final dtMs = now.difference(at).inMilliseconds;
    if (dtMs <= 0) return false;
    final dt = dtMs / 1000.0;

    double rx = 0, tx = 0;
    final wan = wanIf ?? '';
    if (wan.isNotEmpty && snap.containsKey(wan) && prev.containsKey(wan)) {
      // 路由器视角：WAN 口 rx = 下载（进内网），tx = 上传（出外网）
      rx = _delta(prev[wan]!.rx, snap[wan]!.rx);
      tx = _delta(prev[wan]!.tx, snap[wan]!.tx);
    } else {
      for (final e in snap.entries) {
        if (!_counted(e.key, physical)) continue;
        final a = prev[e.key];
        if (a == null) continue;
        rx += _delta(a.rx, e.value.rx);
        tx += _delta(a.tx, e.value.tx);
      }
    }
    _prev = snap;
    _at = now;

    final downRate = rx / dt;
    final upRate = tx / dt;
    down.add(downRate);
    up.add(upRate);
    if (down.length > capacity) down.removeAt(0);
    if (up.length > capacity) up.removeAt(0);
    downRev++;
    upRev++;
    downTotal += rx;
    upTotal += tx;
    if (downRate > downPeak) downPeak = downRate;
    if (upRate > upPeak) upPeak = upRate;
    return true;
  }

  static double _delta(int a, int b) {
    final d = b - a;
    return d < 0 ? 0 : d.toDouble();
  }

  static final RegExp _virtual = RegExp(
    r'^(lo$|docker|veth|br-|virbr|ifb|tun|tap|wg|tailscale|zt)',
  );

  static bool _counted(String name, Set<String>? physical) {
    if (name == 'lo') return false;
    if (physical != null && physical.isNotEmpty) return physical.contains(name);
    return !_virtual.hasMatch(name);
  }
}

/// 全应用状态（轻量 ChangeNotifier）：连接配置、SSH/ctl 客户端、总览数据。
/// 采样闸门（纯函数，可单测）：总览页挂载 && 窗口未隐藏 && 已连接 才采样。
bool samplingGate({required bool pageMounted, required bool windowHidden, required bool connected}) =>
    pageMounted && !windowHidden && connected;

class AppState extends ChangeNotifier {
  AppConfig config;
  final SshClient ssh = SshClient();
  late final CtlClient ctl = CtlClient(ssh);

  bool connecting = false;
  bool connected = false;
  bool busy = false;
  String lastError = '';

  /// SSH 主机指纹待确认（首次连接 / 与记录不一致）——连接页显示提示条。
  SshHostKeyIssue? hostKeyPrompt;

  // 连接探测（自动发现·轻量）：本机网络 + 候选（上次地址 / 已信任主机 / 默认网关 / ARP 邻居 / mDNS）。
  LocalNet? localNet;
  List<NetCandidate> candidates = const [];
  bool discoveryBusy = false;
  String discoveryNote = '';

  // 局域网扫描（P2）：只在用户点「扫描局域网」时跑（TCP 22 + banner，不登录；只扫本机私网 /24）。
  bool scanning = false;
  int scanDone = 0;
  int scanTotal = 0;
  String scanNote = '';
  bool _scanCancelled = false;
  bool _discoveryRan = false;

  /// 本次运行里是否已经跑过轻量发现（autoConnect 失败后的兜底不重复跑）。
  bool get discoveryRan => _discoveryRan;

  // 设备类型识别（认证后 /etc/os-release 权威判定）+「只连 Ubuntu」门禁。
  DeviceReport? device;
  DeviceGate? deviceGate;
  // 一次性放行：只对 'host:port' 这个目标生效（换目标自动失效；disconnect / dismiss 复位）。
  String _allowNonUbuntuFor = '';

  /// 当前目标是否被手动放行（非 Ubuntu）。
  bool get allowNonUbuntu => _allowNonUbuntuFor.isNotEmpty && _allowNonUbuntuFor == _targetKey;

  String get _targetKey => '${config.host.trim()}:${config.port}';

  // F1（B10）：静默刷新撞上 busy 时记下页面 key，busy 收口后自动重放一次。
  final Set<String> _deferredRefresh = {};

  String hostname = '';
  String osName = '';
  RolesInfo? roles;
  WanfailInfo? wanfail;
  HostStats? stats;
  DateTime? lastSync;

  // 设备页数据（dev-list / dhcp-leases / lease-list）。
  List<DeviceInfo> devices = const [];
  List<DhcpLease> dhcpLeases = const [];
  List<StaticLease> staticLeases = const [];
  DateTime? devicesSync;

  /// 设备统计唯一口径（总览 / 设备页共用，数据来源 dev-list）。
  int get onlineDeviceCount => devices.where((d) => d.online).length;
  int get blockedDeviceCount => devices.where((d) => d.blocked).length;

  // 无线页数据（无线探针）。
  WirelessInfo? wireless;
  DateTime? wirelessSync;

  // 周边 Wi-Fi 扫描（只读 ctl wifi-scan，脚本包 1.57.0+；5 分钟缓存，旧结果淡化保留）。
  // 注意：rtw88 等单接口网卡上，脚本扫描时会短暂停 AP（约 3–8 秒，自动恢复；有线不受影响），
  // 返回 source=iw-managed；能直接 AP 扫描的网卡 source=iw（不中断）。
  WifiScanSnapshot? wifiScan;
  DateTime? wifiScanAt;
  bool wifiScanning = false;
  bool wifiScanUnsupported = false; // 旧脚本包：ctl 还不认识 wifi-scan
  String wifiScanError = '';
  int _wifiScanSeq = 0;

  // 系统页数据（快照 / 备份 / 脚本版本 / ctl 能力）。
  String scriptVersion = '';
  Map<String, bool> ctlCaps = const {};
  bool _capsProbed = false;
  List<SysSnapshot> snapshots = const [];
  List<ConfigBackup> backups = const [];
  DateTime? systemSync;

  // 组件页数据（ctl comp-list / comp-detail）。
  List<ComponentInfo> components = const [];
  CompTxn? compTxn;
  bool componentsLoaded = false;
  bool componentsUnsupported = false; // 旧脚本包：ctl 还不认识 comp-list
  DateTime? componentsSync;

  // 时间校准（ctl time-status，HTTP Date）。
  TimeStatus? timeStatus;

  // 日志与诊断（只读：ctl log-sources / log-tail / diag）。
  List<LogSource> logSources = const [];
  bool logsUnsupported = false; // 旧脚本包：没有 log-sources/diag

  // Docker 管理（只读 overview/logs 走 ctl；写操作走 ctl 白名单；pull 走 SSH 直连）。
  DockerOverview? dockerOverview;
  bool dockerLoaded = false;
  bool dockerLoading = false;
  bool dockerUnsupported = false;
  DateTime? dockerSync;
  String dockerError = '';
  bool dockerPullBusy = false;
  String dockerPullImage = '';
  int _dockerSeq = 0;

  // 流量历史（只读 ctl traffic-report；只在打开「流量趋势」面板时拉，不进轮询）。
  TrafficReport? trafficReport;
  int trafficRangeDays = 30;
  bool trafficLoading = false;
  String trafficError = '';
  int _trafficSeq = 0;

  /// 客户端本地总开关（不写路由器）：开 = 总览每 15 秒状态刷新 + 每 2 秒采实时速率。
  bool autoRefresh = true;

  static const Duration autoRefreshInterval = Duration(seconds: 15);
  static const Duration speedSampleInterval = Duration(seconds: 2);
  static const Duration wifiScanTtl = Duration(minutes: 5);

  final SpeedTracker speed = SpeedTracker();

  Timer? _speedTimer;
  Timer? _autoTimer;
  bool _speedBusy = false;
  bool _autoBusy = false;
  bool _samplingWanted = false; // 总览页挂载中（startSampling / stopSampling 维护）
  bool _windowHidden = false; // 窗口最小化 / 隐藏（Shell 的 WindowListener + 生命周期回调维护）

  /// 采样定时器是否在跑（联调钩子 / 测试观察用）。
  bool get samplingActive => _speedTimer != null;

  /// 窗口当前是否被当作「隐藏」（最小化，或生命周期 hidden / paused）。
  bool get windowHidden => _windowHidden;

  bool _disposed = false;
  final _messages = StreamController<String>.broadcast();
  Stream<String> get messages => _messages.stream;

  AppState(this.config);

  static Future<AppState> create() async => AppState(AppConfig.load());

  /// 当前外观模式（来自 config.json，缺省深色）。
  GrThemeMode get themeMode => grThemeModeFromStorage(config.themeMode);

  /// 当前主题预设（来自 config.json，缺省深海蓝）。
  GrThemePreset get themePreset => grThemePresetFromStorage(config.themePreset);

  /// 切换并落盘主题外观（深色 / 浅色 / 跟随系统）。纯客户端偏好，不触发任何网络采样。
  void setThemeMode(GrThemeMode mode) {
    if (themeMode == mode) return;
    config.themeMode = mode.storageKey;
    config.save();
    _notify();
  }

  /// 切换并落盘主题预设（6 套内置主题）。纯客户端偏好，不触发任何网络采样。
  void setThemePreset(GrThemePreset preset) {
    if (themePreset == preset) return;
    config.themePreset = preset.storageKey;
    config.save();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void toast(String text) {
    if (!_disposed) _messages.add(text);
  }

  // ---------- 派生数据（只含物理网卡） ----------

  /// 物理网卡名集合（来自 `/sys/class/net/<n>/device`；采不到时为空）。
  Set<String> get physicalNames => stats?.nicHw.keys.toSet() ?? const <String>{};

  /// 只保留物理网卡的 roles-get 网口列表（排除 docker0 / veth / br- / ifb-gray 等）。
  List<IfInfo> get physicalIfaces {
    final all = roles?.ifaces ?? const <IfInfo>[];
    final names = physicalNames;
    if (names.isEmpty) {
      return all.where((e) => !_looksVirtual(e.name)).toList();
    }
    return all.where((e) => names.contains(e.name)).toList();
  }

  static final RegExp _virtualName = RegExp(
    r'^(lo$|docker|veth|br-|virbr|ifb|tun|tap|wg|tailscale|zt)',
  );

  static bool _looksVirtual(String name) => _virtualName.hasMatch(name);

  /// roles-get 里 name 对应的网口。
  IfInfo? iface(String name) {
    for (final e in roles?.ifaces ?? const <IfInfo>[]) {
      if (e.name == name) return e;
    }
    return null;
  }

  // ---------- 连接 ----------

  /// 连接 + 只读自检（hostname / os-release / 主机数据）+ 拉总览。
  Future<bool> connect({bool silent = false}) async {
    if (connecting) return false;
    connecting = true;
    lastError = '';
    hostKeyPrompt = null;
    deviceGate = null;
    _notify();
    try {
      final host = config.host.trim();
      final port = config.port;
      final allowed = _allowNonUbuntuFor.isNotEmpty && _allowNonUbuntuFor == '$host:$port';
      if (_allowNonUbuntuFor.isNotEmpty && !allowed) _allowNonUbuntuFor = ''; // 换了目标 → 放行失效

      // L1 连接前：banner 预检（只读、不认证）。明显不是 Ubuntu → 不发起 SSH，不发任何凭据。
      // 配置不完整（空主机 / 非法端口 / 空用户名）时不做预检，交给 ssh.connect 报原来的配置错误。
      final validConfig = host.isNotEmpty && port > 0 && port <= 65535 && config.user.trim().isNotEmpty;
      if (!allowed && validConfig) {
        final pr = await probeHost(host, port);
        final bk = classifyBanner(pr.banner);
        if (pr.ok && bannerBlocksConnect(bk)) {
          deviceGate = DeviceGate.fromBanner(host: host, port: port, banner: pr.banner, kind: bk);
          return false; // finally: connecting=false + _notify
        }
      }

      await ssh.connect(
        host: config.host,
        port: config.port,
        user: config.user,
        keyPath: config.keyPath,
        password: config.password,
      );

      // L2 认证后：/etc/os-release + GrayRouter VERSION 权威判定。不是 Ubuntu → 断开 + 门禁。
      final dev = parseDeviceProbe((await ssh.run(deviceProbeCommand, timeout: const Duration(seconds: 15))).out);
      device = dev;
      if (!allowed && !dev.isUbuntu) {
        await ssh.close();
        deviceGate = DeviceGate.fromReport(host: host, port: port, report: dev);
        return false;
      }

      connected = true;
      config.save();
      speed.reset();
      _wifiScanSeq++;
      wifiScan = null;
      wifiScanAt = null;
      wifiScanning = false;
      wifiScanUnsupported = false;
      wifiScanError = '';
      connecting = false;
      _notify();
      await refreshOverview(quiet: true);
      if (connected) unawaited(refreshSystem(quiet: true)); // 连上后顺手拉一次 caps（脚本版本/能力）
      if (connected) startSampling();
      return connected;
    } on SshException catch (e) {
      lastError = e.message;
      connected = false;
      if (e.kind == 'hostkey-new' && ssh.hostKeyIssue != null && !ssh.hostKeyIssue!.changed) {
        hostKeyPrompt = ssh.hostKeyIssue; // 首见：等用户在连接页点「信任并继续」
      } else {
        hostKeyPrompt = null;
        if (!silent) toast('连接失败：${e.message}');
      }
      return false;
    } catch (e) {
      lastError = '$e';
      connected = false;
      return false;
    } finally {
      connecting = false;
      _notify();
    }
  }

  /// 用户确认信任首次见到的指纹 → 写 known_hosts.json 并重连。
  Future<bool> trustHostKeyAndConnect() async {
    final p = hostKeyPrompt;
    if (p == null) return false;
    KnownHosts.trust(p.host, p.port, p.type, p.fingerprint);
    hostKeyPrompt = null;
    return connect();
  }

  void dismissHostKeyPrompt() {
    hostKeyPrompt = null;
    _notify();
  }

  /// 门禁卡片「仍然连接（不推荐）」：仅对当前 host:port 放行，重试连接。
  Future<void> approveDeviceGateAndConnect() async {
    _allowNonUbuntuFor = _targetKey;
    deviceGate = null;
    _notify();
    await connect(silent: true);
  }

  /// 门禁卡片「取消 / 知道了」：关闭卡片并复位放行。
  void dismissDeviceGate() {
    deviceGate = null;
    _allowNonUbuntuFor = '';
    _notify();
  }

  Future<void> disconnect() async {
    _cancelTimers();
    await ssh.close();
    connected = false;
    roles = null;
    wanfail = null;
    stats = null;
    hostname = '';
    osName = '';
    lastSync = null;
    devices = const [];
    dhcpLeases = const [];
    staticLeases = const [];
    devicesSync = null;
    wireless = null;
    wirelessSync = null;
    _wifiScanSeq++;
    wifiScan = null;
    wifiScanAt = null;
    wifiScanning = false;
    wifiScanUnsupported = false;
    wifiScanError = '';
    scriptVersion = '';
    ctlCaps = const {};
    _capsProbed = false;
    snapshots = const [];
    backups = const [];
    systemSync = null;
    components = const [];
    compTxn = null;
    componentsLoaded = false;
    componentsUnsupported = false;
    componentsSync = null;
    timeStatus = null;
    logSources = const [];
    logsUnsupported = false;
    _dockerSeq++;
    dockerOverview = null;
    dockerLoaded = false;
    dockerLoading = false;
    dockerUnsupported = false;
    dockerSync = null;
    dockerError = '';
    dockerPullBusy = false;
    dockerPullImage = '';
    trafficReport = null;
    trafficRangeDays = 30;
    trafficLoading = false;
    trafficError = '';
    _trafficSeq++;
    hostKeyPrompt = null;
    device = null;
    deviceGate = null;
    _allowNonUbuntuFor = '';
    speed.reset();
    _notify();
  }

  void _runDeferred() {
    if (_deferredRefresh.isEmpty || busy || connecting || !connected) return;
    final pages = _deferredRefresh.toList();
    _deferredRefresh.clear();
    unawaited(_replayDeferred(pages));
  }

  Future<void> _replayDeferred(List<String> pages) async {
    for (final pg in pages) {
      if (!connected) break;
      switch (pg) {
        case 'overview':
          await refreshOverview(quiet: true);
        case 'devices':
          await refreshDevices(quiet: true);
        case 'wireless':
          await refreshWireless(quiet: true);
        case 'system':
          await refreshSystem(quiet: true);
        case 'components':
          await refreshComponents(quiet: true);
        case 'docker':
          await refreshDocker(quiet: true);
      }
    }
  }

  // ---------- 连接探测（自动发现·轻量） ----------

  /// 轻量发现：读本机网络 → 候选（上次地址 / known_hosts / 默认网关 / ARP 邻居 / mDNS）→ 逐个 TCP 22 + banner。
  /// 只读：不扫网段、不登录、不试密码。
  Future<void> runLightDiscovery() async {
    if (discoveryBusy || connected) return;
    discoveryBusy = true;
    discoveryNote = '';
    _discoveryRan = true;
    _notify();
    try {
      final net = await readLocalNetwork();
      localNet = net;
      final seeds = <CandidateSeed>[];
      final defaultPort = config.port;
      final h = config.host.trim();
      if (h.isNotEmpty) seeds.add(CandidateSeed(host: h, port: defaultPort, source: CandidateSource.history));
      for (final k in KnownHosts.keys()) {
        final i = k.lastIndexOf(':');
        if (i <= 0) continue;
        final hh = k.substring(0, i).trim();
        final pp = int.tryParse(k.substring(i + 1)) ?? defaultPort;
        if (hh.isNotEmpty && pp > 0) seeds.add(CandidateSeed(host: hh, port: pp, source: CandidateSource.known));
      }
      if (net.gateway != null && net.gateway!.isNotEmpty) {
        seeds.add(CandidateSeed(host: net.gateway!, port: defaultPort, source: CandidateSource.gateway));
      }
      for (final a in await readArpHosts()) {
        seeds.add(CandidateSeed(host: a, port: defaultPort, source: CandidateSource.arp));
      }
      // mDNS（P2）：自带超时、失败静默；收不到就只是少一个来源。
      for (final md in await mdnsSeeds()) {
        seeds.add(md);
      }
      final merged = mergeCandidateSeeds(seeds);
      final out = <NetCandidate>[];
      const batch = 8;
      for (var i = 0; i < merged.length; i += batch) {
        final chunk = merged.sublist(i, i + batch > merged.length ? merged.length : i + batch);
        final probes = await Future.wait(chunk.map((c) => probeHost(c.host, c.port)));
        for (var j = 0; j < chunk.length; j++) {
          final c = chunk[j];
          out.add(NetCandidate(seed: c, probe: probes[j], known: KnownHosts.lookup(c.host, c.port) != null));
        }
      }
      candidates = out;
      if (!net.hasLan) discoveryNote = '未发现局域网连接（检查网线 / Wi-Fi 是否连上软路由）';
    } catch (e) {
      discoveryNote = '探测失败：$e';
    } finally {
      discoveryBusy = false;
      _notify();
    }
  }

  /// 局域网扫描（用户点按钮才跑）：本机地址 + 掩码枚举网段（前缀 < 24 收敛到 /24）→
  /// 并发 24 / 单主机 500ms 的 TCP 22 + banner（不登录）→ 并入候选（来源「局域网扫描」）。
  Future<void> scanLan() async {
    if (scanning || connected) return;
    scanning = true;
    _scanCancelled = false;
    scanDone = 0;
    scanTotal = 0;
    scanNote = '';
    _notify();
    try {
      final net = localNet ?? await readLocalNetwork();
      localNet = net;
      final ip = pickScanAddress(net.addresses, gateway: net.gateway);
      if (ip == null) {
        scanNote = '没有可扫描的局域网地址（先连上软路由的 LAN / Wi-Fi）';
        return;
      }
      final prefix = await readPrefixLength(ip);
      final hosts = subnetHosts(ip, prefix: prefix, excludeIp: ip);
      scanTotal = hosts.length;
      scanDone = 0;
      _notify();
      final found = await scanSubnet(
        hosts: hosts,
        port: config.port,
        concurrency: 24,
        timeout: const Duration(milliseconds: 500),
        onProgress: (d, t) {
          scanDone = d;
          if (d == t || d % 8 == 0) _notify();
        },
        isCancelled: () => _scanCancelled,
      );
      final byKey = <String, NetCandidate>{
        for (final c in candidates) '${c.host}:${c.port}': c,
      };
      var added = 0;
      for (final r in found) {
        final key = '${r.host}:${r.port}';
        final cur = byKey[key];
        if (cur == null) {
          byKey[key] = NetCandidate(
            seed: CandidateSeed(host: r.host, port: r.port, source: CandidateSource.scan),
            probe: r,
            known: KnownHosts.lookup(r.host, r.port) != null,
          );
          added++;
        } else if (!cur.probe.ok) {
          // 之前探测失败的（例如网关候选超时），用这次扫到的结果补上；来源仍保留更高优先级的那个。
          byKey[key] = NetCandidate(seed: cur.seed, probe: r, known: cur.known);
        }
      }
      final order = mergeCandidateSeeds(byKey.values.map((c) => c.seed));
      candidates = [for (final s in order) byKey['${s.host}:${s.port}']!];
      if (_scanCancelled) {
        scanNote = '已取消（已扫 $scanDone/$scanTotal，发现 ${found.length} 台）';
      } else if (found.isEmpty) {
        scanNote = '扫描完成（$scanTotal 个地址）：没有发现开放 SSH 的主机';
      } else {
        scanNote = '扫描完成：发现 ${found.length} 台，新增 $added 个候选';
      }
    } catch (e) {
      scanNote = '扫描失败：$e';
    } finally {
      scanning = false;
      _notify();
    }
  }

  /// 取消局域网扫描（正在进行的探测会在当前主机完成后停下）。
  void cancelScan() {
    if (scanning) _scanCancelled = true;
  }

  // ---------- 总览刷新 ----------

  /// 总览刷新：ctl 只读命令（roles-get / wanfail-get）+ 一次 SSH 采集。
  /// [quiet] = true 时不动 busy（自动刷新/连接后首次采集用）。
  Future<void> refreshOverview({bool quiet = false}) async {
    if (!connected) return;
    if (busy || connecting) {
      if (quiet) _deferredRefresh.add('overview');
      return;
    }
    if (!quiet) {
      busy = true;
      _notify();
    }
    try {
      final r = await ctl.invoke('roles-get');
      if (r.ok) {
        final parsed = RolesInfo.parse(r.msg);
        if (parsed.wanIf.isNotEmpty || parsed.ifaces.isNotEmpty) roles = parsed;
      }
      final w = await ctl.invoke('wanfail-get');
      if (w.ok) wanfail = WanfailInfo.parse(w.msg);
      await _loadDevList();
      final h = await ssh.run(hostProbeCommand, timeout: const Duration(seconds: 25));
      if (h.ok && h.out.contains('##META')) {
        final st = HostStats.parse(h.out);
        stats = st;
        hostname = st.hostname;
        osName = st.osName;
      }
      lastSync = DateTime.now();
      lastError = '';
    } on SshException catch (e) {
      lastError = e.message;
      if (!ssh.connected) {
        _lost(e.message);
      } else if (!quiet) {
        toast('刷新失败：${e.message}');
      }
    } catch (e) {
      lastError = '$e';
      if (!quiet) toast('刷新失败：$e');
    } finally {
      if (!quiet) busy = false;
      _notify();
      _runDeferred();
    }
  }

  // ---------- 设备页刷新 ----------

  /// 只读取 dev-list 并更新设备快照（总览与设备页共用）；成功解析才刷新 devicesSync。
  Future<bool> _loadDevList() async {
    final r = await ctl.invoke('dev-list');
    if (!r.ok) return false;
    final parsed = DeviceInfo.parseList(r.msg);
    if (parsed == null) return false;
    devices = parsed;
    devicesSync = DateTime.now();
    return true;
  }

  /// 设备页刷新：ctl 只读命令 dev-list（JSON）+ dhcp-leases + lease-list。
  /// [quiet] = true 时不动 busy（页面首次进入/操作后静默拉取用）。
  Future<void> refreshDevices({bool quiet = false}) async {
    if (!connected) return;
    if (busy || connecting) {
      if (quiet) _deferredRefresh.add('devices');
      return;
    }
    if (!quiet) {
      busy = true;
      _notify();
    }
    try {
      await _loadDevList();
      final l = await ctl.invoke('dhcp-leases');
      if (l.ok) dhcpLeases = DhcpLease.parseList(l.msg);
      final s = await ctl.invoke('lease-list');
      if (s.ok) staticLeases = StaticLease.parseList(s.msg);
      lastError = '';
    } on SshException catch (e) {
      lastError = e.message;
      if (!ssh.connected) {
        _lost(e.message);
      } else if (!quiet) {
        toast('刷新设备失败：${e.message}');
      }
    } catch (e) {
      lastError = '$e';
      if (!quiet) toast('刷新设备失败：$e');
    } finally {
      if (!quiet) busy = false;
      _notify();
      _runDeferred();
    }
  }

  // ---------- 无线页 ----------

  /// 无线页刷新：SSH 只读探针（iw info / station dump / reg / guard status / band.env）。
  Future<void> refreshWireless({bool quiet = false}) async {
    if (!connected) return;
    if (busy || connecting) {
      if (quiet) _deferredRefresh.add('wireless');
      return;
    }
    if (!quiet) {
      busy = true;
      _notify();
    }
    try {
      final r = await ssh.run(wirelessProbeCommand, timeout: const Duration(seconds: 20));
      if (r.ok && r.out.contains('##WIFI')) {
        final w = WirelessInfo.parse(r.out);
        if (w != null) wireless = w;
      }
      wirelessSync = DateTime.now();
      lastError = '';
    } on SshException catch (e) {
      lastError = e.message;
      if (!ssh.connected) {
        _lost(e.message);
      } else if (!quiet) {
        toast('刷新无线失败：${e.message}');
      }
    } catch (e) {
      lastError = '$e';
      if (!quiet) toast('刷新无线失败：$e');
    } finally {
      if (!quiet) busy = false;
      _notify();
      _runDeferred();
    }
  }

  /// 只读扫描周边 Wi-Fi：ctl `wifi-scan`（脚本包 1.57.0+；正常 3–12 秒，脚本最坏路径约 25 秒内）。
  /// 5 分钟缓存（单接口网卡扫描会短暂停 AP，自动入口要省着触发）；非 force 命中缓存直接返回；
  /// 扫描中/忙/正在连接时跳过；失败保留旧快照。
  Future<void> scanWifi({bool force = false}) async {
    if (!connected || connecting || wifiScanning || wifiScanUnsupported) return;
    if (busy) return;
    final at = wifiScanAt;
    if (!force && wifiScan != null && at != null && DateTime.now().difference(at) < wifiScanTtl) return;
    wifiScanning = true;
    wifiScanError = '';
    _notify();
    final seq = ++_wifiScanSeq;
    try {
      final r = await ctl.invoke('wifi-scan', timeout: const Duration(seconds: 35));
      if (seq != _wifiScanSeq || !connected) return;
      if (r.state == 'unknown') {
        wifiScanUnsupported = true;
        wifiScanError = '';
        return;
      }
      final parsed = WifiScanResult.parse(r.msg);
      if (r.ok && parsed != null && parsed.ok) {
        wifiScan = WifiScanSnapshot.merge(fresh: parsed, previous: wifiScan);
        wifiScanAt = DateTime.now();
        wifiScanUnsupported = false;
        wifiScanError = '';
      } else {
        final fallback = r.ok
            ? '扫描结果为空'
            : (r.msg.trim().isEmpty ? '扫描失败（退出码 ${r.exit}）' : r.msg.trim().split('\n').first);
        wifiScanError = (parsed != null && parsed.message.isNotEmpty)
            ? parsed.message
            : (parsed != null && parsed.error.isNotEmpty ? parsed.error : fallback);
      }
    } on SshException catch (e) {
      if (seq != _wifiScanSeq) return;
      if (!ssh.connected) {
        _lost(e.message);
      } else {
        wifiScanError = e.message;
      }
    } catch (e) {
      if (seq != _wifiScanSeq) return;
      wifiScanError = '$e';
    } finally {
      if (seq == _wifiScanSeq) {
        wifiScanning = false;
        _notify();
      }
    }
  }

  /// 切换无线频段/信道：ctl `wifi-5g <ch>` / `wifi-2g <ch>`。
  /// ctl 会先布 120 秒「变更守卫」再跑 set-band.sh（约 30 秒）；成功后必须 120 秒内
  /// 回 `guard-ok` 确认保留，否则守卫自动回滚。返回第一次（切换）的结果。
  Future<CtlResult?> switchBand({required String band, required int channel}) async {
    final cmd = band == 'a' ? 'wifi-5g' : 'wifi-2g';
    final r = await invoke('$cmd $channel', timeout: const Duration(seconds: 90));
    if (r == null) return null;
    if (r.ok) {
      await invoke('guard-ok');
      _wifiScanSeq++;
      wifiScanning = false;
      wifiScan = null;
      wifiScanAt = null;
      wifiScanError = '';
      await refreshOverview(quiet: true);
      await refreshWireless(quiet: true);
    }
    return r;
  }

  // ---------- 系统页 ----------

  /// 系统页刷新：ctl snapshot-list + backup-list，SSH 探针（VERSION + ctl 能力）。
  Future<void> refreshSystem({bool quiet = false}) async {
    if (!connected) return;
    if (busy || connecting) {
      if (quiet) _deferredRefresh.add('system');
      return;
    }
    if (!quiet) {
      busy = true;
      _notify();
    }
    try {
      final ls = await ctl.invoke('snapshot-list');
      if (ls.ok) snapshots = SysSnapshot.parseList(ls.msg);
      final lb = await ctl.invoke('backup-list');
      if (lb.ok) backups = ConfigBackup.parseList(lb.msg);
      final tm = await ctl.invoke('time-status');
      if (tm.ok) timeStatus = TimeStatus.parse(tm.msg);
      final lgs = await ctl.invoke('log-sources');
      if (lgs.ok) {
        logSources = LogSource.parseSources(lgs.msg);
        logsUnsupported = false;
      } else if (lgs.state == 'unknown') {
        logsUnsupported = true;
      }
      // 首选 ctl caps（1.53.3+ 统一能力发现）；旧脚本包（unknown）回退 SSH grep 探针。
      var gotCaps = false;
      final cp = await ctl.invoke('caps');
      if (cp.ok) {
        _capsProbed = true;
        gotCaps = _applyCtlCaps(cp.msg);
      }
      if (!gotCaps) {
        final pr = await ssh.run(systemProbeCommand, timeout: const Duration(seconds: 15));
        if (pr.ok && pr.out.contains('##CAPS')) {
          final probe = SystemProbe.parse(pr.out);
          scriptVersion = probe.version;
          ctlCaps = probe.caps;
        }
      }
      systemSync = DateTime.now();
      lastError = '';
    } on SshException catch (e) {
      lastError = e.message;
      if (!ssh.connected) {
        _lost(e.message);
      } else if (!quiet) {
        toast('刷新系统页失败：${e.message}');
      }
    } catch (e) {
      lastError = '$e';
      if (!quiet) toast('刷新系统页失败：$e');
    } finally {
      if (!quiet) busy = false;
      _notify();
      _runDeferred();
    }
  }

  /// 某条 ctl 命令在当前真机上是否存在（探针没取到时按缺省 false 处理）。
  bool hasCtl(String cmd) => ctlCaps[cmd] == true;

  /// 解析 ctl caps（CAP=... / VERSION=...）并写入状态；返回是否拿到能力表。
  bool _applyCtlCaps(String msg) {
    final caps = <String, bool>{};
    var ver = '';
    for (final line in msg.split('\n')) {
      final t = line.trim();
      if (t.startsWith('CAP=')) caps[t.substring(4).trim()] = true;
      if (t.startsWith('VERSION=')) ver = t.substring(8).trim();
    }
    if (caps.isNotEmpty) ctlCaps = caps;
    if (ver.isNotEmpty) scriptVersion = ver;
    return caps.isNotEmpty;
  }

  /// Docker 页自己探一次 ctl 能力（旧脚本包没有 caps / docker-overview → dockerUnsupported）。
  Future<bool> _ensureDockerCaps() async {
    if (hasCtl('docker-overview')) return true;
    if (_capsProbed) return false;
    _capsProbed = true;
    final cp = await ctl.invoke('caps');
    if (cp.ok) _applyCtlCaps(cp.msg);
    return hasCtl('docker-overview');
  }

  /// 重新拉日志源列表（只读）。
  Future<void> refreshLogSources() async {
    if (!connected) return;
    try {
      final r = await ctl.invoke('log-sources');
      if (r.ok) {
        logSources = LogSource.parseSources(r.msg);
        logsUnsupported = false;
      } else if (r.state == 'unknown') {
        logsUnsupported = true;
      }
      _notify();
    } catch (_) {}
  }

  /// 读某个日志源最后 200 行（只读）；失败返回 null。
  Future<String?> logTail(String id) async {
    if (!connected) return null;
    try {
      final r = await ctl.invoke('log-tail $id');
      if (r.ok) return r.msg;
      return '（读取失败：${r.msg.trim().isEmpty ? '退出码 ${r.exit}' : r.msg.trim()}）';
    } catch (_) {
      return null;
    }
  }

  /// 读近 [days] 天流量日汇总（只读 ctl `traffic-report <days>`）。
  /// 面板里可能快速切换 7/30 天：只认最后一次请求（过期响应直接丢弃）。
  Future<void> loadTrafficReport(int days) async {
    if (!connected) return;
    final seq = ++_trafficSeq;
    trafficRangeDays = days;
    trafficLoading = true;
    trafficError = '';
    _notify();
    try {
      final r = await ctl.invoke('traffic-report $days', timeout: const Duration(seconds: 20));
      if (seq != _trafficSeq) return;
      if (r.ok) {
        final parsed = TrafficReport.parse(r.msg);
        if (parsed == null) {
          trafficError = '返回内容无法解析';
        } else {
          trafficReport = parsed;
        }
      } else if (r.state == 'unknown') {
        trafficError = '当前脚本包还没有 traffic-report（需升级脚本包）';
      } else {
        final first = r.msg.trim().split('\n').first;
        trafficError = first.isEmpty ? '读取失败（退出码 ${r.exit}）' : first;
      }
    } catch (e) {
      if (seq == _trafficSeq) trafficError = '$e';
    } finally {
      if (seq == _trafficSeq) {
        trafficLoading = false;
        _notify();
      }
    }
  }

  // ---------- 组件页 ----------

  /// 组件页刷新：ctl 只读命令 `comp-list`（每组件一行 K=V|K=V）。
  /// 旧脚本包不认这条命令（state=unknown）→ componentsUnsupported=true，页面提示升级。
  Future<void> refreshComponents({bool quiet = false}) async {
    if (!connected) return;
    if (busy || connecting) {
      if (quiet) _deferredRefresh.add('components');
      return;
    }
    if (!quiet) {
      busy = true;
      _notify();
    }
    try {
      final r = await ctl.invoke('comp-list');
      if (r.ok) {
        components = ComponentInfo.parseList(r.msg);
        compTxn = CompTxn.parse(r.msg);
        componentsUnsupported = false;
        componentsLoaded = true;
        componentsSync = DateTime.now();
        lastError = '';
      } else if (r.state == 'unknown') {
        componentsUnsupported = true;
        components = const [];
        compTxn = null;
        componentsSync = DateTime.now();
      }
    } on SshException catch (e) {
      lastError = e.message;
      if (!ssh.connected) {
        _lost(e.message);
      } else if (!quiet) {
        toast('刷新组件失败：${e.message}');
      }
    } catch (e) {
      lastError = '$e';
      if (!quiet) toast('刷新组件失败：$e');
    } finally {
      if (!quiet) busy = false;
      _notify();
      _runDeferred();
    }
  }

  /// 组件动作：op = enable / disable / reinstall / remove → ctl `comp-<op> <id>`。
  /// 服务端自带兜底（快照 → 备份 → 校验 → 失败回滚），耗时可能 >30s，这里给 150s。
  Future<CtlResult?> componentAction(String id, String op) async {
    final r = await invoke('comp-$op $id', timeout: const Duration(seconds: 150));
    // core 被关闭/卸载后 ctl 通道就没了：别再去刷新（会白等 30~60 秒超时）
    if (!(id == 'core' && (op == 'disable' || op == 'remove'))) {
      await refreshComponents(quiet: true);
    }
    return r;
  }

  /// 组件细项（ctl `comp-detail <id>`，只读）：展开卡片时按需拉取。
  Future<ComponentDetail?> componentDetail(String id) async {
    if (!connected) return null;
    try {
      final r = await ctl.invoke('comp-detail $id', timeout: const Duration(seconds: 15));
      if (r.ok) return ComponentDetail.parse(r.msg);
    } catch (_) {
      // 细项拉不到不影响列表
    }
    return null;
  }

  /// 发一条 ctl 命令（页面用）。
  Future<CtlResult?> invoke(String command, {Duration timeout = const Duration(seconds: 20)}) async {
    if (!connected) {
      toast('还没连上软路由');
      return null;
    }
    busy = true;
    _notify();
    try {
      final r = await ctl.invoke(command, timeout: timeout);
      lastSync = DateTime.now();
      return r;
    } on SshException catch (e) {
      lastError = e.message;
      if (!ssh.connected) {
        _lost(e.message);
      } else {
        toast(e.message);
      }
      return null;
    } catch (e) {
      lastError = '$e';
      toast('$e');
      return null;
    } finally {
      busy = false;
      _notify();
      _runDeferred();
    }
  }

  // ---------- Docker 页 ----------

  /// Docker 页刷新：只读 ctl `docker-overview`。旧脚本包（缺 caps / docker-overview）
  /// 置 dockerUnsupported，页面提示升级；不会改动路由器任何容器。
  Future<void> refreshDocker({bool quiet = false}) async {
    if (!connected) return;
    if (busy || connecting) {
      if (quiet) _deferredRefresh.add('docker');
      return;
    }
    final seq = ++_dockerSeq;
    if (!quiet) {
      busy = true;
      dockerLoading = true;
      dockerError = '';
      _notify();
    }
    try {
      final capsOk = await _ensureDockerCaps();
      if (seq != _dockerSeq) return;
      if (!capsOk) {
        dockerUnsupported = true;
        dockerLoaded = true;
        dockerOverview = null;
        dockerError = '';
        dockerSync = DateTime.now();
        return;
      }
      final r = await ctl.invoke('docker-overview');
      if (seq != _dockerSeq) return;
      if (r.state == 'unknown') {
        dockerUnsupported = true;
        dockerLoaded = true;
        dockerOverview = null;
        dockerError = '';
        dockerSync = DateTime.now();
        return;
      }
      final rep = DockerApiResult.fromCtl(r);
      if (rep.ok) {
        dockerOverview = DockerOverview.fromData(rep.data);
        dockerUnsupported = false;
        dockerLoaded = true;
        dockerError = '';
        dockerSync = DateTime.now();
      } else {
        dockerLoaded = true;
        if (rep.code == 'E_UNSUPPORTED') {
          dockerUnsupported = true;
          dockerOverview = null;
          dockerError = '';
        } else {
          dockerError = rep.message.isNotEmpty ? rep.message : '刷新 Docker 失败（${rep.code}）';
          if (!quiet) toast('刷新 Docker 失败：$dockerError');
        }
      }
    } on SshException catch (e) {
      if (!ssh.connected) {
        _lost(e.message);
      } else if (!quiet) {
        toast('刷新 Docker 失败：${e.message}');
      }
      if (seq == _dockerSeq) {
        dockerError = e.message;
        dockerLoaded = true;
      }
    } catch (e) {
      if (seq == _dockerSeq) {
        dockerError = '$e';
        dockerLoaded = true;
      }
      if (!quiet) toast('刷新 Docker 失败：$e');
    } finally {
      if (seq == _dockerSeq) {
        if (!quiet) busy = false;
        dockerLoading = false;
        _notify();
      }
      _runDeferred();
    }
  }

  /// 重新探测 ctl 能力（主人刚做完脚本更新时用，不必先离开 Docker 页）。
  Future<void> recheckDockerCaps() async {
    if (!connected) return;
    _capsProbed = false;
    await refreshDocker();
  }

  /// Docker 写/读命令统一走 ctl：设置 busy、不自动重试（写操作由 ctl 执行一次）。
  /// 只读命令的重试由 CtlClient.readOnlyCommands 决定（docker-logs 已加入）。
  Future<DockerApiResult> _runDockerCtl(
    String command, {
    Duration timeout = const Duration(seconds: 45),
  }) async {
    if (!connected) return DockerApiResult.fail('E_OFFLINE', '还没连上软路由');
    busy = true;
    _notify();
    try {
      final r = await ctl.invoke(command, timeout: timeout);
      return DockerApiResult.fromCtl(r);
    } on SshException catch (e) {
      lastError = e.message;
      if (!ssh.connected) _lost(e.message);
      final code = e.kind == 'timeout' ? 'E_TIMEOUT' : 'E_SSH';
      return DockerApiResult.fail(code, e.message);
    } catch (e) {
      lastError = '$e';
      return DockerApiResult.fail('E_DOCKER', '$e');
    } finally {
      busy = false;
      _notify();
      _runDeferred();
    }
  }

  /// 容器日志（只读 ctl `docker-logs <name> <lines>`；脚本已消毒 ANSI/NUL 并取尾部 ≤32KiB）。
  Future<DockerApiResult> dockerLogs(String name, {int lines = 200}) {
    return _runDockerCtl('docker-logs $name $lines', timeout: const Duration(seconds: 25));
  }

  /// 生命周期操作：start / stop / restart（ctl `docker-action`）。写命令不自动重试。
  Future<DockerApiResult> dockerAction(String name, String action) async {
    final rep = await _runDockerCtl(
      'docker-action $name $action',
      timeout: const Duration(seconds: 45),
    );
    if (connected) await refreshDocker(quiet: true);
    return rep;
  }

  /// 删除已停止容器（ctl `docker-remove`；运行中由脚本返回 E_STATE）。
  Future<DockerApiResult> dockerRemove(String name) async {
    final rep = await _runDockerCtl('docker-remove $name', timeout: const Duration(seconds: 40));
    if (connected) await refreshDocker(quiet: true);
    return rep;
  }

  /// 新建容器（ctl `docker-create <base64url>`；脚本不自动拉镜像；启动失败返回 E_START_FAILED 且保留容器）。
  Future<DockerApiResult> dockerCreate(DockerCreateSpec spec) async {
    if (spec.payloadBytes > 4096) {
      return DockerApiResult.fail(
        'E_BAD_ARG',
        '新建配置超过 4096 字节（${spec.payloadBytes} 字节），请精简环境变量或挂载路径',
      );
    }
    final rep = await _runDockerCtl(
      'docker-create ${spec.encodeToken()}',
      timeout: const Duration(seconds: 70),
    );
    if (connected) await refreshDocker(quiet: true);
    return rep;
  }

  /// 删除镜像（ctl `docker-image-rm`；被使用 / 多标签由脚本返回 E_IN_USE，不强制 prune）。
  Future<DockerApiResult> dockerImageRemove(String ref) async {
    final rep = await _runDockerCtl('docker-image-rm $ref', timeout: const Duration(seconds: 40));
    if (connected) await refreshDocker(quiet: true);
    return rep;
  }

  /// 拉取镜像：SSH 直连 `/opt/grayrouter/bin/grayrouter-docker.sh pull <image>`（不经 ctl，
  /// 600s 超时；单并发、不重试）。成功/失败都会刷新 overview；超时由 SshClient 断开连接并提示重连确认。
  Future<DockerApiResult> dockerPull(String image) async {
    final img = image.trim();
    if (!connected) return DockerApiResult.fail('E_OFFLINE', '还没连上软路由');
    final invalid = validateDockerImage(img);
    if (invalid != null) return DockerApiResult.fail('E_BAD_ARG', invalid);
    if (dockerPullBusy) return DockerApiResult.fail('E_BUSY', '已有镜像正在拉取：$dockerPullImage');
    dockerPullBusy = true;
    dockerPullImage = img;
    _notify();
    DockerApiResult rep;
    try {
      final r = await ssh.run(
        '/opt/grayrouter/bin/grayrouter-docker.sh pull ${shellQuote(img)}',
        timeout: const Duration(seconds: 600),
      );
      rep = DockerApiResult.fromSsh(r, fallbackCode: 'E_PULL_FAILED');
    } on SshException catch (e) {
      if (e.kind == 'timeout') {
        rep = DockerApiResult.fail('E_TIMEOUT', '镜像拉取超时，连接已断开；重新连接后请刷新确认镜像是否已到');
      } else {
        rep = DockerApiResult.fail('E_SSH', '镜像拉取失败：${e.message}');
      }
      if (!ssh.connected) {
        _lost(e.kind == 'timeout' ? '镜像拉取超时，连接已断开' : e.message);
      }
    } catch (e) {
      rep = DockerApiResult.fail('E_PULL_FAILED', '镜像拉取失败：$e');
    } finally {
      dockerPullBusy = false;
      dockerPullImage = '';
      _notify();
    }
    if (connected) await refreshDocker(quiet: true);
    return rep;
  }

  // ---------- 总览采样（页面挂载时启动，卸载时停止） ----------

  void startSampling() {
    _samplingWanted = true;
    _syncSampling();
  }

  void stopSampling() {
    _samplingWanted = false;
    _syncSampling();
  }

  /// 窗口最小化 / 隐藏 / 锁屏（Shell 的 WindowListener 与 AppLifecycleListener 调它）→ 暂停或恢复采样。
  void setWindowHidden(bool hidden) {
    if (_windowHidden == hidden) return;
    _windowHidden = hidden;
    _syncSampling();
  }

  /// 采样闸门：总览页挂载 && 窗口没被隐藏 && 已连接 && 自动刷新总开关打开。
  /// 只在「停 → 启」时 rebase 一次（不重置已有曲线）。
  void _syncSampling() {
    final want = samplingGate(pageMounted: _samplingWanted, windowHidden: _windowHidden, connected: connected) &&
        autoRefresh;
    if (want && _speedTimer == null) {
      // 离开总览 / 最小化 / 锁屏期间不采样：重新开始时先重设基线，避免把空档算成一个超低速率点。
      speed.rebase();
      _speedTimer = Timer.periodic(speedSampleInterval, (_) => _speedTick());
      _autoTimer = Timer.periodic(autoRefreshInterval, (_) => _autoTick());
    } else if (!want) {
      _cancelTimers();
    }
  }

  void _cancelTimers() {
    _speedTimer?.cancel();
    _speedTimer = null;
    _autoTimer?.cancel();
    _autoTimer = null;
  }

  /// 总开关：开 = 状态刷新 + 速率采样都跑；关 = 两个定时器都停（恢复时重设基线）。
  void setAutoRefresh(bool v) {
    if (v == autoRefresh) return;
    autoRefresh = v;
    if (v) speed.rebase();
    _syncSampling();
    _notify();
  }

  Future<void> _speedTick() async {
    if (!connected || _speedBusy) return;
    _speedBusy = true;
    try {
      final r = await ssh.run('cat /proc/net/dev', timeout: const Duration(seconds: 6));
      if (r.ok && connected) {
        final snap = parseNetDev(r.out);
        final phys = physicalNames.isEmpty ? null : physicalNames;
        final changed = speed.add(snap, DateTime.now(), wanIf: roles?.wanIf, physical: phys);
        if (changed) _notify();
      }
    } on SshException catch (e) {
      if (!ssh.connected) _lost(e.message);
    } catch (_) {
      // 单次采样失败不打扰，下个周期再试
    } finally {
      _speedBusy = false;
    }
  }

  Future<void> _autoTick() async {
    if (!connected || !autoRefresh || busy || connecting || _autoBusy) return;
    _autoBusy = true;
    try {
      await refreshOverview(quiet: true);
    } finally {
      _autoBusy = false;
    }
  }

  void _lost(String message) {
    if (!connected) return;
    connected = false;
    _cancelTimers();
    lastError = message;
    toast('与软路由的连接已断开：$message');
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelTimers();
    _messages.close();
    ssh.close();
    super.dispose();
  }
}
