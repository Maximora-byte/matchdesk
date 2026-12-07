import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:win32/win32.dart';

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
