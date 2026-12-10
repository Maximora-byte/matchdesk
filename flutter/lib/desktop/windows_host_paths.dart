import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:win32/win32.dart';

final bool isRunningMatchDeskWindowsInstall = Platform.isWindows &&
    matchesMatchDeskWindowsInstall(
        _matchDeskInstallDirectory(), Platform.resolvedExecutable);

bool matchesMatchDeskWindowsInstall(String? directory, String executable) {
  if (directory == null || !p.windows.isAbsolute(directory)) return false;
  return p.windows
      .equals(p.windows.join(directory, 'rustdesk.exe'), executable);
}

String? _matchDeskInstallDirectory() {
  // The all-in-one Inno installer has a separate identity from the remote
  // desktop service. Use its machine-wide registration even on upgrades.
  final key = (r'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\'
          r'{D895679C-C169-4E71-9115-C74AC036383B}_is1')
      .toNativeUtf16();
  final field = 'InstallLocation'.toNativeUtf16();
  final size = calloc<Uint32>()..value = MAX_PATH * sizeOf<Uint16>();
  final buffer = calloc<Uint16>(MAX_PATH);
  try {
    final result = RegGetValue(
      HKEY_LOCAL_MACHINE,
      key,
      field,
      REG_ROUTINE_FLAGS.RRF_RT_REG_SZ | REG_ROUTINE_FLAGS.RRF_SUBKEY_WOW6464KEY,
      nullptr,
      buffer,
      size,
    );
    if (result != WIN32_ERROR.ERROR_SUCCESS) return null;
    return buffer.cast<Utf16>().toDartString();
  } finally {
    calloc.free(buffer);
    calloc.free(size);
    malloc.free(field);
    malloc.free(key);
  }
}

String? windowsHostDirectory() {
  if (!Platform.isWindows) return null;
  final folder = GUIDFromString(FOLDERID_ProgramFilesX64);
  final result = calloc<Pointer<Utf16>>();
  try {
    if (SHGetKnownFolderPath(folder, 0, 0, result) != 0 ||
        result.value == nullptr) {
      return null;
    }
    return p.join(result.value.toDartString(), 'RustDesk Windows Host');
  } finally {
    CoTaskMemFree(result.value.cast());
    calloc.free(result);
    calloc.free(folder);
  }
}

String windowsPowerShell() {
  final buffer = calloc<Uint16>(MAX_PATH).cast<Utf16>();
  try {
    final length = GetSystemDirectory(buffer, MAX_PATH);
    if (length == 0 || length >= MAX_PATH) {
      throw StateError('Could not resolve the Windows system directory');
    }
    return p.join(buffer.toDartString(length: length), 'WindowsPowerShell',
        'v1.0', 'powershell.exe');
  } finally {
    calloc.free(buffer);
  }
}
