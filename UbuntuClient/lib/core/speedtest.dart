// 测速组件（speedtest，脚本包 1.56.0+）的客户端数据层：
//  - 预设目标 JSON 解析（ctl `comp-call speedtest targets`）
//  - 任务 JSON 解析（ctl `comp-call speedtest poll <job>`）
//  - 自定义目标 spec 编码（`j:` + base64url(JSON)，与服务端 engine.py prep 约定一致）
//  - 错误码 → 中文说明
//  - 自定义目标的本机存档（与 config.json 同目录的 speedtest_custom.json）
//
// 所有测量都在路由器上做；客户端只发 ctl 调用、轮询结果、展示。
import 'dart:convert';
import 'dart:io';

import 'ssh_client.dart' show SshException;

/// 服务端错误码 → 人话（engine.py / cli.sh 约定的 E_* 码）。
const Map<String, String> kSpeedErrText = {
  'E_DISABLED': '测速组件已关闭：到组件页「自定义」分组里开启后再测',
  'E_BUSY': '上一次测速还在进行，等它跑完或点取消',
  'E_MISSING': '测速组件的文件缺失：到组件页点「重装」',
  'E_NO_JOB': '任务不存在（已过期或被清理）',
  'E_BAD_ARG': '参数不合法',
  'E_PRESETS': '预设文件读不了：到组件页点「重装」',
  'E_IO': '路由器状态目录读写失败',
  'E_TIMEOUT': '测速超时',
  'E_DNS': '域名解析失败',
  'E_DNS_TIMEOUT': '域名解析超时',
  'E_TCP': '端口连接失败',
  'E_TCP_TIMEOUT': '端口连接超时',
  'E_TCP_REFUSED': '端口被拒绝（服务没开或端口被封）',
  'E_TLS': 'TLS 握手失败',
  'E_TLS_CERT': '证书校验失败（检查路由器系统时间）',
  'E_HTTP': 'HTTP 请求异常',
  'E_CAPTIVE': '疑似认证页 / 劫持页',
  'E_UP_UNSUPPORTED': '该测速源不支持上传测试',
  'E_CANCELED': '已取消',
  'E_UNREACH': '目标没有响应（ICMP / TCP / A2S 都不通，可能被屏蔽或预设已过期）',
  'E_INTERNAL': '路由器内部错误',
};

/// 服务端错误码转中文；未知码用服务端给的 [fallback]（没有则带上原码）。
String speedErrText(String code, {String fallback = ''}) {
  final c = code.trim();
  final known = kSpeedErrText[c];
  if (known != null) return known;
  if (fallback.trim().isNotEmpty) return fallback.trim();
  return c.isEmpty ? '测速失败' : '测速失败（$c）';
}

/// 测速阶段 → 中文进度（job.phase）。
String speedPhaseText(String phase) => switch (phase) {
  '' || 'queued' => '排队中…',
  'download' => '下载测速中…',
  'upload' => '上传测速中…',
  'dns' => '解析域名中…',
  'tcp' => '连接端口中…',
  'tls' => 'TLS 握手中…',
  'http' => '请求页面中…',
  'icmp' => 'ICMP ping 中…',
  'a2s' => 'A2S 查询中…',
  _ => '测速中（$phase）…',
};

/// 预设目标（targets.json 的一条）。
class SpeedPreset {
  final String id;
  final String kind; // speed / web / game
  final String name;
  final String desc;
  final Map<String, dynamic> params;
  const SpeedPreset({
    required this.id,
    required this.kind,
    required this.name,
    required this.desc,
    required this.params,
  });
}

