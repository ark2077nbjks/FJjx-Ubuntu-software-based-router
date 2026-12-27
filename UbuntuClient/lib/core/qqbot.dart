// QQBot 控制平面客户端：caps 门禁、纯 JSON 信封解析、超时表与两段安装（SSH 直连拉镜像 + ctl 快速安装 + 轮询）。
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'app_state.dart';

class QqbotResult {
  final bool ok;
  final String code;
  final String msg;
  final Map<String, dynamic> data;
  final int revision;
  const QqbotResult({required this.ok, this.code = '', this.msg = '', this.data = const {}, this.revision = 0});

  factory QqbotResult.fail(String code, String msg) => QqbotResult(ok: false, code: code, msg: msg);

  Map<String, dynamic> toJson() => {'ok': ok, 'code': code, 'msg': msg, 'data': data, 'revision': revision};
}

QqbotResult parseQqbotText(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return QqbotResult.fail('E_EMPTY', '路由器返回空响应');
  try {
    final m = jsonDecode(t);
    if (m is Map<String, dynamic>) {
      return QqbotResult(
        ok: m['ok'] == true,
        code: '${m['code'] ?? ''}',
        msg: '${m['msg'] ?? ''}',
        data: (m['data'] is Map) ? Map<String, dynamic>.from(m['data'] as Map) : <String, dynamic>{},
        revision: (m['revision'] is num) ? (m['revision'] as num).toInt() : 0,
      );
    }
  } catch (_) {}
  return QqbotResult.fail('E_BAD_RESP', t.length > 300 ? '${t.substring(0, 300)}…' : t);
}

String b64urlJson(Map<String, dynamic> obj) => base64Url.encode(utf8.encode(jsonEncode(obj))).replaceAll('=', '');

/// 只读/写命令分层超时（契约见方案 59 §3.2）。
const Duration _tRead = Duration(seconds: 20);
const Duration _tInstall = Duration(seconds: 45);
const Duration _tWrite = Duration(seconds: 60);

class QqbotController extends ChangeNotifier {
  final AppState state;
  QqbotController(this.state);

  final Set<String> _caps = {};
  bool checking = false;
  bool supported = false;
  bool loading = false;
  bool busy = false;
  String busyText = '';
  String error = '';
  String notice = '';
  List<Map<String, dynamic>> catalog = [];
  Map<String, dynamic> status = {};
  String logs = '';
  String diag = '';
  List<Map<String, dynamic>> backups = [];

  String get host => state.config.host.trim();
  List<Map<String, dynamic>> get instances {
    final raw = status['instances'];
    if (raw is List) return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    return const [];
  }

  Map<String, dynamic>? get napcat {
    final n = status['napcat'];
    return n is Map ? Map<String, dynamic>.from(n) : null;
  }

  Future<bool> ensureCaps() async {
    if (_caps.contains('qqbot-catalog')) {
      supported = true;
      return true;
    }
    if (state.hasCtl('qqbot-catalog')) {
      _caps.add('qqbot-catalog');
      supported = true;
      return true;
    }
    checking = true;
    notifyListeners();
    try {
      final r = await state.ctl.invoke('caps', timeout: const Duration(seconds: 10));
      if (r.ok) {
        for (final line in r.msg.split('\n')) {
          final t = line.trim();
          if (t.startsWith('CAP=')) _caps.add(t.substring(4).trim());
        }
      }
    } catch (_) {}
    supported = _caps.contains('qqbot-catalog');
    checking = false;
    notifyListeners();
    return supported;
  }

  Future<QqbotResult> _ctl(String cmd, {Duration timeout = _tRead}) async {
    try {
      final r = await state.ctl.invoke(cmd, timeout: timeout);
      return parseQqbotText(r.msg);
    } catch (e) {
      return QqbotResult.fail(e.toString().contains('超时') ? 'E_TIMEOUT' : 'E_SSH', '$e');
    }
  }

