// 桌面端全局状态：连接、探测、组件、体检、深澜、更新。
// 界面只读状态 + 调动作；所有业务规则仍在路由器端 grayrouter-owrt。
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_update.dart';
import 'config.dart';
import 'credential_store.dart';
import 'device_names.dart';
import 'models.dart';
import 'package_ops.dart';
import 'router_api.dart';
import 'router_client.dart';
import 'traffic_meter.dart';
import 'ui_prefs.dart';

class Toast {
  final String text;
  final bool error;
  const Toast(this.text, {this.error = false});
}

class AppState extends ChangeNotifier {
  static const Map<String, String> componentNames = {
    'base': '基础组件',
    'camo': '伪装组件',
    'srun': '深澜认证组件',
    'all': '全部组件',
  };

  AppConfig config;
  late final SshRouterClient client;
  late final RouterApi api;
  late final PackageOps pkg;

  bool connected = false;
  bool connecting = false;

  /// 页面跳转回调（由外壳注入，卡片跳转用）；不持久化。
  void Function(int index)? onNavigateOf;

  /// 0.9.0.1：一次性页面深链请求（不持久化、不通知）。
  /// pendingComponentExpand = 组件 id（如 'srun'）：组件页首次构建时自动展开该组件详细配置并清空。
  /// pendingSettingsTab = 设置页签 index（4 = 软件更新）：设置页首次构建时直接落位并清空。
  String? pendingComponentExpand;
  int? pendingSettingsTab;

  /// 卡片右侧详情面板（0.7.1，FlClash 仪表盘同款）：置非空即滑出，置 null 即收回。
  final ValueNotifier<GrDetailSpec?> detail = ValueNotifier<GrDetailSpec?>(null);
  void showDetail(GrDetailSpec spec) => detail.value = spec;
  void closeDetail() => detail.value = null;

  bool busy = false;
  String? busyLabel;

  /// 当前操作的上传进度（0..1）；null = 无确定性进度（显示转圈/不定进度条）。
  double? busyProgress;

  /// CPU 占用率（%）：两次刷新之间 /proc/stat 的非空闲差分比例；首次刷新为 null。
  double? cpuPercent;
  int? _lastStatIdle;
  int? _lastStatTotal;

  /// 出口接口上/下行速度（B/s）与累计字节：两次刷新差分；首次刷新速度为 null。
  double? netDownBps;
  double? netUpBps;
  int? _lastRx;
  int? _lastTx;
  DateTime? _lastNetAt;

  /// 流量曲线计量（0.8.3.1）：仪表盘可见时 1Hz 采样 /proc/net/dev（出口接口差分），
  /// 30 点滚动窗口；独立 ChangeNotifier 通知，只有仪表盘速度磁贴/详情面板局部重建。
  late final TrafficMeter traffic = TrafficMeter(
    readNetDev: _readNetDev,
    ifaceOf: () => caps?.netIface ?? '',
    canSample: () => connected && !busy && !connecting,
  );

  /// 轻量流量采样：只读 /proc/net/dev（路由器上约 0.01s），不调用 capabilities。
  Future<String?> _readNetDev() async {
    final r = await client.exec('cat /proc/net/dev');
    return r.code == 0 ? r.out : null;
  }

  void _reportUploadProgress(int sent, int total) {
    busyProgress = total > 0 ? (sent / total).clamp(0.0, 1.0) : null;
    notifyListeners();
  }
  String? connError;

  Capabilities? caps;
  RouterState? state;
  List<ComponentInfo> components = const <ComponentInfo>[];

  /// 伪装模块注册表（camo modules --json），仪表盘/伪装页按清单动态渲染。
  List<CamoModule> camoModules = const <CamoModule>[];

  /// 连接设备（0.7.7）：Wi-Fi 关联站点 + ARP 邻居；旧版本路由器端为空。
  List<LanDevice> devices = const <LanDevice>[];

  /// 连接设备显示名（0.9.2）：纯 Dart UDP PTR 反查（后台、失败静默、只用于展示）。
  final DeviceNameBook deviceNames = DeviceNameBook();
  CheckResult? check;
  UpdateOutcome? lastUpdate;
  String? lastUpdateError;
  String packageVersion = '';
  DateTime? lastSync;
  String? camoText;
  SrunCheck? srunCheck;
  String? logsText;
  String? diagText;

