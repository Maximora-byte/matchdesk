import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/matchdesk_streaming.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const embeddedChannel = MethodChannel('rustdesk/moonlight');
  const androidChannel = MethodChannel('matchdesk/moonlight-launcher');

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(embeddedChannel, null);
    messenger.setMockMethodCallHandler(androidChannel, null);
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
}