/// 解析 `comp-call speedtest targets` 的输出（targets.json 原文）。
/// JSON 不合法时返回空列表，由页面提示。
List<SpeedPreset> parseSpeedTargets(String text) {
  final out = <SpeedPreset>[];
  try {
    final root = jsonDecode(text);
    final arr = root is Map ? root['targets'] : null;
    if (arr is! List) return const [];
    for (final e in arr) {
      if (e is! Map) continue;
      final id = (e['id'] ?? '').toString();
      final kind = (e['kind'] ?? '').toString();
      if (id.isEmpty || !const ['speed', 'web', 'game'].contains(kind)) {
        continue;
      }
      final p = e['params'];
      out.add(
        SpeedPreset(
          id: id,
          kind: kind,
          name: (e['name'] ?? id).toString(),
          desc: (e['desc'] ?? '').toString(),
          params: p is Map ? Map<String, dynamic>.from(p) : <String, dynamic>{},
        ),
      );
    }
  } catch (_) {
    return const [];
  }
  return out;
}

/// 一次测速任务的状态快照（job JSON，字段见 engine.py cmd_prep / cmd_run）。
class SpeedJob {
  final String job;
  final String kind;
  final String name;
  final String status; // running / done / error / canceled
  final String phase;
  final String error; // E_* 错误码（status=error/canceled 时）
  final String errorText;
  final int durationMs;
  final Map<String, dynamic> target;
  final Map<String, dynamic> metrics;
  final List<Map<String, dynamic>> samples;
  final String verdictLevel; // ok / warn / fail / info
  final String verdictText;

  const SpeedJob({
    required this.job,
    required this.kind,
    required this.name,
    required this.status,
    required this.phase,
    required this.error,
    required this.errorText,
    required this.durationMs,
    required this.target,
    required this.metrics,
    required this.samples,
    required this.verdictLevel,
    required this.verdictText,
  });

  bool get running => status == 'running';
  bool get done => status == 'done';
  bool get canceled => status == 'canceled';
  bool get failed => status == 'error';

  /// 错误的人话说明（无错误返回空串）。
  String get humanError {
    if (status == 'done') return '';
    if (error.isEmpty && errorText.isEmpty) return '';
    return speedErrText(error, fallback: errorText);
  }

  static SpeedJob? parse(String text) {
    try {
      final m = jsonDecode(text.trim());
      if (m is! Map) return null;
      final v = m['verdict'];
      final verdict = v is Map
          ? Map<String, dynamic>.from(v)
          : const <String, dynamic>{};
      final rawMetrics = m['metrics'];
      final metrics = rawMetrics is Map
          ? Map<String, dynamic>.from(rawMetrics)
          : <String, dynamic>{};
      final rawTarget = m['target'];
      final target = rawTarget is Map
          ? Map<String, dynamic>.from(rawTarget)
          : <String, dynamic>{};
      final samples = <Map<String, dynamic>>[];
      final rs = m['samples'];
      if (rs is List) {
        for (final e in rs) {
          if (e is Map) samples.add(Map<String, dynamic>.from(e));
        }
      }
      final jobId = (m['job'] ?? '').toString();
      final kind = (m['kind'] ?? '').toString();
      if (jobId.isEmpty || kind.isEmpty) return null;
      return SpeedJob(
        job: jobId,
        kind: kind,
        name: (m['name'] ?? '').toString(),
        status: (m['status'] ?? 'running').toString(),
        phase: (m['phase'] ?? '').toString(),
        error: (m['error'] ?? '').toString(),
        errorText: (m['error_text'] ?? '').toString(),
        durationMs: (m['duration_ms'] is num)
            ? (m['duration_ms'] as num).toInt()
            : 0,
        target: target,
        metrics: metrics,
        samples: samples,
        verdictLevel: (verdict['level'] ?? '').toString(),
        verdictText: (verdict['text'] ?? '').toString(),
      );
    } catch (_) {
      return null;
    }
  }
}

/// 自定义目标 → `j:` spec（engine prep 期望 `{kind,name,params}` 的 base64url JSON）。
String encodeSpeedSpec(Map<String, dynamic> target) {
  final raw = jsonEncode(target);
  return 'j:${base64Url.encode(utf8.encode(raw))}';
}

