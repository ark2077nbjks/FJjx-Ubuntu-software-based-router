import 'dart:async';
import 'dart:convert';

import 'ssh_client.dart';

/// ctl 通道一次往返的结果。
class CtlResult {
  final String state; // done / error / running …
  final int exit; // exit code
  final String msg; // 文本输出（有的命令是 JSON 文本）
  final String cmd;

  const CtlResult({required this.state, required this.exit, required this.msg, this.cmd = ''});

  bool get ok => state == 'done' && exit == 0;
}

/// ctl 文件通道客户端：
/// 写 `/run/grayrouter/request`（`<rid> <cmd>`）→ 轮询 `/run/grayrouter/res/<rid>.json`。
///
/// 健壮性（2026-12-22 前端增强 F6）：
///  - 默认等待 30s（原 20s；ctl 是单线程队列，撞上 wifi 切换 / lease-apply 等长命令容易不够）
///  - 只读命令等待超时自动重试一次（新 rid）；写命令绝不自动重试（防重复执行）
///  - invoke 之间互斥串行（队列化），避免多请求同时写 request 文件互相覆盖、排队撞超时
class CtlClient {
  final SshClient ssh;
  CtlClient(this.ssh);

  static const Duration defaultTimeout = Duration(seconds: 30);

  /// 只读、可安全重试的 ctl 命令（按 command 第一个词匹配）。
  static const Set<String> readOnlyCommands = {
    'roles-get', 'wanfail-get', 'dev-list', 'dhcp-leases', 'lease-list', 'dev-names', 'wifi-scan',
    'snapshot-list', 'backup-list', 'opt-status', 'sqm-get', 'sqm-stats', 'limit-list',
    'traffic-now', 'traffic-summary', 'traffic-report', 'cron-get', 'comp-list', 'comp-detail',
    'time-status', 'diag', 'log-sources', 'log-tail', 'caps', 'docker-overview', 'docker-logs',
    'qqbot-catalog', 'qqbot-status', 'qqbot-backends', 'qqbot-backend-logs', 'qqbot-backups', 'qqbot-diag',
  };

  Future<void> _tail = Future<void>.value();

  static bool isReadOnly(String command) {
    final c = command.trim().split(RegExp(r'\s+')).first;
    return readOnlyCommands.contains(c);
  }

  /// 串行化：一次只让一个 invoke 在等结果（成功/异常都放行下一个）。
  Future<T> _serial<T>(Future<T> Function() action) async {
    final prev = _tail;
    final gate = Completer<void>();
    _tail = gate.future;
    await prev;
    try {
      return await action();
    } finally {
      gate.complete();
    }
  }

  /// [timeout] 不传 = 30s。只读命令超时会自动重试一次（新 rid）；写命令不重试。
  Future<CtlResult> invoke(String command, {Duration timeout = defaultTimeout}) {
    return _serial(() async {
      try {
        return await _invokeOnce(command, timeout);
      } on SshException catch (e) {
        if (e.kind == 'timeout' && isReadOnly(command)) {
          return _invokeOnce(command, timeout);
        }
        rethrow;
      }
    });
  }

  Future<CtlResult> _invokeOnce(String command, Duration timeout) async {
    final rid = 'app${DateTime.now().microsecondsSinceEpoch}';
    final w = await ssh.run(
      'printf \'%s\\n\' ${shellQuote('$rid $command')} > /run/grayrouter/request && echo __SENT__',
    );
    if (!w.out.contains('__SENT__')) {
      throw SshException('写入 ctl 请求失败：${w.err.trim()}', 'ctl');
    }

    final path = '/run/grayrouter/res/$rid.json';
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      final r = await ssh.run('cat $path 2>/dev/null || true');
      final t = r.out.trim();
      if (t.isEmpty) continue;
      try {
        final m = jsonDecode(t) as Map<String, dynamic>;
        final state = (m['state'] ?? '').toString();
        // ctl 先写一条 state=running 的占位结果，最终结果随后覆盖；继续等。
        if (state == 'running') continue;
        return CtlResult(
          state: state,
          exit: (m['exit'] is num) ? (m['exit'] as num).toInt() : -1,
          msg: (m['msg'] ?? '').toString(),
          cmd: (m['cmd'] ?? '').toString(),
        );
      } catch (_) {
        // 可能还没写完，继续等
      }
    }
    throw SshException('等待 ctl 结果超时（$command）', 'timeout');
  }
}
