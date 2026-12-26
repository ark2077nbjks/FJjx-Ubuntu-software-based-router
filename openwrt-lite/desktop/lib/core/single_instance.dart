// 单实例（0.9.1.3）：Windows 会话级命名互斥体（Local\）+ 唤醒已运行窗口。
// 第二次启动：CreateMutexW 返回 ERROR_ALREADY_EXISTS → EnumWindows 按标题匹配并排除
// 当前进程 PID（Flutter runner 在 Dart main 之前就创建了同名窗口，不能只按标题找）→
// 最小化则 SW_RESTORE，否则 SW_SHOW → SetForegroundWindow → 新进程退出（main.dart 里 exit(0)）。
// 任何失败按“放行启动”处理（fail-open），不因单实例机制挡住主流程。
// 与 Ubuntu Soft Router 客户端（lib/core/single_instance.dart）同一套零依赖 Win32 FFI 做法。
import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _CreateMutexWNative = IntPtr Function(Pointer<Void> lpMutexAttributes, Int32 bInitialOwner, Pointer<Utf16> lpName);
typedef _CreateMutexWDart = int Function(Pointer<Void> lpMutexAttributes, int bInitialOwner, Pointer<Utf16> lpName);
typedef _GetLastErrorNative = Uint32 Function();
typedef _GetLastErrorDart = int Function();
typedef _SetLastErrorNative = Void Function(Uint32 dwErrCode);
typedef _SetLastErrorDart = void Function(int dwErrCode);
typedef _CloseHandleNative = Int32 Function(IntPtr hObject);
typedef _CloseHandleDart = int Function(int hObject);
typedef _EnumWindowsNative = Int32 Function(Pointer<Void> lpEnumFunc, IntPtr lParam);
typedef _EnumWindowsDart = int Function(Pointer<Void> lpEnumFunc, int lParam);
typedef _EnumWindowsProcNative = Int32 Function(IntPtr hWnd, IntPtr lParam);
typedef _GetWindowThreadProcessIdNative = Uint32 Function(IntPtr hWnd, Pointer<Uint32> lpdwProcessId);
typedef _GetWindowThreadProcessIdDart = int Function(int hWnd, Pointer<Uint32> lpdwProcessId);
typedef _GetWindowTextWNative = Int32 Function(IntPtr hWnd, Pointer<Uint16> lpString, Int32 nMaxCount);
typedef _GetWindowTextWDart = int Function(int hWnd, Pointer<Uint16> lpString, int nMaxCount);
typedef _IsIconicNative = Int32 Function(IntPtr hWnd);
typedef _IsIconicDart = int Function(int hWnd);
typedef _ShowWindowNative = Int32 Function(IntPtr hWnd, Int32 nCmdShow);
typedef _ShowWindowDart = int Function(int hWnd, int nCmdShow);
typedef _SetForegroundWindowNative = Int32 Function(IntPtr hWnd);
typedef _SetForegroundWindowDart = int Function(int hWnd);

class SingleInstance {
  /// `Local\` 前缀：同一登录会话内唯一，不跨用户/会话互相干扰。
  static const String defaultMutexName = r'Local\GrayRouterDesk.SingleInstance.v1';

  /// runner（windows/runner/main.cpp）与 window_manager 用的都是这个标题。
  static const String defaultWindowTitle = 'GrayRouter Desk';

  static const int _kErrorAlreadyExists = 183;
  static const int _kSwShow = 5;
  static const int _kSwRestore = 9;

  final String mutexName;
  final String windowTitle;

  /// true = 已有实例但窗口尚未就绪时，短轮询等它出现（冷启动竞态）；测试可关掉。
  final bool waitForWindow;

  int _handle = 0;

  SingleInstance({
    this.mutexName = defaultMutexName,
    this.windowTitle = defaultWindowTitle,
    this.waitForWindow = true,
  });

  bool get held => _handle != 0;

