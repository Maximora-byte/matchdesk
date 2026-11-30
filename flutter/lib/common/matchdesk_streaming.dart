import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;

import 'matchdesk_stream_profile.dart';

class MatchDeskStreaming {
  static const _embeddedChannel = MethodChannel('rustdesk/moonlight');
  static const _androidChannel = MethodChannel('matchdesk/moonlight-launcher');
  static const _flatpakAppId = 'com.moonlight_stream.Moonlight';
  static final _hostCharacters = RegExp(r'^[A-Za-z0-9.:\[\]-]+$');

  static bool get copiesHostToClipboard =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool get canPairHost =>
      !kIsWeb &&
      const {
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
      }.contains(defaultTargetPlatform);

  static bool get usesExternalClient => copiesHostToClipboard || canPairHost;

  static bool get supportsStreamProfileEditor =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS || usesExternalClient);

  static Future<bool> isAvailable() async {
    if (kIsWeb) return false;
    if (usesExternalClient) return true;
    if (defaultTargetPlatform != TargetPlatform.iOS) return false;
    try {
      return await _embeddedChannel.invokeMethod<bool>('available') == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> open({
    required String host,
    bool useTailnet = false,
    MatchDeskStreamProfile profile = const MatchDeskStreamProfile(),
  }) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      final overrides = profile.embeddedArguments();
      return _embeddedChannel.invokeMethod<void>('open', {
        'host': host,
        if (useTailnet) 'useTailnet': true,
        if (overrides.isNotEmpty) 'streamProfile': overrides,
      });
    }
    if (!usesExternalClient) {
      throw MissingPluginException('No Moonlight client on this platform.');
    }
    final address = _externalAddress(host);
    if (copiesHostToClipboard) {
      return _androidChannel.invokeMethod<void>('open', {'host': address});
    }
    return _launchDesktop(
        ['stream', address, 'Desktop', ...profile.desktopArguments()]);
  }

  static Future<void> pairHost({required String host}) async {
    if (!canPairHost) {
      throw MissingPluginException('Moonlight pairing requires a desktop.');
    }
    return _launchDesktop(['pair', _externalAddress(host)]);
  }

  static String _externalAddress(String host) {
    final address = host.trim();
    if (address.startsWith('-') ||
        address.length > 255 ||
        !_hostCharacters.hasMatch(address)) {
      throw PlatformException(code: 'invalid_host');
    }
    return address;
  }

  static Future<void> _launchDesktop(List<String> arguments) async {
    for (final executable in _desktopExecutables()) {
      if (await _tryStart(executable, arguments)) return;
    }
    if (Platform.isLinux) {
      ProcessResult? installation;
      try {
        installation = await Process.run('flatpak', ['info', _flatpakAppId]);
      } on ProcessException catch (error) {
        if (error.errorCode != 2) {
          throw PlatformException(code: 'moonlight_launch_failed');
        }
      }
      if (installation?.exitCode == 0 &&
          await _tryStart('flatpak', ['run', _flatpakAppId, ...arguments])) {
        return;
      }
    }
    throw PlatformException(code: 'moonlight_not_installed');
  }

  static Future<bool> _tryStart(
      String executable, List<String> arguments) async {
    try {
      await Process.start(
        executable,
        arguments,
        mode: ProcessStartMode.detached,
      );
      return true;
    } on ProcessException catch (error) {
      if (error.errorCode == 2 ||
          (Platform.isWindows && error.errorCode == 3)) {
        return false;
      }
      throw PlatformException(code: 'moonlight_launch_failed');
    }
  }

  static Iterable<String> _desktopExecutables() sync* {
    final environment = Platform.environment;
    if (Platform.isWindows) {
      final roots = {
        environment['ProgramW6432'],
        environment['ProgramFiles'],
        environment['ProgramFiles(x86)'],
      }.whereType<String>().where(path.isAbsolute);
      for (final root in roots) {
        yield path.join(root, 'Moonlight Game Streaming', 'Moonlight.exe');
      }
    } else if (Platform.isMacOS) {
      const executable = 'Moonlight.app/Contents/MacOS/Moonlight';
      yield '/Applications/$executable';
      final home = environment['HOME'];
      if (home != null && path.isAbsolute(home)) {
        yield '$home/Applications/$executable';
      }
    } else if (Platform.isLinux) {
      yield 'moonlight';
      yield 'moonlight-qt';
    }
  }
}
