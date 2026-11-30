import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/mobile/widgets/windows_pc_profile_card.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('rustdesk/moonlight');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the profile requires an available native Moonlight bridge', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    expect(await WindowsPcProfileCard.isAvailable(), isFalse);

    bool available = false;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      expect(call.method, 'available');
      return available;
    });
    expect(await WindowsPcProfileCard.isAvailable(), isFalse);
    available = true;
    expect(await WindowsPcProfileCard.isAvailable(), isTrue);

    messenger.setMockMethodCallHandler(_channel, (call) async {
      throw PlatformException(code: 'unavailable');
    });
    expect(await WindowsPcProfileCard.isAvailable(), isFalse);
  });

  testWidgets('saved PC routes desktop and streaming to their own endpoints',
      (tester) async {
    String? savedProfile;
    String? connectedId;
    MethodCall? streamCall;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      streamCall = call;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    Future<void> mountProfile() => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: WindowsPcProfileCard(
              initialProfile: savedProfile ?? '',
              saveProfile: (profile) async {
                savedProfile = profile;
              },
              connectDesktop: (id) => connectedId = id,
              translate: (name) => name,
            ),
          ),
        ));

    await mountProfile();
    await tester.tap(find.text('Add Windows PC'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '123 456 789');
    await tester.enterText(
        find.byType(TextFormField).last, 'https://user:pass@gaming-pc.local/');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(savedProfile, isNull);
    expect(
        find.text('Enter a Sunshine IP address or hostname.'), findsOneWidget);

    await tester.enterText(
        find.byType(TextFormField).last, ' gaming-pc.local ');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox.shrink());
    await mountProfile();
    await tester.tap(find.text('Open desktop'));
    expect(connectedId, '123456789');
    expect(streamCall, isNull);

    await tester.tap(find.text('Game streaming'));
    await tester.pumpAndSettle();
    expect(streamCall?.method, 'open');
    expect(streamCall?.arguments, {'host': 'gaming-pc.local'});
    expect(connectedId, '123456789');
  });

  testWidgets('stream launch failure displays the native recovery message',
      (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (_) async {
      throw PlatformException(
          code: 'unavailable', message: 'Close the current stream and retry.');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"pc-rustdesk","host":"gaming-pc.local"}',
          saveProfile: (_) async {},
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));
    await tester.tap(find.text('Game streaming'));
    await tester.pumpAndSettle();
    expect(find.text('Close the current stream and retry.'), findsOneWidget);
  });
}
