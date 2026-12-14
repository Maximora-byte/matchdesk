import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;

import 'matchdesk_stream_profile.dart';

typedef MatchDeskFileHandoff = ({String certificateDigest, String? appId});

class MatchDeskStreaming {
  static const _embeddedChannel = MethodChannel('rustdesk/moonlight');
  static const _androidChannel = MethodChannel('matchdesk/moonlight-launcher');
  static const _androidEmbeddedChannel =
      MethodChannel('com.maximora.matchdesk/moonlight');
  static const _flatpakAppId = 'com.moonlight_stream.Moonlight';
  static final _certificateDigest = RegExp(r'^[0-9a-f]{64}$');
  static final _appId = RegExp(r'^[0-9]{1,10}$');
  static final _hostCharacters = RegExp(r'^[A-Za-z0-9.:\[\]-]+$');

  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool get hasBundledWindowsPlayer =>
      !kIsWeb &&
      Platform.isWindows &&
      File(_bundledWindowsMoonlight(Platform.resolvedExecutable)).existsSync();

  static bool get canPairHost =>
      !kIsWeb &&
      const {
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
      }.contains(defaultTargetPlatform);

  static bool get supportsEmbeddedTailnet =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static bool get supportsStreamProfileEditor =>
      supportsEmbeddedTailnet || isAndroid || canPairHost;

  static Future<bool> isAvailable() async {
    if (kIsWeb) return false;
    if (isAndroid || canPairHost) return true;
    if (!supportsEmbeddedTailnet) return false;
    try {
      return await _embeddedChannel.invokeMethod<bool>('available') == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<bool> hasEmbeddedAndroidPlayer() async {
    if (!isAndroid) return false;
    try {
      return await _androidEmbeddedChannel.invokeMethod<bool>('available') ==
          true;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<MatchDeskFileHandoff?> open({
    required String host,
    bool useTailnet = false,
    String? openFilesTitle,
    MatchDeskFileHandoff? resume,
    MatchDeskStreamProfile profile = const MatchDeskStreamProfile(),
    Map<String, String> labels = const {},
  }) async {
    if (supportsEmbeddedTailnet) {
      final resumeAppId = resume?.appId;
      if (resume != null &&
          (resumeAppId == null ||
              !_appId.hasMatch(resumeAppId) ||
              !_certificateDigest.hasMatch(resume.certificateDigest))) {
        throw PlatformException(code: 'invalid_resume');
      }
      final overrides = profile.embeddedArguments();
      final response = await _embeddedChannel.invokeMethod<Object>('open', {
        'host': host,
        if (useTailnet) 'useTailnet': true,
        if (overrides.isNotEmpty) 'streamProfile': overrides,
        if (openFilesTitle != null) 'openFilesTitle': openFilesTitle,
        if (labels.isNotEmpty) 'labels': labels,
        if (resume != null) ...{
          'resumeAppId': resumeAppId,
          'resumeCertificateDigest': resume.certificateDigest,
        },
      });
      if (openFilesTitle == null) return null;
      final digest = response is Map ? response['certificateDigest'] : response;
      if (digest is! String || !_certificateDigest.hasMatch(digest)) {
        return null;
      }
      final appId = response is Map ? response['appId'] : null;
      return (
        certificateDigest: digest,
        appId: appId is String && _appId.hasMatch(appId) ? appId : null,
      );
    }
    if (resume != null) {
      throw MissingPluginException(
          'Stream resume requires embedded Moonlight.');
    }
    if (!isAndroid && !canPairHost) {
      throw MissingPluginException('No Moonlight client on this platform.');
    }
    final address = _externalAddress(host);
    if (isAndroid) {
      if (await hasEmbeddedAndroidPlayer()) {
        final opened = await _androidEmbeddedChannel.invokeMethod<bool>(
            'openStream', {'address': address, ...profile.androidArguments()});
        if (opened != true) {
          throw PlatformException(code: 'moonlight_launch_failed');
        }
        return null;
      }
      await _androidChannel.invokeMethod<void>('open', {'host': address});
      return null;
    }
    await _launchDesktop(['stream', address, 'Desktop'], profile: profile);
    return null;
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

  static Future<void> _launchDesktop(List<String> command,
      {MatchDeskStreamProfile? profile}) async {
    List<String> arguments({bool bundled = false}) => [
          ...command,
          if (profile != null)
            ...profile.desktopArguments(bundledWindows: bundled),
        ];
    final clientDirectory =
        Platform.isWindows ? path.dirname(Platform.resolvedExecutable) : null;
    final bundled = Platform.isWindows
        ? _bundledWindowsMoonlight(Platform.resolvedExecutable)
        : null;
    for (final executable in _desktopExecutables()) {
      if (await _tryStart(executable, arguments(bundled: executable == bundled),
          workingDirectory: executable == bundled ? clientDirectory : null)) {
        return;
      }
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
          await _tryStart('flatpak', ['run', _flatpakAppId, ...arguments()])) {
        return;
      }
    }
    throw PlatformException(code: 'moonlight_not_installed');
  }

  static Future<bool> _tryStart(String executable, List<String> arguments,
      {String? workingDirectory}) async {
    try {
      await Process.start(
        executable,
        arguments,
        workingDirectory: workingDirectory,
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
      yield* windowsMoonlightExecutables(
          Platform.resolvedExecutable, environment);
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

  @visibleForTesting
  static Iterable<String> windowsMoonlightExecutables(
      String clientExecutable, Map<String, String> environment) sync* {
    final windows = path.windows;
    yield _bundledWindowsMoonlight(clientExecutable);
    final roots = {
      environment['ProgramW6432'],
      environment['ProgramFiles'],
      environment['ProgramFiles(x86)'],
    }.whereType<String>().where(windows.isAbsolute);
    for (final root in roots) {
      yield windows.join(root, 'Moonlight Game Streaming', 'Moonlight.exe');
    }
  }

  // Run from the client's directory so Moonlight uses the normal per-user
  // settings instead of the portable.dat marker beside Moonlight.exe.
  static String _bundledWindowsMoonlight(String clientExecutable) =>
      path.windows.join(
          path.windows.dirname(clientExecutable), 'moonlight', 'Moonlight.exe');
}
