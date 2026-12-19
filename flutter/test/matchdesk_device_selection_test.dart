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
  test('direct endpoint labels exclude ordinary device IDs and host names', () {
    for (final id in ['192.0.2.5', '2001:db8::a', '[2001:db8::a]:21118']) {
      expect(MatchDeskDeviceSelection.directStatus(id), 'Direct IP Access');
    }
    for (final id in ['123456789', 'pc.local:21118', '192.0.2.1:bad']) {
      expect(MatchDeskDeviceSelection.directStatus(id), isNull);
    }
  });

  testWidgets('IP card does not report an offline ID for a direct endpoint',
      (tester) async {
    const endpoint = '192.168.137.68:21118';
    await tester.pumpWidget(workspace((_) async {},
        profile: '{"peerId":"$endpoint","host":""}'));
    MatchDeskDeviceSelection.selected.value =
        (id: endpoint, title: 'Mac', platform: 'Mac OS', online: false);
    await tester.pumpAndSettle();
    expect(find.text('Offline'), findsNothing);
    expect(find.text('Direct IP Access'), findsOneWidget);
    addTearDown(() => MatchDeskDeviceSelection.updateIpDesktops(null));
    MatchDeskDeviceSelection.updateIpDesktops([endpoint]);
    await tester.pump();
    expect(find.text('Connected'), findsOneWidget);
    MatchDeskDeviceSelection.updateIpDesktops(['192.168.137.1:21118']);
    await tester.pump();
    expect(find.text('Connected'), findsNothing);
    expect(find.text('Direct IP Access'), findsOneWidget);
  });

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
    var saved = '{"selectedId":"a","devices":[{"peerId":"a","host":"pc.local"},'
        '{"peerId":"b","host":"laptop.local","alias":"Laptop",'
        '"platform":"Mac OS","streamProfile":{"fps":90}}]}';
    await tester
        .pumpWidget(workspace((value) async => saved = value, profile: saved));
    expect(MatchDeskDeviceSelection.workspaceMounted, isTrue);
    expect(MatchDeskDeviceSelection.canStream('a'), isFalse);

    MatchDeskDeviceSelection.selected.value = laptop;
    await tester.pumpAndSettle();

    final updated = jsonDecode(saved) as Map<String, dynamic>;
    expect(updated['selectedId'], 'b');
    expect((updated['devices'] as List).last, {
      'peerId': 'b',
      'host': 'laptop.local',
      'alias': 'Laptop',
      'platform': 'Mac OS',
      'streamProfile': {'fps': 90},
    });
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

  testWidgets('rapid peer selection does not persist unused devices',
      (tester) async {
    final writes = <String>[];
    await tester.pumpWidget(workspace((value) async => writes.add(value)));

    MatchDeskDeviceSelection.selected.value = laptop;
    await tester.pump();
    MatchDeskDeviceSelection.selected.value = tablet;
    await tester.pumpAndSettle();

    expect(writes, isEmpty);
    expect(find.text('Tablet'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
  }, variant: ios);

  testWidgets('using a transient device saves it with its mode',
      (tester) async {
    final save = Completer<void>();
    final writes = <String>[];
    await tester.pumpWidget(workspace((value) async {
      writes.add(value);
      await save.future;
    }));

    MatchDeskDeviceSelection.selected.value = laptop;
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    await tester.tap(find.byKey(const Key('md-mode-desktop')));
    await tester.pump();
    MatchDeskDeviceSelection.selected.value = tablet;
    await tester.pump();
    save.complete();
    await tester.pumpAndSettle();

    expect(writes, hasLength(1));
    final saved = jsonDecode(writes.single) as Map<String, dynamic>;
    expect(saved['selectedId'], 'b');
    expect((saved['devices'] as List).last, {
      'peerId': 'b',
      'host': '',
      'alias': 'Laptop',
      'platform': 'Mac OS',
      'lastMode': 'desktop',
    });
    expect(find.text('Tablet'), findsOneWidget);
  }, variant: ios);

  testWidgets('editing a transient device saves it', (tester) async {
    final writes = <String>[];
    await tester.pumpWidget(workspace((value) async => writes.add(value)));

    MatchDeskDeviceSelection.selected.value = laptop;
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit device'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'laptop.local');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(writes, hasLength(1));
    final saved = jsonDecode(writes.single) as Map<String, dynamic>;
    expect(saved['selectedId'], 'b');
    expect((saved['devices'] as List).last, {
      'peerId': 'b',
      'host': 'laptop.local',
      'alias': 'Laptop',
      'platform': 'Mac OS',
    });
  }, variant: ios);

  testWidgets('transient devices are not offered as switch targets',
      (tester) async {
    await tester.pumpWidget(workspace(
      (_) async {},
      profile: '{"peerId":"a","host":"pc.local","alias":"Studio"}',
    ));

    MatchDeskDeviceSelection.selected.value = laptop;
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();

    expect(find.text('Studio'), findsOneWidget);
    expect(find.text('Remove device'), findsNothing);
    await tester.tap(find.text('Studio'));
    await tester.pumpAndSettle();
    expect(find.text('Laptop'), findsNothing);
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    expect(find.text('Laptop'), findsNothing);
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
    expect(calls, 1);
    expect(data['peerId'], 'a');
    expect(data['lastMode'], 'desktop');
    expect(opened, ['a']);
    expect(find.text('Laptop'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: ios);
}
