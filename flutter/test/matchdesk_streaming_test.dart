import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/matchdesk_stream_profile.dart';
import 'package:flutter_hbb/common/matchdesk_streaming.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const embeddedChannel = MethodChannel('rustdesk/moonlight');
  const androidChannel = MethodChannel('matchdesk/moonlight-launcher');
  const androidEmbeddedChannel =
      MethodChannel('com.maximora.matchdesk/moonlight');

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(embeddedChannel, null);
    messenger.setMockMethodCallHandler(androidChannel, null);
    messenger.setMockMethodCallHandler(androidEmbeddedChannel, null);
  });

  test('Android starts the embedded player with settings for the selected PC',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    MethodCall? launch;
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(androidEmbeddedChannel, (call) async {
      if (call.method == 'available') return true;
      launch = call;
      return true;
    });
    messenger.setMockMethodCallHandler(androidChannel,
        (_) async => fail('Embedded playback must stay in MatchDesk.'));

    await MatchDeskStreaming.open(
      host: '100.70.8.9',
      profile: const MatchDeskStreamProfile(
        resolution: '1920x1080',
        fps: 90,
        bitrate: 40000,
        codec: 'H.264',
      ),
    );
    expect(launch?.method, 'openStream');
    expect(launch?.arguments, {
      'address': '100.70.8.9',
      'width': 1920,
      'height': 1080,
      'fps': 90,
      'bitrateMbps': 40,
      'codec': 'h264',
    });
  });

  test('Android surfaces embedded errors without opening another app',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(androidEmbeddedChannel, (call) async {
      if (call.method == 'available') return true;
      throw PlatformException(code: 'embedded_player_failed');
    });
    messenger.setMockMethodCallHandler(androidChannel,
        (_) async => fail('An embedded error must never trigger handoff.'));

    await expectLater(
      MatchDeskStreaming.open(host: 'gaming-pc.local'),
      throwsA(isA<PlatformException>()
          .having((error) => error.code, 'code', 'embedded_player_failed')),
    );
  });

  test('Android forwards the selected host to the installed Moonlight launcher',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    MethodCall? launch;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(androidChannel,
        (call) async {
      launch = call;
      return null;
    });

    expect(await MatchDeskStreaming.isAvailable(), isTrue);
    await MatchDeskStreaming.open(host: '100.70.8.9');
    expect(launch?.method, 'open');
    expect(launch?.arguments, {'host': '100.70.8.9'});
  });

  test('desktop rejects option-like hosts before opening Moonlight', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    await expectLater(
      MatchDeskStreaming.open(host: '--help'),
      throwsA(isA<PlatformException>()
          .having((error) => error.code, 'code', 'invalid_host')),
    );
  });

  test('Windows prefers the bundled player and retains installed fallbacks',
      () {
    expect(
      MatchDeskStreaming.windowsMoonlightExecutables(
        r'D:\Portable Apps\MatchDesk\rustdesk.exe',
        {
          'ProgramW6432': r'C:\Program Files',
          'ProgramFiles': r'C:\Program Files',
          'ProgramFiles(x86)': r'C:\Program Files (x86)',
        },
      ),
      [
        r'D:\Portable Apps\MatchDesk\moonlight\Moonlight.exe',
        r'C:\Program Files\Moonlight Game Streaming\Moonlight.exe',
        r'C:\Program Files (x86)\Moonlight Game Streaming\Moonlight.exe',
      ],
    );
  });

  test('desktop profile translates overrides without changing global settings',
      () {
    final profile = MatchDeskStreamProfile.fromJson({
      'resolution': '2560x1440',
      'fps': 90,
      'bitrate': 40000,
      'codec': 'HEVC',
      'displayMode': 'windowed',
      'trackpad': false,
      'swapButtons': true,
    });
    expect(profile.desktopArguments(), [
      '--resolution',
      '2560x1440',
      '--fps',
      '90',
      '--bitrate',
      '40000',
      '--video-codec',
      'HEVC',
      '--display-mode',
      'windowed',
      '--no-touchscreen-trackpad',
      '--swap-gamepad-buttons',
    ]);
    expect(MatchDeskStreamProfile.fromJson(profile.toJson()).toJson(),
        profile.toJson());
    expect(const MatchDeskStreamProfile().desktopArguments(), isEmpty);
  });

  test('malformed persisted stream preferences do not become CLI arguments',
      () {
    final profile = MatchDeskStreamProfile.fromJson({
      'resolution': '--help',
      'fps': '60',
      'codec': 'AV1',
      'displayMode': false,
      'swapButtons': 1,
      'trackpad': true,
    });
    expect(profile.toJson(), {'trackpad': true});
    expect(profile.desktopArguments(), ['--touchscreen-trackpad']);
  });

  test('iOS forwards per-host physical keyboard and gamepad mappings',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    MethodCall? launch;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(embeddedChannel,
        (call) async {
      launch = call;
      return null;
    });

    final profile = MatchDeskStreamProfile.fromJson({
      'swapCommandControl': true,
      'swapButtons': false,
    });
    await MatchDeskStreaming.open(host: 'windows.local', profile: profile);

    expect(launch?.arguments, {
      'host': 'windows.local',
      'streamProfile': {'swapCommandControl': true, 'swapButtons': false},
    });
  });

  test('iOS keeps using the built-in Tailnet route when selected', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    MethodCall? launch;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(embeddedChannel,
        (call) async {
      if (call.method == 'available') return true;
      launch = call;
      return null;
    });

    expect(await MatchDeskStreaming.isAvailable(), isTrue);
    await MatchDeskStreaming.open(host: '100.70.8.9', useTailnet: true);
    expect(launch?.method, 'open');
    expect(launch?.arguments, {'host': '100.70.8.9', 'useTailnet': true});
  });

  test('iOS sends only supported per-device stream overrides', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final launches = <Object?>[];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(embeddedChannel,
        (call) async {
      launches.add(call.arguments);
      return null;
    });

    await MatchDeskStreaming.open(
      host: '100.70.8.9',
      useTailnet: true,
      profile: const MatchDeskStreamProfile(
        resolution: '3840x2160',
        fps: 120,
        bitrate: 40000,
        codec: 'HEVC',
        displayMode: 'windowed',
      ),
    );
    await MatchDeskStreaming.open(
      host: 'windows.local',
      profile: const MatchDeskStreamProfile(
        resolution: 'unsupported',
        fps: 90,
        bitrate: -1,
      ),
    );

    expect(launches, [
      {
        'host': '100.70.8.9',
        'useTailnet': true,
        'streamProfile': {
          'resolution': '3840x2160',
          'fps': 120,
          'bitrate': 40000,
        },
      },
      {'host': 'windows.local'},
    ]);
  });
}