/// 从 cli.sh 的 `ERR=<code>\nMSG=<text>` 文本里拆出错误码与说明（没有就返回空）。
({String code, String text}) parseSpeedCliError(String msg) {
  String code = '';
  String text = '';
  for (final raw in msg.split('\n')) {
    final line = raw.trim();
    if (line.startsWith('ERR=')) {
      code = line.substring(4).trim();
    } else if (line.startsWith('MSG=')) {
      text = line.substring(4).trim();
    }
  }
  if (code.isEmpty && text.isEmpty) {
    final first = msg.trim().split('\n').first.trim();
    text = first;
  }
  return (code: code, text: text);
}

/// 本机保存的自定义目标（`speedtest_custom.json`，和 config.json 同目录）。
/// 文件结构：`{"version":1,"targets":[{"kind":"web","name":"…","params":{…}}]}`。
class SpeedCustomStore {
  final File file;
  SpeedCustomStore(this.file);

  factory SpeedCustomStore.defaultLocation() => SpeedCustomStore(
    File(
      '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}speedtest_custom.json',
    ),
  );

  static const int maxPerKind = 5;

  List<Map<String, dynamic>> load() {
    try {
      if (!file.existsSync()) return [];
      final root = jsonDecode(file.readAsStringSync());
      final arr = root is Map ? root['targets'] : null;
      if (arr is! List) return [];
      final out = <Map<String, dynamic>>[];
      for (final e in arr) {
        if (e is! Map) continue;
        final kind = (e['kind'] ?? '').toString();
        final params = e['params'];
        if (!const ['speed', 'web', 'game'].contains(kind) || params is! Map) {
          continue;
        }
        out.add(<String, dynamic>{
          'kind': kind,
          'name': (e['name'] ?? '').toString(),
          'params': Map<String, dynamic>.from(params),
        });
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  void save(List<Map<String, dynamic>> targets) {
    try {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        const JsonEncoder.withIndent('  ')
            .convert({'version': 1, 'targets': targets}),
      );
    } catch (_) {
      // 存档写不进去不影响测速本身，下次再存
    }
  }

  String _key(Map<String, dynamic> t) {
    final params = t['params'];
    final sorted = <String, dynamic>{};
    if (params is Map) {
      final keys = params.keys.map((e) => '$e').toList()..sort();
      for (final k in keys) {
        sorted[k] = params[k];
      }
    }
    return '${t['kind']}|${jsonEncode(sorted)}';
  }

  /// 记一条自定义目标（同目标去重并提到最前；每类最多 [maxPerKind] 条）。
  List<Map<String, dynamic>> add(Map<String, dynamic> target) {
    final list = load()..removeWhere((e) => _key(e) == _key(target));
    final kind = target['kind'];
    final sameKind = list.where((e) => e['kind'] == kind).toList();
    final over = sameKind.length >= maxPerKind ? sameKind.last : null;
    if (over != null) list.remove(over);
    list.insert(0, target);
    save(list);
    return list;
  }

  /// 删一条自定义目标（按 kind + target 内容匹配）。
  List<Map<String, dynamic>> remove(Map<String, dynamic> target) {
    final list = load()..removeWhere((e) => _key(e) == _key(target));
    save(list);
    return list;
  }
}

/// 跑一次 ctl 调用并把「超时 / 通道异常」转成 `(ok=false, code, text)` 的结果，页面好展示。
class SpeedCtlFailure implements Exception {
  final String code;
  final String text;
  const SpeedCtlFailure(this.code, this.text);

  factory SpeedCtlFailure.fromSsh(SshException e) {
    if (e.kind == 'timeout') {
      return const SpeedCtlFailure('E_CTL_TIMEOUT', '路由器响应超时（ctl 通道）');
    }
    return SpeedCtlFailure('E_CTL', 'ctl 通道异常：${e.message}');
  }

  @override
  String toString() => text;
}