  /// 桌面端在线更新（0.8.0）：GitHub Releases 手动检查 + 安装版一键静默更新。
  /// 不依赖路由器连接，设置页「软件更新」段始终可用。
  final DeskUpdateController deskUpdate = DeskUpdateController();

  /// 界面偏好（0.8.4 起）：设置 → 外观（液态玻璃档位 / 页面切换动画档位：无·平滑·淡出）。
  /// 设备本地 ui_prefs.json，不随 config.json 导出导入，不含连接信息。
  UiPrefs uiPrefs = UiPrefs();

  String? _password;
  String? _passphrase;

  final StreamController<Toast> _toasts = StreamController<Toast>.broadcast();
  Stream<Toast> get toasts => _toasts.stream;

  AppState._(this.config) {
    client = SshRouterClient(
      SshConnectOptions(host: config.host, port: config.port, user: config.user),
      onNewFingerprint: _onNewFingerprint,
    );
    api = RouterApi(client);
    pkg = PackageOps(api);
    deviceNames.addListener(notifyListeners);
  }

  static Future<AppState> create() async {
    final cfg = await AppConfig.load();
    final s = AppState._(cfg);
    await s._init();
    return s;
  }

  Future<void> _init() async {
    if (config.authType == 'password' && config.rememberPassword) {
      _password = CredStore.read(CredStore.keyFor(config.user, config.host));
    }
    uiPrefs = await UiPrefs.load();
    packageVersion = await PackageOps.packageVersion();
  }

  @override
  void dispose() {
    unawaited(client.close());
    unawaited(_toasts.close());
    traffic.dispose();
    detail.dispose();
    deskUpdate.dispose();
    uiPrefs.dispose();
    deviceNames.removeListener(notifyListeners);
    deviceNames.dispose();
    super.dispose();
  }

  void _toast(String text, {bool error = false}) {
    if (!_toasts.isClosed) _toasts.add(Toast(text, error: error));
  }

  void _onNewFingerprint(String fp) {
    config.hostKey = fp;
    unawaited(config.save());
    _toast('已首次信任路由器主机密钥（TOFU）：$fp');
  }

  String get webUrl => 'http://${config.host}/';

  String componentName(String id) => componentNames[id] ?? id;

  bool get baseInstalled => state?.baseOn == true;
  bool get baseAbsent => connected && state == null;

  // ---------------- 连接 ----------------

  Future<SshConnectOptions> _buildOptions({String? host}) async {
    final cfg = config;
    final targetHost = (host ?? cfg.host).trim();
    String? pem;
    if (cfg.useKey) {
      final p = cfg.keyPath.trim();
      if (p.isEmpty) {
        throw const RouterException('未填写私钥文件路径（设置 → 私钥文件）', kind: 'config');
      }
      final f = File(p);
      if (!await f.exists()) {
        throw RouterException('私钥文件不存在：$p（可在设置里重新选择）', kind: 'config');
      }
      try {
        pem = await f.readAsString();
      } catch (e) {
        throw RouterException('读取私钥失败：$p（$e）', kind: 'config');
      }
    }
    String? pw;
    if (!cfg.useKey) {
      pw = _password;
      if ((pw == null || pw.isEmpty) && cfg.rememberPassword) {
        _password = CredStore.read(CredStore.keyFor(cfg.user, cfg.host));
        pw = _password;
      }
      if (pw == null || pw.isEmpty) {
        throw const RouterException('未填写路由器密码（设置 → 密码）', kind: 'config');
      }
    }
    return SshConnectOptions(
      host: targetHost,
      port: cfg.port,
      user: cfg.user,
      privateKeyPem: pem,
      passphrase: _passphrase,
      password: pw,
      knownFingerprint: cfg.hostKey,
    );
  }

