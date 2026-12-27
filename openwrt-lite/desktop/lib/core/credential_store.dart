// 凭据存储薄封装：Windows 用凭据管理器（Credential Manager）；Android 用应用私有目录文件
// （应用沙箱内，仅本应用可读）。其它平台返回 false/null（由界面提示仅本次有效）。
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'config.dart';

final class _CredentialW extends Struct {
  @Uint32()
  external int flags;
  @Uint32()
  external int type;
  external Pointer<Utf16> targetName;
  external Pointer<Utf16> comment;
  @Uint64()
  external int lastWritten;
  @Uint32()
  external int credentialBlobSize;
  external Pointer<Uint8> credentialBlob;
  @Uint32()
  external int persist;
  @Uint32()
  external int attributeCount;
  external Pointer<Void> attributes;
  external Pointer<Utf16> targetAlias;
  external Pointer<Utf16> userName;
}

typedef _CredWriteWNative = Int32 Function(Pointer<_CredentialW>, Uint32);
typedef _CredWriteWDart = int Function(Pointer<_CredentialW>, int);
typedef _CredReadWNative = Int32 Function(Pointer<Utf16>, Uint32, Uint32, Pointer<Pointer<_CredentialW>>);
typedef _CredReadWDart = int Function(Pointer<Utf16>, int, int, Pointer<Pointer<_CredentialW>>);
typedef _CredDeleteWNative = Int32 Function(Pointer<Utf16>, Uint32, Uint32);
typedef _CredDeleteWDart = int Function(Pointer<Utf16>, int, int);
typedef _CredFreeNative = Void Function(Pointer<Void>);
typedef _CredFreeDart = void Function(Pointer<Void>);

class CredStore {
  static const int _credTypeGeneric = 1;
  static const int _credPersistLocalMachine = 2;

  static _CredWriteWDart? _write;
  static _CredReadWDart? _read;
  static _CredDeleteWDart? _delete;
  static _CredFreeDart? _free;
  static bool _tried = false;

  static bool get supported => Platform.isWindows || Platform.isAndroid;

  // ---------------- Android：应用私有目录文件（/data/.../files/credentials.json） ----------------

  static File _androidFile() => File('${AppConfig.dirPath}${Platform.pathSeparator}credentials.json');

  static Map<String, String> _androidLoad() {
    try {
      final f = _androidFile();
      if (!f.existsSync()) return {};
      final j = jsonDecode(f.readAsStringSync());
      if (j is Map) {
        return {for (final e in j.entries) '${e.key}': '${e.value}'};
      }
    } catch (_) {
      // 文件损坏时当空表（下次写入重建）
    }
    return {};
  }

  static bool _androidSave(Map<String, String> m) {
    try {
      final f = _androidFile();
      if (!f.parent.existsSync()) f.parent.createSync(recursive: true);
      f.writeAsStringSync(jsonEncode(m));
      return true;
    } catch (_) {
      return false;
    }
  }

  static bool _ensure() {
    if (Platform.isWindows == false) return false;
    if (_tried) return _write != null;
    _tried = true;
    try {
      final lib = DynamicLibrary.open('advapi32.dll');
      _write = lib.lookupFunction<_CredWriteWNative, _CredWriteWDart>('CredWriteW');
      _read = lib.lookupFunction<_CredReadWNative, _CredReadWDart>('CredReadW');
      _delete = lib.lookupFunction<_CredDeleteWNative, _CredDeleteWDart>('CredDeleteW');
      _free = lib.lookupFunction<_CredFreeNative, _CredFreeDart>('CredFree');
    } catch (_) {
      _write = null;
      _read = null;
      _delete = null;
      _free = null;
    }
    return _write != null;
  }

  /// 写入/更新一条通用凭据；成功返回 true。
  static bool write(String target, String secret) {
    if (Platform.isAndroid) {
      final m = _androidLoad();
      m[target] = secret;
      return _androidSave(m);
    }
    if (!_ensure()) return false;
    final targetPtr = target.toNativeUtf16();
    final userPtr = 'GrayRouterDesk'.toNativeUtf16();
    final blobBytes = utf8.encode(secret);
    final blobPtr = calloc<Uint8>(blobBytes.isEmpty ? 1 : blobBytes.length);
    final credPtr = calloc<_CredentialW>();
    try {
      for (var i = 0; i < blobBytes.length; i++) {
        (blobPtr + i).value = blobBytes[i];
      }
      credPtr.ref
        ..flags = 0
        ..type = _credTypeGeneric
        ..targetName = targetPtr
        ..comment = nullptr
        ..lastWritten = 0
        ..credentialBlobSize = blobBytes.length
        ..credentialBlob = blobPtr
        ..persist = _credPersistLocalMachine
        ..attributeCount = 0
        ..attributes = nullptr
        ..targetAlias = nullptr
        ..userName = userPtr;
      return _write!(credPtr, 0) != 0;
    } catch (_) {
      return false;
    } finally {
      calloc.free(credPtr);
      calloc.free(blobPtr);
      calloc.free(userPtr);
      calloc.free(targetPtr);
    }
  }

  /// 读取凭据；不存在或失败返回 null。
  static String? read(String target) {
    if (Platform.isAndroid) return _androidLoad()[target];
    if (!_ensure()) return null;
    final targetPtr = target.toNativeUtf16();
    final credPtrPtr = calloc<Pointer<_CredentialW>>();
    try {
      if (_read!(targetPtr, _credTypeGeneric, 0, credPtrPtr) == 0) return null;
      final ptr = credPtrPtr.value;
      if (ptr == nullptr) return null;
      try {
        final size = ptr.ref.credentialBlobSize;
        final blob = ptr.ref.credentialBlob;
        if (blob == nullptr || size <= 0) return '';
        final bytes = <int>[];
        for (var i = 0; i < size; i++) {
          bytes.add((blob + i).value);
        }
        return utf8.decode(bytes, allowMalformed: true);
      } finally {
        _free!(ptr.cast<Void>());
      }
    } catch (_) {
      return null;
    } finally {
      calloc.free(credPtrPtr);
      calloc.free(targetPtr);
    }
  }

  static void delete(String target) {
    if (Platform.isAndroid) {
      final m = _androidLoad();
      if (m.remove(target) != null) _androidSave(m);
      return;
    }
    if (!_ensure()) return;
    final targetPtr = target.toNativeUtf16();
    try {
      _delete!(targetPtr, _credTypeGeneric, 0);
    } catch (_) {
      // 不存在或删除失败都忽略
    } finally {
      calloc.free(targetPtr);
    }
  }

  /// 凭据键：同一个 user@host 共用一条（换地址/用户名互不影响）。
  static String keyFor(String user, String host) => 'GrayRouterDesk:$user@$host';
}
