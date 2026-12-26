/// Docker 管理数据模型、返回解析、表单校验与新建容器 payload 编码。
///
/// 脚本契约：`grayrouter-docker.sh` 输出单行 JSON：
/// `{"ok":bool,"code":"...","message":"...","data":{...}}`。
/// 写操作走 ctl 白名单（docker-action / docker-remove / docker-create / docker-image-rm），
/// 拉镜像走 SSH 直连 `grayrouter-docker.sh pull <image>`，不经 ctl。
library;

import 'dart:convert';

import 'ctl_client.dart';
import 'ssh_client.dart';

/// 一次 Docker 脚本/ctl 调用的归一化结果（所有 code 原样保留，供 UI 与测试判断）。
class DockerApiResult {
  final bool ok;
  final String code;
  final String message;
  final Map<String, dynamic> data;

  const DockerApiResult({
    required this.ok,
    required this.code,
    required this.message,
    this.data = const <String, dynamic>{},
  });

  factory DockerApiResult.fail(String code, String message) =>
      DockerApiResult(ok: false, code: code, message: shortenForMessage(message, 300));

  factory DockerApiResult.success([Map<String, dynamic> data = const <String, dynamic>{}]) =>
      DockerApiResult(ok: true, code: 'OK', message: '', data: data);

  /// 解析脚本 envelope；不是合法 envelope 返回 null（由调用方映射成 E_PROTOCOL）。
  static DockerApiResult? parseEnvelope(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    try {
      final v = jsonDecode(t);
      if (v is! Map || v['ok'] is! bool) return null;
      final m = v.cast<String, dynamic>();
      final ok = m['ok'] == true;
      final rawCode = m['code'];
      final code = rawCode is String && rawCode.trim().isNotEmpty ? rawCode.trim() : (ok ? 'OK' : 'E_PROTOCOL');
      final rawMsg = m['message'];
      final message = rawMsg is String ? rawMsg.trim() : '';
      final rawData = m['data'];
      final data = rawData is Map ? rawData.cast<String, dynamic>() : <String, dynamic>{};
      return DockerApiResult(ok: ok, code: code, message: message, data: data);
    } catch (_) {
      return null;
    }
  }

  /// ctl 通道结果 → Docker 结果。旧脚本包（unknown）明确标 E_UNSUPPORTED。
  static DockerApiResult fromCtl(CtlResult r) {
    if (r.state == 'unknown') {
      final m = r.msg.trim();
      return DockerApiResult.fail('E_UNSUPPORTED', m.isNotEmpty ? m : '当前脚本包没有 Docker 管理（需升级脚本包）');
    }
    final env = parseEnvelope(r.msg);
    if (env != null) return env;
    final raw = shortenForMessage(r.msg.trim(), 240);
    if (raw.isEmpty) {
      return DockerApiResult.fail('E_PROTOCOL', 'Docker 返回空响应（${r.state}/${r.exit}）');
    }
    return DockerApiResult.fail('E_PROTOCOL', 'Docker 返回格式异常：$raw');
  }

  /// SSH 直连脚本结果（pull）→ Docker 结果。优先解析 stdout，再解析 stderr。
  static DockerApiResult fromSsh(SshResult r, {String fallbackCode = 'E_PULL_FAILED'}) {
    final out = r.out.trim();
    final err = r.err.trim();
    final env = parseEnvelope(out) ?? parseEnvelope(err);
    if (env != null) {
      if (r.code == 0 && !env.ok) {
        return DockerApiResult.fail(fallbackCode, env.message.isNotEmpty ? env.message : '命令失败');
      }
      return env;
    }
    if (r.code == 0) {
      // 拉取脚本成功时一定输出 envelope；没有则视为异常但保持成功语义由调用方决定。
      return DockerApiResult.success();
    }
    final raw = shortenForMessage(out.isNotEmpty ? out : err, 240);
    return DockerApiResult.fail(fallbackCode, raw.isNotEmpty ? raw : '命令失败（退出码 ${r.code}）');
  }
}

