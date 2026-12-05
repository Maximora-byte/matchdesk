import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/matchdesk_device_selection.dart';
import 'package:flutter_hbb/common/matchdesk_tokens.dart';
import 'package:flutter_hbb/mobile/widgets/windows_pc_profile_card.dart';
import 'package:flutter_test/flutter_test.dart';

const initialProfile = '{"peerId":"a","host":"pc.local"}';
const laptop = (id: 'b', title: 'Laptop', platform: 'Mac OS', online: true);
const tablet = (id: 'c', title: 'Tablet', platform: 'iOS', online: false);
const original = (id: 'a', title: 'Studio', platform: 'Windows', online: true);

Widget workspace(Future<void> Function(String) save,
        {bool streamingAvailable = false, String profile = initialProfile}) =>
    MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: profile,
          saveProfile: save,
          connectDesktop: (_) {},
          streamingAvailable: streamingAvailable,
          registerForSelection: true,
          translate: (value) => value,
        ),
      ),
    );

void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  testWidgets('intent opens the stream for the selected device',
      (tester) async {
    const moonlight = MethodChannel('rustdesk/moonlight');
    final messenger = tester.binding.defaultBinaryMessenger;
    final opens = <MethodCall>[];
    messenger.setMockMethodCallHandler(moonlight, (call) async {
      if (call.method == 'open') opens.add(call);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(moonlight, null);
      MatchDeskDeviceSelection.intent.value = null;
    });
    await tester.pumpWidget(workspace((_) async {}, streamingAvailable: true));

    MatchDeskDeviceSelection.intent.value = (id: 'a', mode: MdMode.stream);
    await tester.pumpAndSettle();

    expect(opens, hasLength(1));
    expect(opens.single.arguments, containsPair('host', 'pc.local'));
    expect(MatchDeskDeviceSelection.intent.value, isNull);

    MatchDeskDeviceSelection.intent.value =
        (id: 'missing', mode: MdMode.stream);
    await tester.pumpAndSettle();
    expect(opens, hasLength(1));
    expect(MatchDeskDeviceSelection.intent.value, isNull);
  }, variant: ios);

  testWidgets('the workspace rejects an invalid stream address',
      (tester) async {
    await tester.pumpWidget(workspace((_) async {},
        streamingAvailable: true,
        profile: '{"peerId":"a","host":"pc.local:0"}'));
    expect(MatchDeskDeviceSelection.canStream('a'), isFalse);
    expect(
        find.text('Enter a Sunshine IP address or hostname.'), findsOneWidget);

    MatchDeskDeviceSelection.intent.value = (id: 'a', mode: MdMode.stream);
    await tester.pumpAndSettle();
    expect(MatchDeskDeviceSelection.intent.value, isNull);
  }, variant: ios);

  testWidgets('the requested stream opens when saving its selection fails',
      (tester) async {
    const moonlight = MethodChannel('rustdesk/moonlight');
    final messenger = tester.binding.defaultBinaryMessenger;
    final openedHosts = <String>[];
    messenger.setMockMethodCallHandler(moonlight, (call) async {
      if (call.method == 'open') {
        openedHosts.add((call.arguments as Map)['host'] as String);
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(moonlight, null);
      MatchDeskDeviceSelection.intent.value = null;
    });
    await tester.pumpWidget(workspace(
      (_) async => throw StateError('Profile storage unavailable'),
      streamingAvailable: true,
      profile: '{"selectedId":"a","devices":[{"peerId":"a","host":"pc.local"},'
          '{"peerId":"b","host":"laptop.local"}]}',
    ));

    MatchDeskDeviceSelection.intent.value = (id: 'b', mode: MdMode.stream);
    await tester.pumpAndSettle();

    expect(openedHosts, ['laptop.local']);
    expect(MatchDeskDeviceSelection.intent.value, isNull);
  }, variant: ios);

  testWidgets('the workspace rejects explicitly unavailable Tailscale',
      (tester) async {
    const moonlight = MethodChannel('rustdesk/moonlight');
    final messenger = tester.binding.defaultBinaryMessenger;
    var tailnetState = 'Unavailable';
    messenger.setMockMethodCallHandler(
        moonlight,
        (call) async => switch (call.method) {
              'tailnetAvailable' => true,
              'tailnetStatus' => {'state': tailnetState},
              _ => throw MissingPluginException(),
            });
    addTearDown(() => messenger.setMockMethodCallHandler(moonlight, null));
    await tester.pumpWidget(workspace(
      (_) async {},
      streamingAvailable: true,
      profile:
          '{"peerId":"a","host":"","tailnetHost":"100.64.0.1","useTailnet":true}',
    ));
    await tester.pumpAndSettle();

    expect(MatchDeskDeviceSelection.canStream('a'), isFalse);

    tailnetState = 'Stopped';
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(MatchDeskDeviceSelection.canStream('a'), isTrue);
  }, variant: ios);

  testWidgets('selecting a peer preserves the existing stream address',
      (tester) async {
    var saved = initialProfile;
    await tester.pumpWidget(workspace((value) async => saved = value));
    expect(MatchDeskDeviceSelection.workspaceMounted, isTrue);
    expect(MatchDeskDeviceSelection.canStream('a'), isFalse);

    MatchDeskDeviceSelection.selected.value = laptop;
    await tester.pumpAndSettle();

    final updated = jsonDecode(saved) as Map<String, dynamic>;
    expect(updated['selectedId'], 'b');
    expect(updated['devices'], contains(containsPair('host', '')));
    expect(updated['devices'], contains(containsPair('alias', 'Laptop')));
    expect(find.text('Laptop'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);

    MatchDeskDeviceSelection.selected.value = original;
    await tester.pumpAndSettle();

    final reselected = jsonDecode(saved) as Map<String, dynamic>;
    expect(reselected['selectedId'], 'a');
    expect(reselected['devices'], contains(containsPair('host', 'pc.local')));

    await tester.pumpWidget(const SizedBox.shrink());
    expect(MatchDeskDeviceSelection.workspaceMounted, isFalse);
  }, variant: ios);

  testWidgets('rapid peer selection retains both devices during a slow save',
      (tester) async {
    final firstSave = Completer<void>();
    final writes = <String>[];
    await tester.pumpWidget(workspace((value) async {
      writes.add(value);
      if (writes.length == 1) await firstSave.future;
    }));

    MatchDeskDeviceSelection.selected.value = laptop;
    await tester.pump();
    MatchDeskDeviceSelection.selected.value = tablet;
    await tester.pump();

    firstSave.complete();
    await tester.pumpAndSettle();

    final saved = jsonDecode(writes.last) as Map<String, dynamic>;
    expect(saved['selectedId'], 'c');
    expect(
      (saved['devices'] as List).map((item) => item['peerId']),
      ['a', 'b', 'c'],
    );
    expect(find.text('Tablet'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: ios);

  testWidgets('a peer selection keeps the mode saved by an in-flight action',
      (tester) async {
    final modeSave = Completer<void>();
    final opened = <String>[];
    var saved = initialProfile;
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: initialProfile,
          saveProfile: (value) async {
            if (++calls == 1) await modeSave.future;
            saved = value;
          },
          connectDesktop: opened.add,
          streamingAvailable: false,
          registerForSelection: true,
          translate: (value) => value,
        ),
      ),
    ));

    await tester.tap(find.text('Remote desktop'));
    await tester.pump();
    MatchDeskDeviceSelection.selected.value = laptop;
    await tester.pump();
    modeSave.complete();
    await tester.pumpAndSettle();

    final data = jsonDecode(saved) as Map<String, dynamic>;
    expect(data['selectedId'], laptop.id);
    expect((data['devices'] as List).first['lastMode'], 'desktop');
    expect(opened, ['a']);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: ios);
}
