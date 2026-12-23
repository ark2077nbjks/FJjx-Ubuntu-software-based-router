// 设备类型识别 +「只连 Ubuntu」门禁（依据 ai-profile/plans/PLAN-设备类型识别与只连Ubuntu-v1.md）。
//
// 两层：
//   L1 连接前 — SSH banner 分类（线索，可被改/伪造 → 只做防呆；命中非 Ubuntu 时不发起认证、不发凭据）
//   L2 认证后 — /etc/os-release 的 ID + GrayRouter VERSION 权威判定
// 纯函数（分类 / 解析 / 文案），不碰网络；probeHost 在 net_probe.dart。

/// SSH banner 分类（连接前预检用）。
enum BannerKind { ubuntu, dropbear, otherSsh, none }

/// banner → 类型（大小写不敏感）。空 / 读不到 / 不是 SSH banner → none。
BannerKind classifyBanner(String banner) {
  final b = banner.trim().toLowerCase();
  if (b.isEmpty) return BannerKind.none;
  if (b.contains('ubuntu')) return BannerKind.ubuntu;
  if (b.contains('dropbear')) return BannerKind.dropbear;
  if (b.startsWith('ssh-') || b.contains('openssh')) return BannerKind.otherSsh;
  return BannerKind.none;
}

/// 连接前是否要拦下（只拦有明显「非 Ubuntu」线索的 banner；读不到 → 放行交给认证后判定）。
bool bannerBlocksConnect(BannerKind kind) => kind == BannerKind.dropbear || kind == BannerKind.otherSsh;

/// banner 类型短标签（卡片正文用）。
String bannerKindLabel(BannerKind kind) => switch (kind) {
      BannerKind.ubuntu => 'Ubuntu OpenSSH',
      BannerKind.dropbear => 'Dropbear',
      BannerKind.otherSsh => '未标 Ubuntu 的 OpenSSH',
      BannerKind.none => '未知',
    };

/// 候选卡上的类型徽标。
String bannerBadge(BannerKind kind, String banner) => switch (kind) {
      BannerKind.ubuntu => 'Ubuntu OpenSSH',
      BannerKind.dropbear => '非 Ubuntu 设备 · Dropbear',
      BannerKind.otherSsh => 'SSH · $banner',
      BannerKind.none => banner,
    };

/// 认证后判定的设备类型。
enum DeviceKind { grayRouter, ubuntu, otherLinux, unknown }

class DeviceReport {
  final String kernel; // uname -s
  final String osId; // /etc/os-release ID（小写）
  final String prettyName; // /etc/os-release PRETTY_NAME
  final String grayVersion; // /var/lib/grayrouter/VERSION 第一行
  final DeviceKind kind;

  const DeviceReport({
    required this.kernel,
    required this.osId,
    required this.prettyName,
    required this.grayVersion,
    required this.kind,
  });

  bool get isUbuntu => kind == DeviceKind.grayRouter || kind == DeviceKind.ubuntu;

  /// 显示名：PRETTY_NAME → ID → 内核 → 未知。
  String get displayName {
    if (prettyName.isNotEmpty) return prettyName;
    if (osId.isNotEmpty) return osId;
    if (kernel.isNotEmpty) return kernel;
    return '未知';
  }

  /// 身份条 / 卡片文案。
  String get describe => switch (kind) {
        DeviceKind.grayRouter => 'Ubuntu 软路由',
        DeviceKind.ubuntu => 'Ubuntu · 未检测到 GrayRouter 脚本包',
        DeviceKind.otherLinux => '非 Ubuntu · $displayName',
        DeviceKind.unknown => '未知设备',
      };

  /// 证据：`Ubuntu 24.04.1 LTS（ID=ubuntu）`。
  String get evidence => osId.isEmpty ? displayName : '$displayName（ID=$osId）';
}

/// 认证后的一条只读命令：内核名、os-release 的 ID/PRETTY_NAME、GrayRouter 版本。
const String deviceProbeCommand = r'''
echo "##K"; uname -s 2>/dev/null
echo "##ID"; (. /etc/os-release 2>/dev/null; echo "ID=${ID:-}"; echo "NAME=${PRETTY_NAME:-}")
echo "##GR"; head -n1 /var/lib/grayrouter/VERSION 2>/dev/null
''';

