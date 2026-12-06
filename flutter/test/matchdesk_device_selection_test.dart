import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/matchdesk_device_selection.dart';
import 'package:flutter_hbb/mobile/widgets/windows_pc_profile_card.dart';
import 'package:flutter_test/flutter_test.dart';

const initialProfile = '{"peerId":"a","host":"pc.local"}';
const laptop = (id: 'b', title: 'Laptop', platform: 'Mac OS', online: true);
const tablet = (id: 'c', title: 'Tablet', platform: 'iOS', online: false);
const original = (id: 'a', title: 'Studio', platform: 'Windows', online: true);

Widget workspace(Future<void> Function(String) save) => MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: initialProfile,
          saveProfile: save,
          connectDesktop: (_) {},
          streamingAvailable: false,
          registerForSelection: true,
          translate: (value) => value,
        ),
      ),
    );

void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  testWidgets('selecting a peer preserves the existing stream address',
      (tester) async {
    var saved = initialProfile;
    await tester.pumpWidget(workspace((value) async => saved = value));
    expect(MatchDeskDeviceSelection.workspaceMounted, isTrue);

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
