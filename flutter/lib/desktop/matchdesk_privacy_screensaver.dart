import 'dart:io';

import 'package:path/path.dart' as path;

enum PrivacyScreensaverImage { black, custom, unavailable }

class MatchDeskPrivacyScreensaver {
  const MatchDeskPrivacyScreensaver();

  Future<PrivacyScreensaverImage> readImage() async {
    final command = await _findCommand();
    if (command == null) return PrivacyScreensaverImage.unavailable;
    final response = await _run(command, ['-ImageStatus']);
    return switch (response.trim()) {
      'black' => PrivacyScreensaverImage.black,
      'custom' => PrivacyScreensaverImage.custom,
      _ => throw StateError('Unknown privacy screensaver image status'),
    };
  }

  Future<void> start() => _perform(const []);

  Future<void> saveImage(String file) =>
      _perform(['-ImagePath', File(file).absolute.path]);

  Future<void> resetImage() => _perform(['-ResetImage']);

  Future<void> _perform(List<String> arguments) async {
    final command = await _findCommand();
    if (command == null) throw StateError('Privacy screensaver unavailable');
    await _run(command, arguments);
  }

  Future<({String powershell, String script})?> _findCommand() async {
    if (!Platform.isWindows) return null;
    final systemRoot = Platform.environment['SystemRoot'];
    if (systemRoot == null || !path.isAbsolute(systemRoot)) return null;
    final powershell = path.join(
      systemRoot,
      'System32',
      'WindowsPowerShell',
      'v1.0',
      'powershell.exe',
    );
    if (!await File(powershell).exists()) return null;

    const script = 'Show-PrivacyScreensaver.ps1';
    final programFiles = Platform.environment['ProgramW6432'] ??
        Platform.environment['ProgramFiles'];
    final scripts = [
      path.join(
          path.dirname(Platform.resolvedExecutable), 'matchdesk-host', script),
      if (programFiles != null && path.isAbsolute(programFiles))
        path.join(programFiles, 'RustDesk Windows Host', script),
    ];
    for (final script in scripts) {
      if (await File(script).exists()) {
        return (powershell: powershell, script: script);
      }
    }
    return null;
  }

  Future<String> _run(
    ({String powershell, String script}) command,
    List<String> arguments,
  ) async {
    final result = await Process.run(command.powershell, [
      '-NoProfile',
      '-NonInteractive',
      '-STA',
      '-WindowStyle',
      'Hidden',
      '-ExecutionPolicy',
      'RemoteSigned',
      '-File',
      command.script,
      ...arguments,
    ]);
    if (result.exitCode != 0) throw StateError('Privacy screensaver failed');
    return result.stdout as String;
  }
}
