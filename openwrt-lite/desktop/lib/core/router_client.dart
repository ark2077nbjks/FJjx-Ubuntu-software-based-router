// 传输层：Flutter 直接用 dartssh2（纯 Dart）连路由器，不依赖 PowerShell / ssh.exe / tar.exe。
// 只暴露一个接口 RouterClient；将来若上 rpcd/ubus（HTTP JSON-RPC），换一个实现即可。
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import 'models.dart';

/// 统一错误：kind = config | connection | fingerprint | auth | not-openwrt | remote | package
class RouterException implements Exception {
  final String message;
  final String kind;
  final int? code;
  const RouterException(this.message, {this.kind = 'remote', this.code});
  @override
  String toString() => message;
}

String _short(Object e) {
  final t = '$e'.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > 180 ? '${t.substring(0, 180)}…' : t;
}

/// 远程命令里的单引号安全转义：'a b' -> 'a'\''b'
String shellQuote(String s) => "'${s.replaceAll("'", "'\\''")}'";

class SshConnectOptions {
  final String host;
  final int port;
  final String user;
  final String? privateKeyPem;
  final String? passphrase;
  final String? password;
  final String knownFingerprint;

  const SshConnectOptions({
    required this.host,
    required this.port,
    required this.user,
    this.privateKeyPem,
    this.passphrase,
    this.password,
    this.knownFingerprint = '',
  });

  bool sameAs(SshConnectOptions o) =>
      host == o.host &&
      port == o.port &&
      user == o.user &&
      privateKeyPem == o.privateKeyPem &&
      passphrase == o.passphrase &&
      password == o.password &&
      knownFingerprint == o.knownFingerprint;
}

abstract class RouterClient {
  Future<ExecResult> exec(String command, {String? stdinText});

  /// 执行命令并返回 stdout 原始字节（0.7.2 配置导出用：tar.gz 二进制不能按文本解码）。
  Future<ExecBytes> execBytes(String command, {String? stdinText});

  Future<void> uploadBytes(String remotePath, List<int> bytes, {void Function(int sent, int total)? onProgress});
  Future<void> close();
}

/// 原始字节命令结果：stdout 不做任何编码转换。
class ExecBytes {
  final int code;
  final Uint8List out;
  final String err;
  const ExecBytes(this.code, this.out, this.err);

  bool get ok => code == 0;
  bool get gzip => out.length >= 2 && out[0] == 0x1f && out[1] == 0x8b;
}

class SshRouterClient implements RouterClient {
  SshConnectOptions _opts;
  final void Function(String fingerprint) onNewFingerprint;

  SSHClient? _client;
  String? _mismatch;
  String _trustedFp = '';
  Future<void> _tail = Future<void>.value();

  SshRouterClient(this._opts, {required this.onNewFingerprint});

  bool get isConnected => _client != null && !_client!.isClosed;

  Future<void> updateOptions(SshConnectOptions o) async {
    if (_opts.sameAs(o)) return;
    await _serial(() async {
      _opts = o;
      _trustedFp = '';
      await _drop();
    });
  }

  @override
  Future<void> close() => _serial(() async {
        await _drop();
      });

  Future<void> ensureConnected() => _serial(() async {
        await _ensure();
      });

  @override
  Future<ExecResult> exec(String command, {String? stdinText}) {
    return _serial(() async {
      await _ensure();
      return _run(command, stdinText);
    });
  }

  @override
  Future<ExecBytes> execBytes(String command, {String? stdinText}) {
    return _serial(() async {
      await _ensure();
      return _runBytes(command, stdinText);
    });
  }

  @override
  Future<void> uploadBytes(String remotePath, List<int> bytes, {void Function(int sent, int total)? onProgress}) {
    return _serial(() async {
      await _ensure();
      final client = _client!;
      SSHSession session;
      try {
        session = await client.execute('cat > $remotePath');
      } catch (e) {
        await _drop();
        throw RouterException('打开上传通道失败：${_short(e)}', kind: 'connection');
      }
      final outBuf = BytesBuilder(copy: false);
      final errBuf = BytesBuilder(copy: false);
      var sent = 0;
      final outDone = session.stdout.listen(outBuf.add).asFuture<void>();
      final errDone = session.stderr.listen(errBuf.add).asFuture<void>();
      try {
        const chunk = 32 * 1024;
        final chunks = <Uint8List>[];
        for (var i = 0; i < bytes.length; i += chunk) {
          final end = i + chunk < bytes.length ? i + chunk : bytes.length;
          chunks.add(Uint8List.fromList(bytes.sublist(i, end)));
        }
        await session.stdin.addStream(
          Stream<Uint8List>.fromIterable(chunks).map((c) {
            sent += c.length;
            onProgress?.call(sent, bytes.length);
            return c;
          }),
        );
        await session.stdin.close();
        await Future.wait([outDone, errDone, session.done]);
      } catch (e) {
        await _drop();
        throw RouterException('上传中断：${_short(e)}', kind: 'connection');
      }
      final code = session.exitCode ?? -1;
      if (code != 0) {
        final err = utf8.decode(errBuf.takeBytes(), allowMalformed: true).trim();
        throw RouterException('上传失败（rc=$code）：$err', kind: 'remote', code: code);
      }
    });
  }

  Future<T> _serial<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<void> _drop() async {
    final c = _client;
    _client = null;
    if (c != null) {
      try {
        await c.close();
      } catch (_) {
        // 关闭失败忽略
      }
    }
  }