  Future<void> connect({bool silent = false, bool allowAutoDiscover = true}) async {
    if (connecting || busy) return;
    if (config.host.trim().isEmpty) {
      // 0.10.0：未配置地址（全新安装默认留空）→ 直接自动发现；成功后 discoverRouter 会写回地址并连接。
      await discoverRouter();
      return;
    }
    connecting = true;
    connError = null;
    notifyListeners();
    RouterException? fail;
    try {
      await client.updateOptions(await _buildOptions());
      await client.ensureConnected();
      final probe = await api.probeOs();
      if (!probe.isOpenWrt) {
        await client.close();
        connected = false;
        fail = RouterException(
          'SSH 已连上，但目标不是 OpenWrt 系统（检测到：${probe.text.isEmpty ? '未知系统' : probe.text}）。本工具只支持 OpenWrt 路由器。',
          kind: 'not-openwrt',
        );
      }
    } on RouterException catch (e) {
      fail = e;
    } catch (e) {
      fail = RouterException('连接失败：$e', kind: 'connection');
    }
    if (fail == null) {
      connected = true;
      connError = null;
      try {
        await _refreshInner();
        if (!silent) _toast('已连接 ${config.host}');
      } on RouterException catch (e) {
        // 连上但读取失败：仍算已连接，错误走横幅
        _toast(e.message, error: true);
      }
      connecting = false;
      notifyListeners();
      return;
    }
    connected = false;
    connError = fail.message;
    connecting = false;
    notifyListeners();
    // 与命令行 manage.ps1 一致：连接失败时自动探测一次（探测发现新地址则改配置并重连）。
    if (allowAutoDiscover && !silent && !_discovering && fail.kind == 'connection') {
      _toast('连接失败，自动探测路由器…');
      final ok = await discoverRouter();
      if (ok) return;
      return;
    }
    if (!silent) _toast(fail.message, error: true);
  }

  // ---------------- 自动探测路由器 ----------------

  bool _discovering = false;

  /// 候选地址（0.10.0）：① 已保存的 host（非空）② 本机各 IPv4 所在 /24 的 .1–.10（去重）
  /// ③ 末尾追加兼容候选 192.168.60.2 / 192.168.168.1（仅未出现时；保 R4AC 既有体验）。
  Future<List<String>> _discoverCandidates() async {
    final list = <String>[];
    final seen = <String>{};
    void add(String raw) {
      final t = raw.trim();
      if (t.isNotEmpty && seen.add(t)) list.add(t);
    }

    add(config.host);
    try {
      final ifaces = await NetworkInterface.list(includeLoopback: false, type: InternetAddressType.IPv4);
      for (final iface in ifaces) {
        for (final a in iface.addresses) {
          final parts = a.address.split('.');
          if (parts.length != 4) continue;
          final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
          for (var i = 1; i <= 10; i++) {
            add('$prefix.$i');
          }
        }
      }
    } catch (_) {
      // 枚举网卡失败就只用兼容候选
    }
    add('192.168.60.2');
    add('192.168.168.1');
    return list;
  }