  Future<void> refresh({bool quiet = false}) async {
    if (!state.connected) return;
    if (!quiet) {
      loading = true;
      notifyListeners();
    }
    try {
      if (!await ensureCaps()) return;
      final cat = await _ctl('qqbot-catalog');
      if (cat.ok) {
        final ms = cat.data['manifests'];
        if (ms is List) {
          catalog = ms.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
      }
      final st = await _ctl('qqbot-status');
      if (st.ok) {
        status = st.data;
        error = '';
      } else if (st.code != 'E_EMPTY') {
        error = '${st.code} ${st.msg}'.trim();
      }
      final bk = await _ctl('qqbot-backups');
      if (bk.ok && bk.data['backups'] is List) {
        backups = (bk.data['backups'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<bool> _runBusy(String text, Future<QqbotResult> Function() fn, {bool refreshAfter = true}) async {
    if (busy) return false;
    busy = true;
    busyText = text;
    error = '';
    notice = '';
    notifyListeners();
    var ok = false;
    try {
      final r = await fn();
      if (r.ok) {
        ok = true;
        notice = r.msg.isNotEmpty ? r.msg : '完成';
        final m = r.data['message'];
        if (m is String && m.isNotEmpty) notice = m;
        if (refreshAfter) {
          busy = false;
          await refresh(quiet: true);
        }
      } else {
        error = '${r.code} ${r.msg}'.trim();
      }
    } catch (e) {
      error = '$e';
    } finally {
      busy = false;
      busyText = '';
      notifyListeners();
    }
    return ok;
  }

  Future<bool> install(Map<String, dynamic> params) async {
    if (busy) return false;
    busy = true;
    busyText = '预检并拉取 AstrBot 镜像（最长约 10 分钟，可看日志）…';
    error = '';
    notice = '';
    notifyListeners();
    try {
      if (!await ensureCaps()) {
        error = '脚本包过旧，需要 1.59.0+';
        return false;
      }
      final tag = '${params['imageTag'] ?? 'v4.30.5'}';
      final pr = await state.ssh.run('/opt/grayrouter/bin/grayrouter-qqbot.sh pull-image astrbot $tag',
          timeout: const Duration(seconds: 620));
      final pull = parseQqbotText(pr.out);
      if (!pull.ok) {
        error = '拉镜像失败：${pull.code} ${pull.msg}'.trim();
        return false;
      }
      busyText = '创建并启动 AstrBot 容器（本地镜像，不等待健康）…';
      notifyListeners();
      final ins = await _ctl('qqbot-install ${b64urlJson(params)}', timeout: _tInstall);
      if (!ins.ok) {
        error = '${ins.code} ${ins.msg}'.trim();
        return false;
      }
      busyText = '等待 AstrBot 启动并探测 WebUI（最多 60 秒）…';
      notifyListeners();
      for (var i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        final st = await _ctl('qqbot-status');
        if (st.ok) {
          status = st.data;
          final list = instances;
          if (list.isNotEmpty) {
            final w = list.first['webui'];
            final health = (w is Map) ? '${w['health']}' : '';
            if (health == 'ok' || health == 'degraded' || health == 'exited') break;
            if (health == 'missing' && i >= 3) break;
          }
          notifyListeners();
        }
      }
      notice = 'AstrBot 已启动；请打开管理面板用日志初始密码登录并配置模型，再创建 OneBot v11 适配器。';
      await refresh(quiet: true);
      return true;
    } catch (e) {
      error = '$e';
      return false;
    } finally {
      busy = false;
      busyText = '';
      notifyListeners();
    }
  }

  Future<bool> control(String id, String action) =>
      _runBusy(action == 'restart' ? '重启 AstrBot…' : action == 'stop' ? '停止 AstrBot…' : '启动 AstrBot…',
          () => _ctl('qqbot-backend-control $id $action', timeout: _tInstall));

  Future<bool> connectOneBot(String id) => _runBusy('预检并连接 NapCat（会重启 NapCat 一次）…',
      () => _ctl('qqbot-onebot-connect $id', timeout: _tInstall));

  Future<bool> disconnectOneBot(String id) => _runBusy('断开 OneBot 并重启 NapCat 一次…',
      () => _ctl('qqbot-onebot-disconnect $id', timeout: _tInstall));

  Future<bool> backup(String id) => _runBusy('备份 AstrBot 数据（短暂停止并恢复）…',
      () => _ctl('qqbot-backend-backup $id', timeout: const Duration(seconds: 90)));

  Future<bool> restore(String id, String name) => _runBusy('恢复备份（将重启相关容器）…',
      () => _ctl('qqbot-backend-restore $id $name', timeout: const Duration(seconds: 90)));

  Future<bool> remove(String id, {bool purge = false}) => _runBusy(purge ? '卸载容器并删除数据…' : '卸载容器（保留数据）…',
      () => _ctl('qqbot-backend-remove $id${purge ? ' purge' : ''}', timeout: _tWrite));

  Future<void> loadLogs(String id) async {
    final r = await _ctl('qqbot-backend-logs $id 160');
    if (r.ok) {
      logs = '${r.data['logs'] ?? ''}';
    } else {
      error = '${r.code} ${r.msg}';
    }
    notifyListeners();
  }

  Future<void> loadDiag(String id) async {
    final r = await _ctl('qqbot-diag $id');
    if (r.ok) {
      diag = const JsonEncoder.withIndent('  ').convert(r.data);
    } else {
      error = '${r.code} ${r.msg}';
    }
    notifyListeners();
  }
}