/// 纯函数判定（见方案 §2）：
///  - ID=ubuntu + GrayRouter 版本 → grayRouter
///  - ID=ubuntu 无版本 → ubuntu
///  - 其它 Linux（ID 非 ubuntu / 读不到 os-release）→ otherLinux
///  - 不是 Linux、什么都没有 → unknown
DeviceReport classifyDevice({
  required String kernel,
  required String osId,
  String prettyName = '',
  String grayVersion = '',
}) {
  final k = kernel.trim();
  final id = osId.trim().toLowerCase();
  final v = grayVersion.trim();
  final DeviceKind kind;
  if (id == 'ubuntu') {
    kind = v.isEmpty ? DeviceKind.ubuntu : DeviceKind.grayRouter;
  } else if (k.toLowerCase().startsWith('linux') || id.isNotEmpty) {
    kind = DeviceKind.otherLinux;
  } else {
    kind = DeviceKind.unknown;
  }
  return DeviceReport(kernel: k, osId: id, prettyName: prettyName.trim(), grayVersion: v, kind: kind);
}

/// 解析 [deviceProbeCommand] 的分节输出。
DeviceReport parseDeviceProbe(String out) {
  var section = '';
  final kernel = StringBuffer();
  var osId = '';
  var pretty = '';
  var gray = '';
  for (final raw in out.split('\n')) {
    final line = raw.replaceAll('\r', '').trim();
    if (line == '##K' || line == '##ID' || line == '##GR') {
      section = line;
      continue;
    }
    if (line.isEmpty) continue;
    if (section == '##K') {
      if (kernel.isEmpty) kernel.write(line);
    } else if (section == '##ID') {
      if (line.startsWith('ID=')) {
        osId = line.substring(3).trim();
      } else if (line.startsWith('NAME=')) {
        pretty = line.substring(5).trim();
      }
    } else if (section == '##GR') {
      if (gray.isEmpty) gray = line;
    }
  }
  return classifyDevice(kernel: kernel.toString(), osId: osId, prettyName: pretty, grayVersion: gray);
}

String deviceKindLabel(DeviceKind kind) => switch (kind) {
      DeviceKind.grayRouter => 'Ubuntu 软路由',
      DeviceKind.ubuntu => 'Ubuntu',
      DeviceKind.otherLinux => '非 Ubuntu 设备',
      DeviceKind.unknown => '未知设备',
    };

enum DeviceGateStage { banner, os }

/// 「只连 Ubuntu」门禁卡片的数据（banner 预检 or 认证后判定）。
class DeviceGate {
  final String host;
  final int port;
  final DeviceGateStage stage;
  final String title;
  final String evidence;
  final String body;

  const DeviceGate({
    required this.host,
    required this.port,
    required this.stage,
    required this.title,
    required this.evidence,
    required this.body,
  });

  /// L1：连接前 banner 预检拦截。
  factory DeviceGate.fromBanner({
    required String host,
    required int port,
    required String banner,
    required BannerKind kind,
  }) {
    final what = kind == BannerKind.dropbear ? 'Dropbear' : bannerKindLabel(kind);
    final b = banner.trim();
    return DeviceGate(
      host: host,
      port: port,
      stage: DeviceGateStage.banner,
      title: '目标看起来不是 Ubuntu',
      evidence: '$host:$port · ${b.isEmpty ? what : b}',
      body: '$what 不是 Ubuntu 默认的 SSH（Ubuntu 的 OpenSSH banner 带 Ubuntu 字样）。'
          '可能是别的设备，也可能只是改过 SSH banner。已停止连接，没有发送用户名 / 密码 / 密钥。',
    );
  }

  /// L2：认证后 /etc/os-release 判定不是 Ubuntu → 自动断开。
  factory DeviceGate.fromReport({required String host, required int port, required DeviceReport report}) {
    final unknown = report.kind == DeviceKind.unknown;
    return DeviceGate(
      host: host,
      port: port,
      stage: DeviceGateStage.os,
      title: unknown ? '已断开：无法确认是 Ubuntu 设备' : '已断开：目标不是 Ubuntu',
      evidence: '$host:$port · ${report.evidence}',
      body: '认证已经通过，但系统${unknown ? '读不到发行版信息' : '不是 Ubuntu'}（${report.evidence}）；已自动断开。'
          '确认要管理 / 排查这台，可仍然连接（页面大多会没数据）。',
    );
  }
}
