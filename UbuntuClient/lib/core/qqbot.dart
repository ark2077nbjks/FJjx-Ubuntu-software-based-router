// QQBot 控制平面客户端：通用信封解析、一键安装并接入、状态轮询、名单保存、通俗错误提示。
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

/// 把后端错误转成一眼能看懂的提示；未知错误回退到服务端文案。
String plainError(String code, String msg) {
  const map = <String, String>{
    'E_IMAGE': '下载机器人程序失败，请检查网络后再试一次。',
    'E_ONEBOT_UNREACHABLE': '机器人程序还没准备好，请稍等几秒再试一次。',
    'E_NAPCAT_MULTI': '检测到多个 QQ 的历史记录：请先用手机 QQ 扫码登录要用的 QQ 号。',
    'E_TIMEOUT': '连接路由器超时，请确认已连上路由器后再试。',
    'E_SSH': '连接路由器超时，请确认已连上路由器后再试。',
    'E_COMPOSE': '启动机器人程序时出了点小问题，请稍后再试一次。',
    'E_NAPCAT': 'QQ 连接服务重启时出了点小问题，设置已还原，请稍后再试一次。',
    'E_PORT_CONFLICT': '管理端口被占用了，请在高级设置里换一个端口再安装。',
    'E_DISK': '路由器磁盘空间不够了，清理一些文件后再试。',
    'E_STATE': '机器人程序还在启动中，请稍等几秒再试。',
  };
  final mapped = map[code];
  if (mapped != null) return mapped;
  final m = msg.trim();
  if (m.isNotEmpty) return m;
  return '操作没有成功，请稍后再试一次。';
}

class QqListParse {
  final List<String> values;
  final String error;
  const QqListParse(this.values, this.error);
}

/// 解析页面输入的 QQ/群号：一行一个，也支持逗号、顿号、空格或分号分隔。
QqListParse parseQqList(String raw) {
  final out = <String>[];
  for (final part in raw.split(RegExp(r'[\s,，、;；]+'))) {
    final t = part.trim();
    if (t.isEmpty) continue;
    if (!RegExp(r'^\d{4,15}$').hasMatch(t)) {
      return QqListParse(const [], '“$t”不是正确的 QQ 号或群号（只能填数字）');
    }
    if (!out.contains(t)) out.add(t);
  }
  return QqListParse(out, '');
}