  Future<void> _ensure() async {
    final existing = _client;
    if (existing != null && !existing.isClosed) return;
    await _drop();
    final o = _opts;
    if (o.host.trim().isEmpty) {
      throw const RouterException('未配置路由器地址', kind: 'config');
    }
    if (o.port <= 0 || o.port > 65535) {
      throw const RouterException('路由器端口无效（应为 1-65535）', kind: 'config');
    }

    SSHSocket socket;
    try {
      socket = await SSHSocket.connect(o.host, o.port, timeout: const Duration(seconds: 8));
    } catch (e) {
      throw RouterException(
        '无法连接 ${o.host}:${o.port}（${_short(e)}）。请检查电脑是否已连到该路由器、地址与端口是否正确。',
        kind: 'connection',
      );
    }

    var identities = <SSHKeyPair>[];
    final pem = o.privateKeyPem;
    if (pem != null && pem.trim().isNotEmpty) {
      try {
        identities = SSHKeyPair.fromPem(pem, o.passphrase);
      } catch (e) {
        socket.destroy();
        throw RouterException(
          '私钥解析失败（需要 OpenSSH 格式私钥，如 id_rsa / id_ed25519；有口令请填写口令）：${_short(e)}',
          kind: 'config',
        );
      }
    }
    final hasPassword = o.password != null && o.password!.isNotEmpty;
    if (identities.isEmpty && !hasPassword) {
      socket.destroy();
      throw const RouterException('没有可用的登录凭据：请填写私钥路径，或改用密码登录', kind: 'config');
    }

    _mismatch = null;
    final client = SSHClient(
      socket,
      username: o.user.trim().isEmpty ? 'root' : o.user.trim(),
      identities: identities.isEmpty ? null : identities,
      onPasswordRequest: hasPassword ? () => o.password : null,
      onVerifyHostKey: (type, fingerprint) {
        // dartssh2 传入的 fingerprint 已是 OpenSSH 风格字符串的 UTF-8 字节（SHA256:<base64>），直接解码即可
        var fp = utf8.decode(fingerprint, allowMalformed: true).trim();
        if (fp.isEmpty) fp = 'SHA256:${base64.encode(fingerprint).replaceAll('=', '')}';
        final configured = o.knownFingerprint.trim();
        final known = configured.isNotEmpty ? configured : _trustedFp;
        if (known.isEmpty) {
          // TOFU：首次连接自动信任并交给上层持久化；本连接生命周期内也按已信任处理
          _trustedFp = fp;
          onNewFingerprint(fp);
          return true;
        }
        if (known == fp) return true;
        _mismatch = fp;
        return false;
      },
    );

    try {
      await client.authenticated.timeout(const Duration(seconds: 15));
    } catch (e) {
      try {
        await client.close();
      } catch (_) {
        // 忽略
      }
      if (_mismatch != null) {
        throw RouterException(
          '主机密钥指纹已变化（路由器可能重刷过，也可能存在中间人攻击）。\n新指纹：$_mismatch\n确认安全后到「设置 → 重置信任指纹」再连接。',
          kind: 'fingerprint',
        );
      }
      throw RouterException(
        'SSH 登录失败（${_short(e)}）。请检查用户名、私钥/密码是否正确，以及路由器 dropbear 是否允许该登录方式。',
        kind: 'auth',
      );
    }
    _client = client;
  }

  Future<ExecResult> _run(String command, String? stdinText) async {
    final b = await _runBytes(command, stdinText);
    return ExecResult(
      b.code,
      utf8.decode(b.out, allowMalformed: true),
      b.err,
    );
  }

  Future<ExecBytes> _runBytes(String command, String? stdinText) async {
    final client = _client;
    if (client == null) {
      throw const RouterException('尚未连接路由器', kind: 'connection');
    }
    SSHSession session;
    try {
      session = await client.execute(command);
    } catch (e) {
      await _drop();
      throw RouterException('执行远端命令失败：${_short(e)}', kind: 'connection');
    }
    final outBuf = BytesBuilder(copy: false);
    final errBuf = BytesBuilder(copy: false);
    final outDone = session.stdout.listen(outBuf.add).asFuture<void>();
    final errDone = session.stderr.listen(errBuf.add).asFuture<void>();
    try {
      if (stdinText != null) {
        session.stdin.add(utf8.encode(stdinText));
      }
      await session.stdin.close();
      await Future.wait([outDone, errDone, session.done]);
    } catch (e) {
      await _drop();
      throw RouterException('连接中断：${_short(e)}', kind: 'connection');
    }
    final code = session.exitCode ?? -1;
    return ExecBytes(code, outBuf.takeBytes(), utf8.decode(errBuf.takeBytes(), allowMalformed: true));
  }
}

/// 从命令输出里截取 JSON 对象（容忍前后空白/杂行）。
Map<String, dynamic>? tryDecodeJsonObject(String out) {
  final t = out.trim();
  if (t.isEmpty) return null;
  final i = t.indexOf('{');
  final j = t.lastIndexOf('}');
  if (i < 0 || j <= i) return null;
  try {
    final v = jsonDecode(t.substring(i, j + 1));
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return v.cast<String, dynamic>();
  } catch (_) {
    // 非 JSON
  }
  return null;
}

/// 从命令输出里截取 JSON 数组。
List<Map<String, dynamic>>? tryDecodeJsonArray(String out) {
  final t = out.trim();
  if (t.isEmpty) return null;
  final i = t.indexOf('[');
  final j = t.lastIndexOf(']');
  if (i < 0 || j <= i) return null;
  try {
    final v = jsonDecode(t.substring(i, j + 1));
    if (v is List) {
      return v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList(growable: false);
    }
  } catch (_) {
    // 非 JSON
  }
  return null;
}
