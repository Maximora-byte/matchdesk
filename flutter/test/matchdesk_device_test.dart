import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/matchdesk_device.dart';
import 'package:flutter_hbb/common/matchdesk_stream_profile.dart';
import 'package:flutter_hbb/common/matchdesk_tokens.dart';
import 'package:flutter_hbb/mobile/widgets/windows_pc_profile_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('legacy workspaces round trip as a single device object', () {
    const legacy = '{"peerId":"legacy","host":"gaming-pc.local",'
        '"tailnetHost":"100.64.0.1","streamProfile":{"fps":60}}';
    final workspace = MatchDeskWorkspace.decode(legacy);

    expect(workspace.devices.keys, ['legacy']);
    expect(workspace.selectedId, 'legacy');
    expect(workspace.selected?.streamProfile.fps, 60);
    expect(workspace.encode(), legacy);
  });

  test('missing, malformed and explicit empty workspaces stay empty', () {
    for (final raw in ['', 'not json', '{"devices":[]}']) {
      final workspace = MatchDeskWorkspace.decode(raw);

      expect(workspace.devices, isEmpty);
      expect(workspace.selectedId, isNull);
      expect(workspace.encode(), '{"devices":[]}');
    }
  });

  test('duplicate peers keep their first entry and saved order', () {
    final workspace = MatchDeskWorkspace.decode(
      '{"devices":[{"peerId":"first","host":"first.local"},'
      '{"peerId":"second","host":"second.local"},'
      '{"peerId":"first","host":"duplicate.local"}],"selectedId":"missing"}',
    );
    expect(workspace.devices.keys, ['first', 'second']);
    expect(workspace.selected?.host, 'first.local');

    final selected = workspace.select('second');
    expect(jsonDecode(selected.encode()), {
      'devices': [
        {'peerId': 'first', 'host': 'first.local'},
        {'peerId': 'second', 'host': 'second.local'},
      ],
      'selectedId': 'second',
    });
    expect(MatchDeskWorkspace.decode(selected.encode()).selectedId, 'second');
    expect(selected.remove('second').selectedId, 'first');
    expect(selected.remove('first').selectedId, 'second');
  });

  test('optional metadata round trips without changing legacy device JSON', () {
    const device = MatchDeskDevice('a', 'h',
        alias: '书房', platform: 'Windows', lastMode: MdMode.files);
    final restored = MatchDeskDevice.fromJson(device.toJson())!;

    expect(restored.alias, '书房');
    expect(restored.platform, 'Windows');
    expect(restored.lastMode, MdMode.files);
    expect(restored.title((id) => 'ID $id'), '书房');
    expect(const MatchDeskDevice('a', 'h').title((id) => 'ID $id'), 'ID a');
    expect(const MatchDeskDevice('a', 'h').toJson(), {
      'peerId': 'a',
      'host': 'h',
    });
    expect(
        MatchDeskDevice.fromJson(
            {'peerId': 'a', 'host': 'h', 'lastMode': 'future'})?.lastMode,
        isNull);
  });

  test('ensure fills missing metadata and selects the peer', () {
    final workspace = const MatchDeskWorkspace({}, null)
        .upsert(const MatchDeskDevice('a', 'pc.local',
            streamProfile: MatchDeskStreamProfile.game))
        .ensure('a', alias: 'PC')
        .ensure('a', alias: 'Different', platform: 'Windows');

    expect(workspace.selected?.host, 'pc.local');
    expect(workspace.selected?.streamProfile.fps, 120);
    expect(workspace.selected?.alias, 'PC');
    expect(workspace.selected?.platform, 'Windows');
    final added = workspace.ensure('b', alias: 'Laptop');
    expect(added.selected?.host, '');
    expect(added.selected?.alias, 'Laptop');
    expect(added.selectedId, 'b');
  });

  test('preferred mode falls back when no streaming route is available', () {
    expect(
        const MatchDeskDevice('a', '').preferredMode(streamingAvailable: true),
        MdMode.desktop);
    expect(
        const MatchDeskDevice('a', 'h').preferredMode(streamingAvailable: true),
        MdMode.stream);
    expect(
        const MatchDeskDevice('a', 'h', lastMode: MdMode.stream)
            .preferredMode(streamingAvailable: false),
        MdMode.desktop);
    expect(
        const MatchDeskDevice('a', 'h',
                useTailnet: true, lastMode: MdMode.stream)
            .preferredMode(streamingAvailable: true),
        MdMode.desktop);
    expect(
        const MatchDeskDevice('a', '', lastMode: MdMode.files)
            .preferredMode(streamingAvailable: false),
        MdMode.files);
  });

  test('stream target resolves only a configured route for the requested peer',
      () {
    const raw = '{"devices":[{"peerId":"lan","host":"pc.local"},'
        '{"peerId":"tailnet","host":"","tailnetHost":"100.64.0.1","useTailnet":true},'
        '{"peerId":"empty","host":"pc.local","useTailnet":true}],"selectedId":"lan"}';
    expect(matchDeskStreamTarget(raw, 'lan')?.streamHost, 'pc.local');
    expect(matchDeskStreamTarget(raw, 'tailnet')?.streamHost, '100.64.0.1');
    expect(matchDeskStreamTarget(raw, 'empty'), isNull);
    expect(matchDeskStreamTarget(raw, 'missing'), isNull);
  });

  testWidgets('editing a device address preserves its workspace metadata',
      (tester) async {
    String? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"office","host":"old-pc.local",'
              '"alias":"Office PC","platform":"Windows","lastMode":"files",'
              '"fileTargetConfirmation":"previous endpoint"}',
          saveProfile: (profile) async => saved = profile,
          connectDesktop: (_) {},
          streamingAvailable: false,
          translate: (name) => name,
        ),
      ),
    ));

    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit device'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'new-pc.local');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(jsonDecode(saved!), {
      'peerId': 'office',
      'host': 'new-pc.local',
      'alias': 'Office PC',
      'platform': 'Windows',
      'lastMode': 'files',
    });
  });

  testWidgets('saving streaming settings preserves metadata and confirmation',
      (tester) async {
    String? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"office","host":"pc.local",'
              '"alias":"Office PC","platform":"Windows","lastMode":"files",'
              '"fileTargetConfirmation":"confirmed endpoint"}',
          saveProfile: (profile) async => saved = profile,
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));

    await tester.tap(find.byTooltip('Streaming settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('1920x1080').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(jsonDecode(saved!), {
      'peerId': 'office',
      'host': 'pc.local',
      'alias': 'Office PC',
      'platform': 'Windows',
      'lastMode': 'files',
      'streamProfile': {'resolution': '1920x1080'},
      'fileTargetConfirmation': 'confirmed endpoint',
    });
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
