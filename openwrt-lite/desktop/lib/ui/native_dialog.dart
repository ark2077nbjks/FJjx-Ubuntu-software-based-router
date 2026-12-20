// Windows 原生打开/保存文件对话框（comdlg32 GetOpenFileNameW / GetSaveFileNameW）。
// 0.7.2 配置导出/导入用；不走 file_selector 插件（其 Windows 构建需要系统开发者模式/符号链接）。
// 仅 Windows 生效；其它平台返回 null（界面提示手动操作）。
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

final class _OpenFileNameW extends Struct {
  @Uint32()
  external int lStructSize; // 0

  @Uint32()
  // ignore: unused_field
  external int _pad0; // 4（对齐）

  external Pointer<Void> hwndOwner; // 8
  external Pointer<Void> hInstance; // 16
  external Pointer<Utf16> lpstrFilter; // 24
  external Pointer<Void> lpstrCustomFilter; // 32

  @Uint32()
  external int nMaxCustFilter; // 40

  @Uint32()
  external int nFilterIndex; // 44

  external Pointer<Utf16> lpstrFile; // 48

  @Uint32()
  external int nMaxFile; // 56

  external Pointer<Void> lpstrFileTitle; // 60

  @Uint32()
  external int nMaxFileTitle; // 68

  external Pointer<Utf16> lpstrInitialDir; // 72
  external Pointer<Utf16> lpstrTitle; // 80

  @Uint32()
  external int flags; // 88

  @Uint16()
  external int nFileOffset; // 92

  @Uint16()
  external int nFileExtension; // 94

  external Pointer<Utf16> lpstrDefExt; // 96
  external Pointer<Void> custData; // 104
  external Pointer<Void> lpfnHook; // 112
  external Pointer<Utf16> lpTemplateName; // 120
  external Pointer<Void> pvReserved; // 128

  @Uint32()
  external int dwReserved; // 136

  @Uint32()
  external int flagsEx; // 140
}

typedef _GetFileNameNative = Int32 Function(Pointer<_OpenFileNameW>);
typedef _GetFileNameDart = int Function(Pointer<_OpenFileNameW>);

class NativeFilePicker {
  static const int _ofnOverwritePrompt = 0x2;
  static const int _ofnHideReadOnly = 0x4;
  static const int _ofnPathMustExist = 0x800;
  static const int _ofnFileMustExist = 0x1000;

  static bool get supported => Platform.isWindows;

  static (Pointer<_OpenFileNameW>, Pointer<Uint16>) _alloc({
    required Pointer<Utf16> filter,
    required Pointer<Utf16> title,
    required int maxFile,
    required int flags,
    Pointer<Utf16>? initialDir,
    Pointer<Utf16>? defaultName,
  }) {
    final p = calloc<_OpenFileNameW>();
    final buf = calloc<Uint16>(maxFile);
    final ofn = p.ref;
    ofn.lStructSize = sizeOf<_OpenFileNameW>();
    ofn.hwndOwner = nullptr;
    ofn.hInstance = nullptr;
    ofn.lpstrFilter = filter;
    ofn.lpstrCustomFilter = nullptr;
    ofn.nMaxCustFilter = 0;
    ofn.nFilterIndex = 1;
    ofn.lpstrFile = buf.cast<Utf16>();
    ofn.nMaxFile = maxFile;
    ofn.lpstrFileTitle = nullptr;
    ofn.nMaxFileTitle = 0;
    ofn.lpstrInitialDir = initialDir ?? nullptr;
    ofn.lpstrTitle = title;
    ofn.flags = flags;
    ofn.nFileOffset = 0;
    ofn.nFileExtension = 0;
    ofn.lpstrDefExt = defaultName ?? nullptr;
    ofn.custData = nullptr;
    ofn.lpfnHook = nullptr;
    ofn.lpTemplateName = nullptr;
    ofn.pvReserved = nullptr;
    ofn.dwReserved = 0;
    ofn.flagsEx = 0;
    return (p, buf);
  }

  /// 打开文件：返回选中路径；取消/不支持返回 null。
  static String? openFile({
    required String filter,
    String title = '打开',
  }) {
    if (!supported) return null;
    final lib = DynamicLibrary.open('comdlg32.dll');
    final fn = lib
        .lookupFunction<_GetFileNameNative, _GetFileNameDart>('GetOpenFileNameW');
    final filterP = filter.toNativeUtf16();
    final titleP = title.toNativeUtf16();
    final (p, buf) = _alloc(
      filter: filterP,
      title: titleP,
      maxFile: 32768,
      flags: _ofnFileMustExist | _ofnPathMustExist | _ofnHideReadOnly,
    );
    try {
      if (fn(p) == 0) return null;
      return buf.cast<Utf16>().toDartString();
    } finally {
      calloc.free(p);
      calloc.free(buf);
      calloc.free(filterP);
      calloc.free(titleP);
    }
  }

  /// 保存文件：返回目标路径；取消/不支持返回 null。
  static String? saveFile({
    required String filter,
    required String defaultName,
    String title = '保存',
  }) {
    if (!supported) return null;
    final lib = DynamicLibrary.open('comdlg32.dll');
    final fn = lib
        .lookupFunction<_GetFileNameNative, _GetFileNameDart>('GetSaveFileNameW');
    final filterP = filter.toNativeUtf16();
    final titleP = title.toNativeUtf16();
    final nameP = defaultName.toNativeUtf16();
    final (p, buf) = _alloc(
      filter: filterP,
      title: titleP,
      maxFile: 32768,
      flags: _ofnOverwritePrompt | _ofnPathMustExist | _ofnHideReadOnly,
      defaultName: nameP,
    );
    // 预填默认文件名。
    final units = defaultName.codeUnits;
    for (var i = 0; i < units.length; i++) {
      buf[i] = units[i];
    }
    buf[units.length] = 0;
    try {
      if (fn(p) == 0) return null;
      return buf.cast<Utf16>().toDartString();
    } finally {
      calloc.free(p);
      calloc.free(buf);
      calloc.free(filterP);
      calloc.free(titleP);
      calloc.free(nameP);
    }
  }
}