String shortenForMessage(String text, [int max = 240]) {
  var s = text.replaceAll('\x00', '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s.length > max) s = '${s.substring(0, max - 1)}…';
  return s;
}

List<Map<String, dynamic>> _mapList(Object? raw) {
  if (raw is! List) return const [];
  return raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList(growable: false);
}

List<String> _stringList(Object? raw) {
  if (raw is! List) return const [];
  return raw.map((e) => e?.toString() ?? '').toList(growable: false);
}

String _str(Object? raw) => raw?.toString() ?? '';

class DockerMount {
  final String type;
  final String source;
  final String destination;
  final bool rw;

  const DockerMount({
    required this.type,
    required this.source,
    required this.destination,
    required this.rw,
  });

  factory DockerMount.fromJson(Map<String, dynamic> json) => DockerMount(
        type: _str(json['type']),
        source: _str(json['source']),
        destination: _str(json['destination']),
        rw: json['rw'] != false,
      );
}

class DockerContainer {
  final String name;
  final String image;
  final String state;
  final String status;
  final bool running;
  final String restartPolicy;
  final String networkMode;
  final List<String> ports;
  final List<DockerMount> mounts;
  final bool managed;

  const DockerContainer({
    required this.name,
    required this.image,
    required this.state,
    required this.status,
    required this.running,
    required this.restartPolicy,
    required this.networkMode,
    required this.ports,
    required this.mounts,
    required this.managed,
  });

  bool get isRunning => running || state == 'running';

  factory DockerContainer.fromJson(Map<String, dynamic> json) => DockerContainer(
        name: _str(json['name']),
        image: _str(json['image']),
        state: _str(json['state']),
        status: _str(json['status']),
        running: json['running'] == true,
        restartPolicy: _str(json['restartPolicy']),
        networkMode: _str(json['networkMode']),
        ports: _stringList(json['ports']),
        mounts: _mapList(json['mounts']).map(DockerMount.fromJson).toList(growable: false),
        managed: json['managed'] == true,
      );
}

class DockerImage {
  final String repository;
  final String tag;
  final String id;
  final String size;

  const DockerImage({
    required this.repository,
    required this.tag,
    required this.id,
    required this.size,
  });

  bool get _repoUnknown => repository.isEmpty || repository == '<none>';
  bool get _tagUnknown => tag.isEmpty || tag == '<none>';

  /// 页面展示用：dangling 镜像直接显示短 ID，普通镜像显示 repo:tag。
  String get displayRef {
    if (_repoUnknown) return id.isEmpty ? '<none>' : id;
    if (_tagUnknown) return repository;
    return '$repository:$tag';
  }

  /// 删除时传给脚本的引用：dangling / 无 tag 用 ID，避免 `repo:<none>`。
  String get removeRef {
    if (_repoUnknown || _tagUnknown) return id.isNotEmpty ? id : displayRef;
    return '$repository:$tag';
  }

  factory DockerImage.fromJson(Map<String, dynamic> json) => DockerImage(
        repository: _str(json['repository']),
        tag: _str(json['tag']),
        id: _str(json['id']),
        size: _str(json['size']),
      );
}

class DockerDisk {
  final String type;
  final String totalCount;
  final String active;
  final String size;
  final String reclaimable;

  const DockerDisk({
    required this.type,
    required this.totalCount,
    required this.active,
    required this.size,
    required this.reclaimable,
  });

  factory DockerDisk.fromJson(Map<String, dynamic> json) => DockerDisk(
        type: _str(json['type']),
        totalCount: _str(json['totalCount']),
        active: _str(json['active']),
        size: _str(json['size']),
        reclaimable: _str(json['reclaimable']),
      );
}

/// docker-overview 的解析结果；脚本已限制容器 80 / 镜像 100，truncated 表示还有省略项。
class DockerOverview {
  final List<DockerContainer> containers;
  final List<DockerImage> images;
  final List<DockerDisk> disk;
  final bool truncated;

  const DockerOverview({
    required this.containers,
    required this.images,
    required this.disk,
    required this.truncated,
  });

  factory DockerOverview.fromData(Map<String, dynamic> data) => DockerOverview(
        containers: _mapList(data['containers']).map(DockerContainer.fromJson).toList(growable: false),
        images: _mapList(data['images']).map(DockerImage.fromJson).toList(growable: false),
        disk: _mapList(data['disk']).map(DockerDisk.fromJson).toList(growable: false),
        truncated: data['truncated'] == true,
      );
}

class DockerCreateSpec {
  final String name;
  final String image;
  final String restart;
  final String network;
  final List<String> ports;
  final List<String> env;
  final List<String> volumes;
  final bool start;

  const DockerCreateSpec({
    required this.name,
    required this.image,
    this.restart = 'unless-stopped',
    this.network = 'bridge',
    this.ports = const [],
    this.env = const [],
    this.volumes = const [],
    this.start = true,
  });

  Map<String, dynamic> toJson() => {
        'v': 1,
        'name': name,
        'image': image,
        'restart': restart,
        'network': network,
        'ports': ports,
        'env': env,
        'volumes': volumes,
        'start': start,
      };

  /// 与脚本 `parse_create_payload` 的 4096 字节原始 JSON 上限一致。
  int get payloadBytes => utf8.encode(jsonEncode(toJson())).length;

  /// base64url(JSON) 去掉 padding（ctl 白名单只允许 A-Za-z0-9_-）。
  String encodeToken() => base64Url.encode(utf8.encode(jsonEncode(toJson()))).replaceAll('=', '');
}

final RegExp _dockerNameRe = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}$');
final RegExp _dockerImageRe = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._/:@-]{0,200}$');
final RegExp _dockerPortRe = RegExp(r'^(\d{1,5}):(\d{1,5})(/(tcp|udp))?$');
final RegExp _dockerEnvRe = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*=.*$');

