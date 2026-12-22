import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import 'known_hosts.dart';

/// 统一错误：kind = config | connection | auth | remote | timeout
class SshException implements Exception {
  final String message;
  final String kind;
  const SshException(this.message, [this.kind = 'remote']);
  @override
  String toString() => message;
}

/// 远端命令里的单引号安全转义：a'b -> 'a'\''b'
String shellQuote(String s) => "'${s.replaceAll("'", "'\\''")}'";

class SshResult {
  final int code;
  final String out;
  final String err;
  const SshResult(this.code, this.out, this.err);
  bool get ok => code == 0;
}

/// 主机指纹待确认（首见）或已变化（可能被中间人）。
class SshHostKeyIssue {
  final String host;
  final int port;
  final String type;
  final String fingerprint;
  final bool changed;
  const SshHostKeyIssue({
    required this.host,
    required this.port,
    required this.type,
    required this.fingerprint,
    this.changed = false,
  });
}

String _short(Object e) {
  final t = '$e'.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > 180 ? '${t.substring(0, 180)}…' : t;
}

/// 轻量 SSH 客户端（dartssh2）：只做「连接 + 执行一条命令」。
class SshClient {
  SSHClient? _client;

  /// 最近一次 connect 因主机指纹失败时的细节（首见 / 变更）。
  SshHostKeyIssue? hostKeyIssue;

  bool get connected => _client != null;

  Future<void> connect({
    required String host,
    int port = 22,
    required String user,
    String keyPath = '',
    String password = '',
  }) async {
    final h = host.trim();
    if (h.isEmpty) throw const SshException('未配置主机地址', 'config');
    if (port <= 0 || port > 65535) throw const SshException('端口无效（应为 1-65535）', 'config');
    if (user.trim().isEmpty) throw const SshException('未填写用户名', 'config');

    SSHSocket socket;
    try {
      socket = await SSHSocket.connect(h, port, timeout: const Duration(seconds: 8));
    } catch (e) {
      throw SshException('无法连接 $h:$port（${_short(e)}）。请检查电脑是否连到软路由、地址/端口是否正确。', 'connection');
    }

    var pem = '';
    if (keyPath.trim().isNotEmpty) {
      final f = File(keyPath.trim());
      if (!f.existsSync()) {
        socket.destroy();
        throw SshException('私钥文件不存在：$keyPath', 'config');
      }
      pem = f.readAsStringSync();
    } else {
      final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '';
      if (home.isNotEmpty) {
        for (final n in const ['id_ed25519', 'id_rsa', 'id_ecdsa']) {
          final f = File('$home/.ssh/$n');
          if (f.existsSync()) {
            pem = f.readAsStringSync();
            break;
          }
        }
      }
    }

    var identities = <SSHKeyPair>[];
    if (pem.trim().isNotEmpty) {
      try {
        identities = SSHKeyPair.fromPem(pem);
      } catch (e) {
        socket.destroy();
        throw SshException('私钥解析失败（需 OpenSSH 私钥，如 id_ed25519 / id_rsa）：${_short(e)}', 'config');
      }
    }
    final hasPassword = password.isNotEmpty;
    if (identities.isEmpty && !hasPassword) {
      socket.destroy();
      throw const SshException('没有可用凭据：请填私钥路径，或填密码', 'config');
    }

    hostKeyIssue = null;
    final knownFp = KnownHosts.lookup(h, port);
    String? seenFp;
    String? seenType;
    final client = SSHClient(
      socket,
      username: user.trim(),
      identities: identities.isEmpty ? null : identities,
      onPasswordRequest: hasPassword ? () => password : null,
      // TOFU：只在指纹与 known_hosts.json 记录一致时放行；首见/变更都由上层提示确认。
      onVerifyHostKeyBlob: (type, fingerprint, hostKey) {
        final fp = utf8.decode(fingerprint, allowMalformed: true);
        seenFp = fp;
        seenType = type;
        return checkHostKey(knownFp, fp) == HostKeyVerdict.ok;
      },
    );
    try {
      await client.authenticated.timeout(const Duration(seconds: 15));
    } catch (e) {
      try {
        await client.close();
      } catch (_) {}
      final fp = seenFp;
      if (fp != null) {
        if (knownFp == null) {
          hostKeyIssue = SshHostKeyIssue(host: h, port: port, type: seenType ?? '', fingerprint: fp);
          throw SshException('首次连接：这台主机的指纹是 $fp，确认信任后才会连接（防中间人）。', 'hostkey-new');
        }
        hostKeyIssue = SshHostKeyIssue(host: h, port: port, type: seenType ?? '', fingerprint: fp, changed: true);
        throw SshException('主机指纹变了！之前 $knownFp，现在 $fp —— 可能是中间人，或路由器重装过系统。如确认是重装：删除程序目录 known_hosts.json 里该主机条目后再连接。', 'hostkey-changed');
      }
      throw SshException('SSH 登录失败（${_short(e)}）。请检查用户名、私钥/密码是否正确。', 'auth');
    }
    _client = client;
  }

  Future<SshResult> run(String command, {Duration timeout = const Duration(seconds: 20)}) async {
    final client = _client;
    if (client == null) throw const SshException('尚未连接', 'connection');
    SSHSession session;
    try {
      session = await client.execute(command).timeout(timeout);
    } catch (e) {
      await _drop();
      throw SshException('执行远端命令失败：${_short(e)}', 'connection');
    }
    final outBuf = BytesBuilder(copy: false);
    final errBuf = BytesBuilder(copy: false);
    final outDone = session.stdout.listen(outBuf.add).asFuture<void>();
    final errDone = session.stderr.listen(errBuf.add).asFuture<void>();
    try {
      await session.stdin.close();
      await Future.wait([outDone, errDone, session.done]).timeout(timeout);
    } catch (e) {
      await _drop();
      throw SshException('命令超时或连接中断：${_short(e)}', 'timeout');
    }
    final code = session.exitCode ?? -1;
    return SshResult(
      code,
      utf8.decode(outBuf.takeBytes(), allowMalformed: true),
      utf8.decode(errBuf.takeBytes(), allowMalformed: true),
    );
  }

  Future<void> close() async {
    await _drop();
  }

  Future<void> _drop() async {
    final c = _client;
    _client = null;
    if (c != null) {
      try {
        await c.close();
      } catch (_) {}
    }
  }
}