/// 只读/写命令分层超时。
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
  bool _polling = false;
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

  bool get _capsReady => _caps.contains('qqbot-catalog') && _caps.contains('qqbot-access-save');

  Future<bool> ensureCaps() async {
    if (_capsReady) {
      supported = true;
      return true;
    }
    if (state.hasCtl('qqbot-catalog') && state.hasCtl('qqbot-access-save')) {
      _caps.add('qqbot-catalog');
      _caps.add('qqbot-access-save');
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
    supported = _capsReady;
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
        error = plainError(st.code, st.msg);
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

  /// 仅拉状态（定时自动检测登录/连接用，轻量，不刷目录与备份）。
  Future<void> refreshStatusOnly() async {
    if (!state.connected || _polling || busy || loading) return;
    _polling = true;
    try {
      if (!await ensureCaps()) return;
      final st = await _ctl('qqbot-status');
      if (st.ok) {
        status = st.data;
        notifyListeners();
      }
    } finally {
      _polling = false;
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
        error = plainError(r.code, r.msg);
      }
    } catch (e) {
      error = '连接路由器时出了点问题，请稍后再试：$e';
    } finally {
      busy = false;
      busyText = '';
      notifyListeners();
    }
    return ok;
  }

  /// 一键安装并启动 QQ 机器人：拉镜像 → 建容器 → 自动补齐对接 → 绑定 QQ → 迁移配置 → 重启验证。
  Future<bool> installAndConnect(Map<String, dynamic> params) async {
    if (busy) return false;
    busy = true;
    busyText = '正在下载机器人程序（约 2–5 分钟，只做一次）…';
    error = '';
    notice = '';
    notifyListeners();
    try {
      if (!await ensureCaps()) {
        error = '路由器脚本包版本偏旧，请先升级脚本包后再试。';
        return false;
      }
      final backendId = '${params['backendId'] ?? 'astrbot'}';
      final tag = '${params['imageTag'] ?? 'v4.30.5'}';
      final pr = await state.ssh.run('/opt/grayrouter/bin/grayrouter-qqbot.sh pull-image $backendId $tag',
          timeout: const Duration(seconds: 620));
      final pull = parseQqbotText(pr.out);
      if (!pull.ok) {
        error = plainError(pull.code, pull.msg);
        return false;
      }
      busyText = '正在安装并启动机器人程序…';
      notifyListeners();
      final ins = await _ctl('qqbot-install ${b64urlJson(params)}', timeout: _tInstall);
      if (!ins.ok) {
        error = plainError(ins.code, ins.msg);
        return false;
      }
      busyText = '正在等待机器人程序启动（最多 60 秒）…';
      notifyListeners();
      var ready = false;
      for (var i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        final st = await _ctl('qqbot-status');
        if (st.ok) {
          status = st.data;
          final list = instances;
          if (list.isNotEmpty) {
            final w = list.first['webui'];
            final health = (w is Map) ? '${w['health']}' : '';
            if (health == 'ok' || health == 'degraded') {
              ready = true;
              break;
            }
            if (health == 'exited') break;
          }
          notifyListeners();
        }
      }
      if (!ready) {
        await refreshStatusOnly();
        error = '机器人程序启动得比平时久，请稍等片刻后点【一键连接】再试一次。';
        return false;
      }
      busyText = '正在自动接入 QQ（会短暂重启相关服务一次）…';
      notifyListeners();
      final iid = '${params['instanceId'] ?? 'astrbot'}';
      final con = await _ctl('qqbot-onebot-connect $iid', timeout: _tWrite);
      if (!con.ok) {
        error = plainError(con.code, con.msg);
        return false;
      }
      final m = con.data['message'];
      notice = (m is String && m.isNotEmpty) ? m : 'QQ 机器人已经装好。';
      busy = false;
      await refresh(quiet: true);
      return true;
    } catch (e) {
      error = '连接路由器时出了点问题，请稍后再试：$e';
      return false;
    } finally {
      busy = false;
      busyText = '';
      notifyListeners();
    }
  }

  Future<bool> control(String id, String action) =>
      _runBusy(action == 'restart' ? '正在重启机器人程序…' : action == 'stop' ? '正在停止机器人程序…' : '正在启动机器人程序…',
          () => _ctl('qqbot-backend-control $id $action', timeout: _tInstall));

  Future<bool> connectOneBot(String id, {bool auto = false}) => _runBusy(
      auto ? '检测到 QQ 已登录，正在自动接入（会短暂重启相关服务一次）…' : '正在自动连接 QQ（会短暂重启相关服务一次）…',
      () => _ctl('qqbot-onebot-connect $id', timeout: _tWrite));

  Future<bool> disconnectOneBot(String id) => _runBusy('正在断开 QQ 连接（会短暂重启 QQ 服务一次）…',
      () => _ctl('qqbot-onebot-disconnect $id', timeout: _tInstall));

  Future<bool> saveAccess(String id, Map<String, dynamic> values) => _runBusy('正在保存设置并重启机器人程序（约几秒）…',
      () => _ctl('qqbot-access-save $id ${b64urlJson(values)}', timeout: _tInstall));

  Future<bool> backup(String id) => _runBusy('正在备份机器人数据（短暂停止并恢复）…',
      () => _ctl('qqbot-backend-backup $id', timeout: const Duration(seconds: 90)));

  Future<bool> restore(String id, String name) => _runBusy('正在恢复备份（会自动重启相关服务）…',
      () => _ctl('qqbot-backend-restore $id $name', timeout: const Duration(seconds: 90)));

  Future<bool> remove(String id, {bool purge = false}) => _runBusy(purge ? '正在卸载并删除数据…' : '正在卸载（保留数据）…',
      () => _ctl('qqbot-backend-remove $id${purge ? ' purge' : ''}', timeout: _tWrite));

  Future<void> loadLogs(String id) async {
    final r = await _ctl('qqbot-backend-logs $id 160');
    if (r.ok) {
      logs = '${r.data['logs'] ?? ''}';
    } else {
      error = plainError(r.code, r.msg);
    }
    notifyListeners();
  }

  Future<void> loadDiag(String id) async {
    final r = await _ctl('qqbot-diag $id');
    if (r.ok) {
      diag = const JsonEncoder.withIndent('  ').convert(r.data);
    } else {
      error = plainError(r.code, r.msg);
    }
    notifyListeners();
  }
}