String? validateDockerName(String raw) {
  final v = raw.trim();
  if (v.isEmpty) return '请填写容器名';
  if (!_dockerNameRe.hasMatch(v)) return '容器名需字母或数字开头，只允许字母、数字、_ . -（1–64 位）';
  return null;
}

String? validateDockerImage(String raw) {
  final v = raw.trim();
  if (v.isEmpty) return '请填写镜像名';
  if (!_dockerImageRe.hasMatch(v)) return '镜像名需字母或数字开头，只允许字母、数字、. _ / : @ -（最长 201 位）';
  return null;
}

String? validateDockerPort(String raw) {
  final v = raw.trim();
  if (v.isEmpty) return '端口映射为空';
  if (v.length > 32) return '端口映射过长';
  final m = _dockerPortRe.firstMatch(v);
  if (m == null) return '格式应为 主机端口:容器端口[/tcp|/udp]，如 18080:80/tcp';
  final hostPort = int.tryParse(m.group(1)!) ?? 0;
  final containerPort = int.tryParse(m.group(2)!) ?? 0;
  if (hostPort < 1 || hostPort > 65535 || containerPort < 1 || containerPort > 65535) {
    return '端口需在 1–65535 之间';
  }
  return null;
}

String? validateDockerEnv(String raw) {
  final v = raw.trim();
  if (v.isEmpty) return '环境变量为空';
  if (v.length > 512) return '环境变量过长（≤512 字符）';
  if (!_dockerEnvRe.hasMatch(v) || v.contains('\n') || v.contains('\x00')) {
    return '格式应为 KEY=VALUE（KEY 用字母、数字、下划线，不能以数字开头）';
  }
  return null;
}

String? validateDockerVolume(String raw) {
  final v = raw.trim();
  if (v.isEmpty) return '挂载为空';
  if (v.length > 400) return '挂载路径过长';
  if (v.contains('\n') || v.contains('\x00')) return '挂载路径包含非法字符';
  final parts = v.split(':');
  if (parts.length < 2 || parts.length > 3) {
    return '格式应为 主机目录:容器目录[:ro]，如 /home/zy-star/stacks/app/data:/data';
  }
  final src = parts[0];
  final dst = parts[1];
  final mode = parts.length == 3 ? parts[2] : '';
  if (mode != '' && mode != 'ro' && mode != 'rw') return '挂载选项只允许 ro / rw';
  if (!src.startsWith('/') || !dst.startsWith('/')) return '主机目录和容器目录都要用绝对路径';
  if (src.split('/').contains('..') || dst.split('/').contains('..')) return '挂载路径不允许包含 ..';
  return null;
}

/// 把多行输入切成去空行后的列表；空列表返回空。
List<String> splitDockerLines(String text) =>
    text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList(growable: false);