  /// 返回 true = 当前进程是唯一实例（或非 Windows / FFI 失败时的放行）；
  /// 返回 false = 已有实例，已尝试唤醒它的主窗口，当前进程应退出。
  Future<bool> tryAcquire() async {
    if (!Platform.isWindows) return true;
    if (_handle != 0) return true;

    final k32 = DynamicLibrary.open('kernel32.dll');
    final createMutex = k32.lookupFunction<_CreateMutexWNative, _CreateMutexWDart>('CreateMutexW');
    final getLastError = k32.lookupFunction<_GetLastErrorNative, _GetLastErrorDart>('GetLastError');
    final setLastError = k32.lookupFunction<_SetLastErrorNative, _SetLastErrorDart>('SetLastError');
    final closeHandle = k32.lookupFunction<_CloseHandleNative, _CloseHandleDart>('CloseHandle');

    final namePtr = mutexName.toNativeUtf16();
    try {
      setLastError(0);
      final h = createMutex(nullptr, 1, namePtr);
      final err = getLastError();
      if (h == 0) return true; // 互斥体创建失败：放行启动
      if (err == _kErrorAlreadyExists) {
        closeHandle(h);
        await _activateExistingWindow();
        return false;
      }
      _handle = h;
      return true;
    } finally {
      calloc.free(namePtr);
    }
  }

  Future<void> _activateExistingWindow() async {
    final user32 = DynamicLibrary.open('user32.dll');
    final isIconic = user32.lookupFunction<_IsIconicNative, _IsIconicDart>('IsIconic');
    final showWindow = user32.lookupFunction<_ShowWindowNative, _ShowWindowDart>('ShowWindow');
    final setForeground = user32.lookupFunction<_SetForegroundWindowNative, _SetForegroundWindowDart>('SetForegroundWindow');

    // 冷启动时第一实例的窗口可能还没建好：最多等约 2s，避免第二实例白退。
    final attempts = waitForWindow ? 50 : 1;
    for (var i = 0; i < attempts; i++) {
      final hwnd = _findExistingWindow(user32);
      if (hwnd != 0) {
        final minimized = isIconic(hwnd) != 0;
        showWindow(hwnd, minimized ? _kSwRestore : _kSwShow);
        setForeground(hwnd);
        return;
      }
      if (i + 1 < attempts) await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }

  /// 枚举顶层窗口：标题等于 [windowTitle] 且 PID 不是当前进程（排除 Flutter runner 在
  /// 第二实例里先行创建的同名窗口）。找不到返回 0。
  int _findExistingWindow(DynamicLibrary user32) {
    final enumWindows = user32.lookupFunction<_EnumWindowsNative, _EnumWindowsDart>('EnumWindows');
    final getWindowPid = user32.lookupFunction<_GetWindowThreadProcessIdNative, _GetWindowThreadProcessIdDart>('GetWindowThreadProcessId');
    final getWindowText = user32.lookupFunction<_GetWindowTextWNative, _GetWindowTextWDart>('GetWindowTextW');

    final pidPtr = calloc<Uint32>();
    final titleBuf = calloc<Uint16>(256);
    var found = 0;
    final currentPid = pid;
    final callback = NativeCallable<_EnumWindowsProcNative>.isolateLocal((int hwnd, int lParam) {
      pidPtr.value = 0;
      getWindowPid(hwnd, pidPtr);
      if (pidPtr.value == currentPid) return 1; // 跳过本进程自己的窗口
      final len = getWindowText(hwnd, titleBuf, 255);
      if (len <= 0) return 1;
      final text = titleBuf.cast<Utf16>().toDartString(length: len);
      if (text == windowTitle) {
        found = hwnd;
        return 0; // 找到即停止枚举
      }
      return 1;
    }, exceptionalReturn: 0);
    try {
      enumWindows(callback.nativeFunction.cast<Void>(), 0);
    } finally {
      callback.close();
      calloc.free(pidPtr);
      calloc.free(titleBuf);
    }
    return found;
  }

  /// 释放自己持有的互斥体句柄（正常退出时进程结束自动释放；单测用来复原）。
  void release() {
    if (_handle == 0) return;
    if (Platform.isWindows) {
      final k32 = DynamicLibrary.open('kernel32.dll');
      final closeHandle = k32.lookupFunction<_CloseHandleNative, _CloseHandleDart>('CloseHandle');
      closeHandle(_handle);
    }
    _handle = 0;
  }
}