  Future<bool> _tcpReachable(String host, int port) async {
    try {
      final s = await Socket.connect(host, port, timeout: const Duration(milliseconds: 400));
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 并发预筛（每批 4 个，单个 TCP 连接超时 400ms）：只对端口可达的候选做完整 SSH 探测，
  /// 避免网段扫描时每个不可达地址都要等完整 SSH 超时。
  Future<List<String>> _filterReachable(List<String> candidates) async {
    final alive = <String>[];
    for (var i = 0; i < candidates.length; i += 4) {
      final batch = candidates.sublist(i, i + 4 > candidates.length ? candidates.length : i + 4);
      final flags = await Future.wait([for (final h in batch) _tcpReachable(h, config.port)]);
      for (var k = 0; k < batch.length; k++) {
        if (flags[k]) alive.add(batch[k]);
      }
    }
    return alive;
  }

  /// 自动探测：先 TCP 预筛候选，再逐个尝试 SSH 并验证是 OpenWrt；找到后写入配置并正式连接。
  /// 返回是否成功；全程有 busyLabel 进度提示，失败恢复原配置 host。
  Future<bool> discoverRouter() async {
    if (_discovering || connecting || busy) return false;
    _discovering = true;
    busy = true;
    busyProgress = null;
    String? found;
    try {
      final candidates = await _discoverCandidates();
      busyLabel = '正在探测路由器（${candidates.length} 个候选地址）…';
      notifyListeners();
      final alive = await _filterReachable(candidates);
      for (final host in alive) {
        busyLabel = '正在探测 $host …';
        notifyListeners();
        try {
          await client.updateOptions(await _buildOptions(host: host));
          await client.ensureConnected().timeout(
                const Duration(seconds: 8),
                onTimeout: () => throw const RouterException('探测超时', kind: 'connection'),
              );
          final probe = await api.probeOs().timeout(const Duration(seconds: 8));
          if (probe.isOpenWrt) {
            found = host;
            break;
          }
        } catch (_) {
          // 该候选不可达或不是 OpenWrt，继续下一个
        }
        await client.close();
      }
      if (found == null) {
        connError = '未发现 GrayRouter 设备：请确认电脑与路由器在同一网段，或在设置里手动填写地址。';
        _toast(connError!, error: true);
        return false;
      }
      if (found != config.host) {
        config.host = found;
        await config.save();
      }
      connError = null;
    } finally {
      busy = false;
      busyLabel = null;
      _discovering = false;
      notifyListeners();
    }
    _toast('已找到路由器：${config.host}');
    await connect(silent: false, allowAutoDiscover: false);
    return connected;
  }

  Future<void> disconnect() async {
    await client.close();
    connected = false;
    connError = null;
    _clearData();
    notifyListeners();
  }

  void _clearData() {
    deviceNames.clear();
    caps = null;
    state = null;
    components = const <ComponentInfo>[];
    camoModules = const <CamoModule>[];
    check = null;
    camoText = null;
    srunCheck = null;
    logsText = null;
    diagText = null;
    lastSync = null;
    traffic.clear();
  }

  void _onError(RouterException e) {
    if (e.kind == 'connection' || e.kind == 'auth' || e.kind == 'fingerprint') {
      connected = false;
      connError = e.message;
      _clearData();
      notifyListeners();
    }
    _toast(e.message, error: true);
  }

  // ---------------- 状态读取 ----------------

  Future<void> _refreshInner() async {
    if (!connected) return;
    final cap = await api.capabilitiesOrNull();
    caps = cap;
    final sIdle = cap?.statIdle;
    final sTotal = cap?.statTotal;
    if (sIdle != null && sTotal != null && _lastStatIdle != null && _lastStatTotal != null) {
      final dt = sTotal - _lastStatTotal!;
      final di = sIdle - _lastStatIdle!;
      if (dt > 0) cpuPercent = ((1 - di / dt).clamp(0.0, 1.0) * 100);
    }
    _lastStatIdle = sIdle;
    _lastStatTotal = sTotal;
    final rx = cap?.netRxBytes;
    final tx = cap?.netTxBytes;
    if (rx != null && tx != null && _lastRx != null && _lastTx != null && _lastNetAt != null) {
      final elapsed = DateTime.now().difference(_lastNetAt!).inMilliseconds / 1000.0;
      if (elapsed >= 0.5) {
        final dr = (rx - _lastRx!).clamp(0, 1 << 60);
        final dt = (tx - _lastTx!).clamp(0, 1 << 60);
        netDownBps = dr / elapsed;
        netUpBps = dt / elapsed;
      }
    }
    _lastRx = rx;
    _lastTx = tx;
    _lastNetAt = DateTime.now();
    if (cap == null) {
      state = null;
      components = const <ComponentInfo>[];
      check = null;
      camoText = null;
      srunCheck = null;
      lastSync = DateTime.now();
      return;
    }
    final st = await api.status();
    state = st;
    if (st.baseOn) {
      components = await api.listComponents();
      check = await api.checkConfig(expectVersion: packageVersion);
      camoText = await api.camoStatus();
      try {
        camoModules = await api.camoModules();
      } catch (_) {
        // 注册表读取失败不阻塞状态刷新（旧版脚本无该命令）
      }
      srunCheck = await api.srunCheck();
      try {
        devices = await api.devices();
      } catch (_) {
        // 旧版本路由器端无 devices 命令 → 保持为空，不阻塞刷新
      }
      unawaited(deviceNames.sync(devices, config.host));
    } else {
      components = const <ComponentInfo>[];
      check = null;
      camoText = null;
      srunCheck = null;
      devices = const <LanDevice>[];
      deviceNames.clear();
    }
    lastSync = DateTime.now();
  }

  Future<void> refresh() async {
    if (busy || connecting) return;
    if (!connected) {
      await connect(silent: true);
      return;
    }
    busy = true;
    busyLabel = '正在读取路由器状态…';
    notifyListeners();
    try {
      await _refreshInner();
    } on RouterException catch (e) {
      _onError(e);
    } catch (e) {
      _toast('刷新失败：$e', error: true);
    } finally {
      busy = false;
      busyLabel = null;
      notifyListeners();
    }
  }

  bool _silentRefreshing = false;

  /// 0.9.0.1（可选 E）：仪表盘可见期间的后台静默刷新（每 20 秒一次，只读查询：与手动刷新同一套 _refreshInner）。
  /// 不置 busy、不显示进度条；失败静默忽略（连接类错误只更新连接状态，不弹错）。
  Future<void> silentRefresh() async {
    if (!connected || busy || connecting || _silentRefreshing) return;
    _silentRefreshing = true;
    try {
      await _refreshInner();
      notifyListeners();
    } on RouterException catch (e) {
      if (e.kind == 'connection' || e.kind == 'auth' || e.kind == 'fingerprint') {
        connected = false;
        connError = e.message;
        _clearData();
        notifyListeners();
      }
    } catch (_) {
      // 静默忽略：非连接类错误留给下一次手动刷新/操作提示。
    } finally {
      _silentRefreshing = false;
    }
  }

  /// 统一动作包装：忙碌提示、错误处理、成功后刷新状态、成功提示。
  Future<void> _run(String label, Future<String?> Function() action) async {
    if (busy || connecting) {
      _toast('还有操作在进行，请稍候', error: true);
      return;
    }
    if (!connected) {
      _toast('尚未连接路由器', error: true);
      return;
    }
    busy = true;
    busyLabel = label;
    busyProgress = null;
    notifyListeners();
    String? okMsg;
    try {
      okMsg = await action();
      try {
        await _refreshInner();
      } on RouterException catch (e) {
        _onError(e);
        okMsg = null;
      }
    } on RouterException catch (e) {
      _onError(e);
    } catch (e) {
      _toast('操作失败：$e', error: true);
    } finally {
      busy = false;
      busyLabel = null;
      busyProgress = null;
      notifyListeners();
      if (okMsg != null && okMsg.isNotEmpty) _toast(okMsg);
    }
  }

  // ---------------- 组件 ----------------

  /// 导出路由器配置（0.7.2）：打包 /etc/grayrouter-owrt/（含深澜账号，明文，注意保管）保存到本机。
  Future<void> exportConfig(String savePath) async {
    await _run('正在导出路由器配置 …', () async {
      final r = await api.configExport();
      await File(savePath).writeAsBytes(r.bytes, flush: true);
      return '配置已导出到 $savePath（含深澜账号，请妥善保管）';
    });
  }

  /// 导入路由器配置（0.7.2）：上传本机导出的 tar.gz 到 /tmp，路由器端校验并恢复后重启相关服务。
  Future<void> importConfig(String filePath) async {
    await _run('正在上传并导入路由器配置 …', () async {
      final bytes = await File(filePath).readAsBytes();
      await client.uploadBytes('/tmp/gr-config-import.tar.gz', bytes, onProgress: _reportUploadProgress);
      final msg = await api.configImport('/tmp/gr-config-import.tar.gz');
      return msg;
    });
  }

  /// 目标设备的架构/系统版本（来自 capabilities；没有则留空由 PackageOps 现读 /etc/openwrt_release）。
  String get _targetArch => caps?.arch ?? '';
  String get _targetRelease => caps?.osRelease ?? '';

  Future<void> installComponent(String id) async {
    final cn = componentName(id);
    await _run('正在上传安装包并安装 $cn …', () async {
      await pkg.installComponent(id, arch: _targetArch, release: _targetRelease, onProgress: _reportUploadProgress);
      return '$cn 安装完成';
    });
  }

  Future<void> installFromScratch() async {
    await _run('正在上传安装包并安装 OpenWrt Lite（约 1 分钟）…', () async {
      await pkg.installFromScratch(arch: _targetArch, release: _targetRelease, onProgress: _reportUploadProgress);
      return 'OpenWrt Lite 安装完成';
    });
  }

  Future<void> removeComponent(String id, {bool purge = false}) async {
    final cn = componentName(id);
    await _run('正在卸载 $cn …', () async {
      await api.componentRemove(id, purge: purge);
      return '$cn 已卸载';
    });
  }

  // ---------------- 伪装 ----------------

  Future<void> camoOn() async {
    await _run('正在开启伪装层…', () async {
      await api.camoOn();
      return '伪装层已开启';
    });
  }

  Future<void> camoOff() async {
    await _run('正在关闭伪装层…', () async {
      await api.camoOff();
      return '伪装层已关闭';
    });
  }

  Future<void> loadCamoStatus() async {
    if (!connected || busy) return;
    try {
      camoText = await api.camoStatus();
      notifyListeners();
    } on RouterException catch (e) {
      _onError(e);
    }
  }

  // ---------------- 深澜 ----------------

  Future<bool> saveSrun({
    required String domain,
    required String username,
    required String userType,
    required String password,
  }) async {
    if (busy || connecting || !connected) {
      _toast('尚未连接路由器', error: true);
      return false;
    }
    busy = true;
    busyLabel = '正在保存深澜账号…';
    notifyListeners();
    var ok = false;
    try {
      await api.srunSet(domain: domain, username: username, userType: userType, password: password);
      ok = true;
      try {
        await _refreshInner();
      } on RouterException catch (e) {
        _onError(e);
      }
      _toast('深澜账号已保存');
    } on RouterException catch (e) {
      _onError(e);
    } catch (e) {
      _toast('保存失败：$e', error: true);
    } finally {
      busy = false;
      busyLabel = null;
      notifyListeners();
    }
    return ok;
  }

  /// 网络模式切换：router on / off / confirm（危险操作由界面弹窗确认后调用）。
  /// on/off 返回切换结果（含 new_lan_ip / switched=false 原因），供界面按实际结果提示。
  Future<RouterSwitchResult?> routerOn() => _runCommand('正在切换到 Router 模式…', () => api.routerOn());
  Future<RouterSwitchResult?> routerOff() => _runCommand('正在切回 AP 桥接模式…', () => api.routerOff());
  Future<String?> routerConfirm() => _runCommand('正在确认网络模式…', () => api.routerConfirm());

  Future<T?> _runCommand<T>(String label, Future<T> Function() action) async {
    if (busy || connecting || !connected) {
      _toast('尚未连接路由器', error: true);
      return null;
    }
    busy = true;
    busyLabel = label;
    busyProgress = null;
    notifyListeners();
    try {
      final out = await action();
      try {
        await _refreshInner();
      } on RouterException catch (e) {
        _onError(e);
      }
      return out;
    } on RouterException catch (e) {
      _onError(e);
      return null;
    } catch (e) {
      _toast('操作失败：$e', error: true);
      return null;
    } finally {
      busy = false;
      busyLabel = null;
      notifyListeners();
    }
  }

  /// 自动检测校园网门户地址（srun detect）：成功返回结果，失败返回 null（已提示）。
  Future<SrunDetect?> detectSrunPortal() async {
    if (busy || connecting || !connected) {
      _toast('尚未连接路由器', error: true);
      return null;
    }
    busy = true;
    busyLabel = '正在检测门户地址…';
    busyProgress = null;
    notifyListeners();
    try {
      return await api.srunDetect();
    } on RouterException catch (e) {
      _toast(e.message, error: true);
      return null;
    } catch (e) {
      _toast('门户检测失败：$e', error: true);
      return null;
    } finally {
      busy = false;
      busyLabel = null;
      notifyListeners();
    }
  }

  /// 测试深澜登录：返回输出文本；前置条件不满足或连接失败返回 null（已提示）。
  Future<String?> testSrunLogin() async {
    if (busy || connecting) {
      _toast('还有操作在进行，请稍候', error: true);
      return null;
    }
    if (!connected) {
      _toast('尚未连接路由器', error: true);
      return null;
    }
    final st = state;
    if (st == null || !st.srunInstalled) {
      _toast('深澜认证组件未安装', error: true);
      return null;
    }
    if (!st.srunCfgOk) {
      _toast('请先填写并保存深澜账号', error: true);
      return null;
    }
    if (!st.isRouter) {
      _toast('当前是 ${st.modeCn}，不能真正登录校园网。请现场把校园网线插原 WAN 口并切到 router 模式后再测试。', error: true);
      return null;
    }
    busy = true;
    busyLabel = '正在测试深澜登录（可能需要十几秒）…';
    notifyListeners();
    try {
      final out = await api.srunLogin();
      try {
        await _refreshInner();
      } on RouterException catch (e) {
        _onError(e);
      }
      return out;
    } on RouterException catch (e) {
      _onError(e);
      return null;
    } catch (e) {
      _toast('测试登录失败：$e', error: true);
      return null;
    } finally {
      busy = false;
      busyLabel = null;
      notifyListeners();
    }
  }

  Future<void> srunAuto(bool on) async {
    await _run(on ? '正在开启自动认证…' : '正在关闭自动认证…', () async {
      if (on) {
        await api.srunAutoOn();
      } else {
        await api.srunAutoOff();
      }
      return on ? '自动认证已开启' : '自动认证已关闭';
    });
  }

  Future<void> loadSrunCheck() async {
    if (!connected || busy) return;
    try {
      srunCheck = await api.srunCheck();
      notifyListeners();
    } on RouterException catch (e) {
      _onError(e);
    }
  }

  // ---------------- 更新 ----------------

  Future<void> updatePackage({bool force = false}) async {
    lastUpdate = null;
    lastUpdateError = null;
    await _run(force ? '正在强制重装/修复（保留配置）…' : '正在上传安装包并更新…', () async {
      try {
        final outcome = await pkg.update(
          force: force,
          arch: _targetArch,
          release: _targetRelease,
          onProgress: _reportUploadProgress,
        );
        lastUpdate = outcome;
        if (!outcome.ok) {
          final msg = outcome.message.isNotEmpty ? outcome.message : _updateReasonText(outcome.reason);
          lastUpdateError = msg;
          throw RouterException(msg);
        }
        if (!outcome.updated) {
          return outcome.message.isNotEmpty ? outcome.message : '已是最新版本，未做改动';
        }
        final to = outcome.to.isNotEmpty ? outcome.to : (state?.ver ?? '');
        final extra = outcome.verify.isNotEmpty ? '，校验 ${outcome.verify}' : '';
        return '更新完成：v$to（账号与配置已保留$extra）';
      } on RouterException catch (e) {
        lastUpdateError ??= e.message;
        rethrow;
      }
    });
  }

  static String _updateReasonText(String reason) {
    switch (reason) {
      case 'not-confirmed':
        return '更新未确认';
      case 'same-version':
        return '已是最新版本';
      case 'downgrade':
        return '安装包比路由器端旧（拒绝降级；确认要降级请用「强制重装」）';
      case 'expect-mismatch':
        return '安装包版本与预期不一致';
      case 'space':
        return 'overlay 空间不足';
      case 'pkg-missing':
      case 'pkg-invalid':
        return '安装包无效';
      case 'install-failed':
        return '组件安装失败';
      default:
        return reason.isEmpty ? '更新失败' : reason;
    }
  }

  // ---------------- 日志 / 诊断 ----------------

  Future<void> loadLogs() async {
    if (!connected || busy) return;
    busy = true;
    busyLabel = '正在读取认证日志…';
    notifyListeners();
    try {
      logsText = await api.logs();
    } on RouterException catch (e) {
      _onError(e);
    } catch (e) {
      _toast('读取日志失败：$e', error: true);
    } finally {
      busy = false;
      busyLabel = null;
      notifyListeners();
    }
  }

  Future<void> loadDiag() async {
    if (!connected || busy) return;
    busy = true;
    busyLabel = '正在读取诊断信息…';
    notifyListeners();
    try {
      diagText = await api.diag();
    } on RouterException catch (e) {
      _onError(e);
    } catch (e) {
      _toast('读取诊断失败：$e', error: true);
    } finally {
      busy = false;
      busyLabel = null;
      notifyListeners();
    }
  }

  // ---------------- 打开网页 / 原生功能 ----------------

  Future<void> openWeb() async {
    final url = webUrl;
    try {
      if (Platform.isAndroid) {
        final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        if (!ok) throw '系统未能打开浏览器';
      } else if (Platform.isWindows) {
        await Process.run('cmd', ['/c', 'start', '', url]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [url]);
      } else {
        await Process.run('xdg-open', [url]);
      }
    } catch (e) {
      _toast('无法自动打开浏览器：$e\n请手动访问 $url', error: true);
    }
  }

  String get nativeHelpText {
    final h = config.host;
    return '''================ OpenWrt 原生功能（本工具不接管，请用 OpenWrt 自带方式） ================
  以下操作属于 OpenWrt 系统本身，本工具只读取、不修改；请直接用网页后台（LuCI）或原生命令：
    1) 打开网页后台（LuCI）  ：点「打开 OpenWrt 网页」按钮，或浏览器访问 http://$h/
    2) 修改 root 密码        ：LuCI「系统 → 管理权 → 路由器密码」，或 SSH 登录后执行 passwd
    3) 网络 / 接口 / DHCP    ：LuCI「网络 → 接口」，或 uci show network；改完 /etc/init.d/network restart
    4) Wi-Fi 无线设置        ：LuCI「网络 → 无线」（改 SSID / 密码 / 信道）
    5) 重启路由器            ：LuCI「系统 → 重启」，或 SSH 执行 reboot
    6) 固件升级（sysupgrade）：LuCI「系统 → 备份/升级」；本工具已写 /lib/upgrade/keep.d/grayrouter-owrt，
                               固件升级后保留 /etc/grayrouter-owrt/ 与 UA 改写后端配置（ua2f 为 /etc/config/ua2f）
    7) 系统日志 / 启动项     ：LuCI「状态 → 系统日志」「系统 → 启动项 / 计划任务」，或 logread
    8) 时间同步（NTP）       ：LuCI「系统 → 系统 → 时间同步」，或 grayrouter-owrt timesync（HTTP 校时）

  SSH 登录路由器（在电脑终端执行）：
    ssh -i <私钥文件> root@$h
  本工具只负责两个组件：伪装组件（UA 改写 / TTL 统一 / 随机 IPID / NTP 劫持）与深澜认证组件（srun）。
    它们的安装、开启、关闭、卸载、账号、测试登录、自动认证与更新，请用本桌面端或 grayrouter-owrt 命令。
=====================================================================================''';
  }

  // ---------------- 配置与信任 ----------------

  Future<void> resetHostKey() async {
    config.hostKey = '';
    await config.save();
    await client.close();
    connected = false;
    connError = null;
    _clearData();
    notifyListeners();
    _toast('已清除信任的主机密钥；下次连接会重新信任（TOFU）');
  }

  Future<void> applyConfig({
    required String host,
    required int port,
    required String user,
    required String authType,
    required String keyPath,
    required String passphrase,
    required String password,
    required bool rememberPassword,
  }) async {
    // 0.10.0：地址允许留空 = 自动发现（连接/保存后自动扫描网段）。
    final newHost = host.trim();
    final newUser = user.trim().isEmpty ? 'root' : user.trim();
    if (port <= 0 || port > 65535) {
      _toast('端口应为 1-65535', error: true);
      return;
    }
    final endpointChanged = newHost != config.host || newUser != config.user;
    final mode = authType == 'password' ? 'password' : 'key';
    if (mode == 'key' && keyPath.trim().isEmpty) {
      _toast('私钥方式需要填写私钥文件路径', error: true);
      return;
    }
    if (mode == 'password') {
      final existing = password.isEmpty ? CredStore.read(CredStore.keyFor(newUser, newHost)) : password;
      if (existing == null || existing.isEmpty) {
        _toast('密码方式需要填写路由器密码', error: true);
        return;
      }
      _password = existing;
    }

    config.host = newHost;
    config.port = port;
    config.user = newUser;
    config.authType = mode;
    config.keyPath = keyPath.trim();
    config.rememberPassword = rememberPassword;
    _passphrase = passphrase.isEmpty ? null : passphrase;
    if (endpointChanged) config.hostKey = '';

    try {
      if (mode == 'password') {
        final key = CredStore.keyFor(newUser, newHost);
        if (rememberPassword) {
          final saved = CredStore.write(key, _password!);
          if (!saved) {
            _toast('未能保存密码（凭据存储写入失败）：密码仅本次运行有效', error: true);
          }
        } else {
          CredStore.delete(key);
        }
      }
    } catch (_) {
      // 凭据管理器异常不影响连接（密码在内存中）
    }
    await config.save();
    await client.close();
    connected = false;
    connError = null;
    _clearData();
    notifyListeners();
    await connect();
  }
}
