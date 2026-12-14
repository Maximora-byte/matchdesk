import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/matchdesk_native_labels.dart';
import 'package:flutter_hbb/common/matchdesk_tokens.dart';
import 'package:flutter_hbb/mobile/widgets/windows_pc_profile_card.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('rustdesk/moonlight');
const _streamLabels = kMatchDeskNativeLabelSources;

Future<void> _chooseDeviceAction(WidgetTester tester, String action) async {
  await tester.tap(find.byTooltip('More actions'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  const filesMode = Key('md-mode-files');

  testWidgets('remembers the last mode per device', (tester) async {
    var saved = '{"peerId":"office","host":"pc.local"}';
    final opened = <String>[];
    Future<void> mount() => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: WindowsPcProfileCard(
              initialProfile: saved,
              saveProfile: (profile) async => saved = profile,
              connectDesktop: (_) {},
              connectFiles: (id) {
                expect(jsonDecode(saved)['lastMode'], 'files');
                opened.add(id);
              },
              translate: (name) => name,
            ),
          ),
        ));

    await mount();
    await tester.tap(find.byKey(filesMode));
    await tester.pumpAndSettle();
    expect(opened, ['office']);
    expect(jsonDecode(saved)['lastMode'], 'files');

    await tester.pumpWidget(const SizedBox.shrink());
    await mount();
    final tile = tester.widget<Material>(find.descendant(
      of: find.byKey(filesMode),
      matching: find.byType(Material),
    ));
    expect(tile.color, MdModeColors.light.files);
  }, variant: ios);

  testWidgets('a failed preference write still launches the chosen mode',
      (tester) async {
    final saving = Completer<void>();
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"office","host":"pc.local"}',
          saveProfile: (_) => saving.future,
          connectDesktop: opened.add,
          translate: (name) => name,
        ),
      ),
    ));

    await tester.tap(find.text('Remote desktop'));
    expect(opened, isEmpty);
    saving.completeError(StateError('storage unavailable'));
    await tester.pumpAndSettle();
    expect(opened, ['office']);
  }, variant: ios);

  testWidgets('subtitle shows platform and ID for named devices',
      (tester) async {
    Future<void> mount(String profile) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: WindowsPcProfileCard(
              key: ValueKey(profile),
              initialProfile: profile,
              saveProfile: (_) async {},
              connectDesktop: (_) {},
              translate: (name) => name,
            ),
          ),
        ));

    await mount('{"peerId":"842716390","host":"pc.local",'
        '"alias":"书房 PC","platform":"Windows"}');
    expect(find.text('书房 PC'), findsOneWidget);
    expect(find.text('Windows · 842 716 390'), findsOneWidget);

    await mount(
        '{"peerId":"842716390","host":"pc.local","platform":"Windows"}');
    expect(find.text('842 716 390'), findsOneWidget);
    expect(find.text('Windows'), findsOneWidget);
  }, variant: ios);

  testWidgets('stream tile summarizes the saved preset', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"office","host":"pc.local",'
              '"streamProfile":{"resolution":"1920x1080","fps":120,'
              '"bitrate":40000,"hdr":false}}',
          saveProfile: (_) async {},
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));
    expect(
        find.text('Game preset · 1080p · 120 fps · 40 Mbps'), findsOneWidget);
    expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Game preset'))
            .selected,
        isTrue);
  }, variant: ios);

  testWidgets('external Qt fallback shows only usable video settings',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"office","host":"pc.local",'
              '"streamProfile":{"resolution":"2560x1600","fps":120,'
              '"bitrate":200000,"codec":"AV1","hdr":true,"yuv444":true}}',
          saveProfile: (_) async =>
              fail('Fallback must not rewrite the profile'),
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));
    expect(find.text('2560×1600 · 120 fps'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('preset chips switch without losing privacy', (tester) async {
    String? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"office","host":"pc.local",'
              '"streamProfile":{"requirePrivacy":true}}',
          saveProfile: (value) async => saved = value,
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));
    final custom = find.widgetWithText(Chip, 'Custom');
    expect(custom, findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Custom'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Office preset'));
    await tester.pumpAndSettle();

    expect(jsonDecode(saved!)['streamProfile'], {
      'requirePrivacy': true,
      'resolution': '1920x1080',
      'fps': 60,
      'bitrate': 20000,
      'hdr': false,
    });
    expect(custom, findsNothing);
  }, variant: ios);

  testWidgets(
      'both high-quality shortcuts save HEVC settings for the selected PC',
      (tester) async {
    String? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile:
              '{"peerId":"pc","host":"pc.local","streamProfile":{"codec":"H.264","requirePrivacy":true}}',
          saveProfile: (profile) async => saved = profile,
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));
    for (final (label, resolution, fps) in [
      ('4K · 60 fps · 80 Mbps', '3840x2160', 60),
      ('2560×1600 · 120 fps · HEVC', '2560x1600', 120),
    ]) {
      final chip = find.widgetWithText(ChoiceChip, label);
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
      expect(jsonDecode(saved!)['streamProfile'], {
        'resolution': resolution,
        'fps': fps,
        'bitrate': 80000,
        'codec': 'HEVC',
        'hdr': false,
        'requirePrivacy': true,
      });
    }
  }, variant: ios);

  testWidgets('preset bar hides without a stream address', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"office","host":""}',
          saveProfile: (_) async {},
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));
    expect(find.byType(ChoiceChip), findsNothing);
  }, variant: ios);

  testWidgets('preset chips wrap with full tap targets at two times text size',
      (tester) async {
    final view = tester.view;
    view.devicePixelRatio = 1;
    view.physicalSize = const Size(320, 800);
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: false),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(2),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: WindowsPcProfileCard(
            initialProfile: '{"peerId":"office","host":"pc.local"}',
            saveProfile: (_) async {},
            connectDesktop: (_) {},
            translate: (name) => name,
          ),
        ),
      ),
    ));
    final office = find.widgetWithText(ChoiceChip, 'Office preset');
    final game = find.widgetWithText(ChoiceChip, 'Game preset');
    for (final chip in [office, game]) {
      final size = tester.getSize(chip);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    }
    expect(tester.getTopLeft(game).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(office).dy));
    expect(tester.takeException(), isNull);
  }, variant: ios);

  testWidgets('header shows alias and privacy while details hide endpoints',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"office","host":"pc.local",'
              '"alias":"Studio PC","streamProfile":{"requirePrivacy":true}}',
          saveProfile: (_) async {},
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));

    expect(find.text('Studio PC'), findsOneWidget);
    expect(find.text('Remote Computer'), findsNothing);
    expect(find.text('Privacy required'), findsOneWidget);
    expect(find.text('Remote ID'), findsNothing);
    expect(find.text('pc.local'), findsNothing);
    await tester.tap(find.byKey(const Key('md-device-details')));
    await tester.pumpAndSettle();
    expect(find.text('Remote ID'), findsOneWidget);
    expect(find.text('pc.local'), findsOneWidget);
  }, variant: ios);

  testWidgets('stream disabled without an address explains why',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"office","host":""}',
          saveProfile: (_) async {},
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));

    expect(
        tester
            .widget<InkWell>(find.descendant(
              of: find.byKey(const Key('md-mode-stream')),
              matching: find.byType(InkWell),
            ))
            .onTap,
        isNull);
    expect(find.text('Stream not set up'), findsWidgets);
    expect(find.text('Set up streaming'), findsOneWidget);
  }, variant: ios);

  testWidgets(
      'legacy device joins the workspace and profile actions follow selection',
      (tester) async {
    const legacy = '{"peerId":"legacy","host":"gaming-pc.local",'
        '"tailnetHost":"100.64.0.1","streamProfile":{"fps":60}}';
    String? saved;
    final opened = <String>[];
    Future<void> mount(String profile) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: WindowsPcProfileCard(
              initialProfile: profile,
              saveProfile: (profile) async => saved = profile,
              connectDesktop: opened.add,
              connectFiles: (id) => opened.add('file:$id'),
              translate: (name) => name,
            ),
          ),
        ));

    await mount(legacy);
    await tester.pumpAndSettle();
    await _chooseDeviceAction(tester, 'Add device');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Remote ID or direct address'),
        'legacy');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('ID already exists'), findsOneWidget);
    expect(saved, isNull);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Remote ID or direct address'),
        'office');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(jsonDecode(saved!), {
      'devices': [
        jsonDecode(legacy),
        {'peerId': 'office', 'host': ''}
      ],
      'selectedId': 'office',
    });
    await tester.tap(find.text('Remote desktop'));
    await tester.pumpAndSettle();
    final game = tester.widget<InkWell>(find.descendant(
      of: find.byKey(const Key('md-mode-stream')),
      matching: find.byType(InkWell),
    ));
    expect(game.onTap, isNull);
    await tester.tap(find.byKey(const Key('matchdesk-selected-device')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('legacy').hitTestable().last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(opened, ['office', 'file:legacy']);
    expect(jsonDecode(saved!)['selectedId'], 'legacy');

    await tester.pumpWidget(const SizedBox.shrink());
    await mount(saved!);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remote desktop'));
    await tester.pumpAndSettle();
    expect(opened.last, 'legacy');
    for (var index = 0; index < 2; index++) {
      await _chooseDeviceAction(tester, 'Remove device');
      await tester.tap(find.widgetWithText(TextButton, 'Remove'));
      await tester.pumpAndSettle();
    }
    expect(jsonDecode(saved!), {'devices': []});
    expect(find.text('Remote desktop'), findsNothing);
  }, variant: ios);

  testWidgets('LAN address opens desktop and files for the same device',
      (tester) async {
    String? saved;
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '',
          saveProfile: (value) async => saved = value,
          connectDesktop: (id) => opened.add('desktop:$id'),
          connectFiles: (id) => opened.add('file:$id'),
          translate: (name) => name,
          streamingAvailable: false,
        ),
      ),
    ));
    await tester.tap(find.text('Add device'));
    await tester.pumpAndSettle();
    final endpoint =
        find.widgetWithText(TextFormField, 'Remote ID or direct address');
    await tester.enterText(endpoint, 'office.local:65536');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    await tester.enterText(endpoint, 'office.local:21118');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(jsonDecode(saved!), {'peerId': 'office.local:21118', 'host': ''});
    await tester.tap(find.text('Remote desktop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(opened, [
      'desktop:office.local:21118',
      'file:office.local:21118',
    ]);
  }, variant: ios);

  for (final address in [
    '192.168.1.20:25001',
    'office.local:25002',
    'fd00::',
    '[::1]',
    '[::1]:25003',
    '::ffff:192.168.1.20',
  ]) {
    testWidgets('device card routes $address to desktop and files',
        (tester) async {
      final opened = <String>[];
      String? saved;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: WindowsPcProfileCard(
            initialProfile: '',
            saveProfile: (profile) async => saved = profile,
            connectDesktop: (peer) => opened.add('desktop:$peer'),
            connectFiles: (peer) => opened.add('files:$peer'),
            translate: (name) => name,
            streamingAvailable: false,
          ),
        ),
      ));

      await tester.tap(find.text('Add device'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Remote ID or direct address'),
          address);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved, isNotNull);
      expect(jsonDecode(saved!)['peerId'], address);
      await tester.tap(find.text('Remote desktop'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Files'));
      await tester.pumpAndSettle();
      expect(opened, ['desktop:$address', 'files:$address']);
    }, variant: ios);
  }

  testWidgets('remote desktop stays available without the streaming engine',
      (tester) async {
    String? opened;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"office","host":"gaming-pc.local"}',
          saveProfile: (_) async {},
          connectDesktop: (id) => opened = id,
          translate: (name) => name,
          streamingAvailable: false,
        ),
      ),
    ));
    await tester.tap(find.text('Remote desktop'));
    await tester.pumpAndSettle();
    expect(opened, 'office');
    expect(find.text('Stream'), findsNothing);
    expect(find.byTooltip('Streaming settings'), findsNothing);
  }, variant: ios);

  testWidgets('iOS keeps display matching per PC and passes the mode at launch',
      (tester) async {
    var saved = '{"peerId":"pc","host":"gaming-pc.local",'
        '"streamProfile":{"requirePrivacy":true}}';
    Map? launched;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'open') launched = call.arguments['streamProfile'];
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    Future<void> mount() => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: WindowsPcProfileCard(
              initialProfile: saved,
              saveProfile: (value) async => saved = value,
              connectDesktop: (_) {},
              translate: (key) => key,
            ),
          ),
        ));

    await mount();
    for (final entry in const {
      'matchDisplay': 'Match display resolution',
      'matchSafeArea': 'Match safe area resolution',
    }.entries) {
      await tester.tap(find.byTooltip('Streaming settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(entry.value).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await mount();
      expect(find.text(entry.value), findsOneWidget);
      await tester.tap(find.text('Stream'));
      await tester.pumpAndSettle();
      expect(launched, {'resolution': entry.key, 'requirePrivacy': true});
    }
  }, variant: ios);

  testWidgets('Android saves a per-device profile and explains manual handoff',
      (tester) async {
    String? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"pc","host":"gaming-pc.local"}',
          saveProfile: (profile) async {
            saved = profile;
          },
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));
    await tester.tap(find.byTooltip('Streaming settings'));
    await tester.pumpAndSettle();
    expect(find.text('Apply these settings in Moonlight on Android.'),
        findsOneWidget);
    expect(find.text('Display mode'), findsNothing);
    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('1920x1080').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(jsonDecode(saved!), {
      'peerId': 'pc',
      'host': 'gaming-pc.local',
      'streamProfile': {'resolution': '1920x1080'},
    });
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Android device card launches in-app with its saved profile',
      (tester) async {
    const channel = MethodChannel('com.maximora.matchdesk/moonlight');
    MethodCall? launch;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'available') return true;
      launch = call;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"pc","host":"gaming-pc.local",'
              '"streamProfile":{"codec":"HEVC","fps":90,"trackpad":false}}',
          saveProfile: (_) async {},
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(
        find.text('Paste the copied host address in Moonlight.'), findsNothing);
    await tester.tap(find.byTooltip('Streaming settings'));
    await tester.pumpAndSettle();
    expect(find.text('Copy to clipboard'), findsNothing);
    expect(find.text('Display mode'), findsNothing);
    expect(find.text('Codec'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stream'));
    await tester.pumpAndSettle();
    expect(launch?.method, 'openStream');
    expect(launch?.arguments, {
      'address': 'gaming-pc.local',
      'fps': 90,
      'codec': 'hevc',
      'trackpad': false,
    });

    await _chooseDeviceAction(tester, 'Edit device');
    await tester.tap(find.text('Use Tailscale for game streaming'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '100.70.8.9');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stream'));
    await tester.pumpAndSettle();
    expect((launch?.arguments as Map)['address'], '100.70.8.9');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets(
      'device shortcuts open file and terminal sessions for the saved ID',
      (tester) async {
    final launched = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"123456789/r","host":"gaming-pc.local"}',
          saveProfile: (_) async {},
          connectDesktop: (id) => launched.add('desktop:$id'),
          connectFiles: (id) => launched.add('files:$id'),
          connectTerminal: (id) => launched.add('terminal:$id'),
          translate: (name) => name,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    await _chooseDeviceAction(tester, 'Terminal (beta)');
    await tester.pumpAndSettle();
    expect(launched, ['files:123456789/r', 'terminal:123456789/r']);
  }, variant: ios);

  testWidgets('paired host actions stack on a narrow screen with larger text',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(2),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: Center(
          child: SingleChildScrollView(
            child: SizedBox(
              width: 375,
              child: WindowsPcProfileCard(
                initialProfile: '{"peerId":"pc","host":"gaming-pc.local"}',
                saveProfile: (_) async {},
                connectDesktop: (_) {},
                translate: (name) => name,
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final desktop = find.byKey(const Key('md-mode-desktop'));
    final games = find.byKey(const Key('md-mode-stream'));
    expect(tester.getSize(desktop).width, greaterThan(320));
    expect(tester.getSize(desktop).width, tester.getSize(games).width);
    expect(tester.getTopLeft(games).dy,
        greaterThan(tester.getBottomLeft(desktop).dy));
    expect(tester.takeException(), isNull);
  }, variant: ios);

  testWidgets('wide profiles align endpoints and keep both actions visible',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"123456789","host":"gaming-pc.local"}',
          saveProfile: (_) async {},
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('md-device-details')));
    await tester.pumpAndSettle();
    final id = tester.getTopLeft(find.text('Remote ID'));
    final sunshine = tester.getTopLeft(find.text('Stream address'));
    expect(sunshine.dy, id.dy);
    expect(sunshine.dx, greaterThan(id.dx));
    expect(find.text('Remote desktop'), findsOneWidget);
    expect(find.text('Stream'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: ios);

  test('the profile requires an available native Moonlight bridge', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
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
      if (call.method != 'open') throw MissingPluginException();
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
    await tester.tap(find.text('Add device'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Remote ID or direct address'),
        '123 456 789');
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
    await tester.tap(find.text('Remote desktop'));
    await tester.pumpAndSettle();
    expect(connectedId, '123456789');
    expect(streamCall, isNull);

    await tester.tap(find.text('Stream'));
    await tester.pumpAndSettle();
    expect(streamCall?.method, 'open');
    expect(streamCall?.arguments,
        {'host': 'gaming-pc.local', 'labels': _streamLabels});
    expect(connectedId, '123456789');
  }, variant: ios);

  testWidgets('editing the RustDesk ID preserves required stream privacy',
      (tester) async {
    MethodCall? launch;
    String? saved;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method != 'open') throw MissingPluginException();
      launch = call;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"office","host":"gaming-pc.local",'
              '"streamProfile":{"fps":120,"requirePrivacy":true}}',
          saveProfile: (profile) async => saved = profile,
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));

    await _chooseDeviceAction(tester, 'Edit device');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Remote ID or direct address'),
        'updated');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(jsonDecode(saved!), {
      'peerId': 'updated',
      'host': 'gaming-pc.local',
      'streamProfile': {'requirePrivacy': true},
    });

    await tester.tap(find.text('Stream'));
    await tester.pumpAndSettle();
    expect(launch?.arguments, {
      'host': 'gaming-pc.local',
      'streamProfile': {'requirePrivacy': true},
      'labels': _streamLabels,
    });
  }, variant: ios);

  testWidgets('resume banner only shows for its device after file handoff',
      (tester) async {
    const certificate =
        '3475ba1daacff2f92c8f5a6f8cf5fe26cc676daf3bbc7252d5b9b99f46604bb6';
    final launches = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method != 'open') throw MissingPluginException();
      launches.add(call.arguments);
      return launches.length == 1
          ? {'certificateDigest': certificate, 'appId': '7'}
          : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          return WindowsPcProfileCard(
            initialProfile: '{"selectedId":"office","devices":['
                '{"peerId":"office","host":"gaming-pc.local",'
                '"streamProfile":{"fps":120,"requirePrivacy":true}},'
                '{"peerId":"laptop","host":"laptop.local"}]}',
            saveProfile: (_) async {},
            connectDesktop: (_) {},
            connectFiles: (_) => Navigator.of(context).push(MaterialPageRoute(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close file page'),
                ),
              ),
            )),
            translate: (name) => name,
          );
        }),
      ),
    ));

    await tester.tap(find.text('Stream'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close file page'));
    await tester.pumpAndSettle();
    expect(launches, hasLength(1));

    final banner = find.byKey(const Key('md-resume-banner'));
    final picker = find.byKey(const Key('matchdesk-selected-device'));
    expect(banner, findsOneWidget);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('laptop').hitTestable().last);
    await tester.pumpAndSettle();
    expect(tester.widget<DropdownButton<String>>(picker).value, 'laptop');
    expect(banner, findsNothing);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('office').hitTestable().last);
    await tester.pumpAndSettle();
    expect(tester.widget<DropdownButton<String>>(picker).value, 'office');
    expect(banner, findsOneWidget);
    await tester.tap(find.descendant(
      of: banner,
      matching: find.widgetWithText(FilledButton, 'Resume stream'),
    ));
    await tester.pumpAndSettle();
    expect(launches.last, {
      'host': 'gaming-pc.local',
      'streamProfile': {'requirePrivacy': true, 'fps': 120},
      'openFilesTitle': 'Leave stream and transfer files',
      'labels': _streamLabels,
      'resumeAppId': '7',
      'resumeCertificateDigest': certificate,
    });
  }, variant: ios);

  testWidgets(
      'stream file handoff confirms the saved endpoint and host identity',
      (tester) async {
    const certificate =
        '3475ba1daacff2f92c8f5a6f8cf5fe26cc676daf3bbc7252d5b9b99f46604bb6';
    const newCertificate =
        '2550da82ee952ebbdde2eb0b72c51dcb0af2345962ed401d16158291df314876';
    var result = Completer<String?>();
    var storedProfile = '{"peerId":"office-rustdesk","host":"sunshine.local"}';
    var serverIdentity = 'first-id-server';
    final opened = <String>[];
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method != 'open') throw MissingPluginException();
      calls.add(call);
      return result.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    Future<void> mount() => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: WindowsPcProfileCard(
              initialProfile: storedProfile,
              saveProfile: (profile) async => storedProfile = profile,
              connectDesktop: (_) {},
              connectFiles: opened.add,
              readRustDeskIdentity: (_) async => serverIdentity,
              translate: (name) => name,
            ),
          ),
        ));

    await mount();
    await tester.tap(find.text('Stream'));
    await tester.pump();
    expect(opened, isEmpty);
    expect(calls.single.arguments, {
      'host': 'sunshine.local',
      'openFilesTitle': 'Leave stream and transfer files',
      'labels': _streamLabels,
    });
    result.complete(null);
    await tester.pumpAndSettle();
    expect(opened, isEmpty);

    Future<void> requestFiles(String fingerprint) async {
      result = Completer<String?>();
      await tester.tap(find.text('Stream'));
      await tester.pump();
      result.complete(fingerprint);
      await tester.pumpAndSettle();
    }

    await requestFiles(certificate);
    expect(opened, isEmpty);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(opened, ['office-rustdesk']);

    await tester.pumpWidget(const SizedBox.shrink());
    await mount();
    await requestFiles(certificate);
    expect(opened, ['office-rustdesk', 'office-rustdesk']);

    serverIdentity = 'second-id-server';
    await requestFiles(certificate);
    expect(opened, ['office-rustdesk', 'office-rustdesk']);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    serverIdentity = 'first-id-server';

    await requestFiles(newCertificate);
    expect(opened, ['office-rustdesk', 'office-rustdesk']);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(opened, ['office-rustdesk', 'office-rustdesk']);
  }, variant: ios);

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
    await tester.tap(find.text('Stream'));
    await tester.pumpAndSettle();
    expect(find.text('Close the current stream and retry.'), findsOneWidget);
  }, variant: ios);

  testWidgets('Tailnet selection preserves the LAN address and validates IPv4',
      (tester) async {
    var savedProfile = '{"peerId":"pc-rustdesk","host":"gaming-pc.local"}';
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        _channel,
        (call) async =>
            call.method == 'tailnetAvailable' ? true : {'state': 'Running'});
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: savedProfile,
          saveProfile: (profile) async => savedProfile = profile,
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await _chooseDeviceAction(tester, 'Edit device');
    await tester.tap(find.text('Use Tailscale for game streaming'));
    await tester.pumpAndSettle();

    for (final invalid in [
      '100.63.255.255',
      '100.128.0.0',
      '100.64.0.1:47984'
    ]) {
      await tester.enterText(find.byType(TextFormField).last, invalid);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter the Tailscale IPv4 address.'), findsOneWidget);
      expect(jsonDecode(savedProfile)['useTailnet'], isNull);
    }
    await tester.enterText(find.byType(TextFormField).last, ' 100.64.0.1 ');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(jsonDecode(savedProfile), {
      'peerId': 'pc-rustdesk',
      'host': 'gaming-pc.local',
      'tailnetHost': '100.64.0.1',
      'useTailnet': true,
    });

    await _chooseDeviceAction(tester, 'Edit device');
    await tester.tap(find.text('Use Tailscale for game streaming'));
    await tester.pumpAndSettle();
    expect(
        find.widgetWithText(TextFormField, 'gaming-pc.local'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(jsonDecode(savedProfile)['useTailnet'], isNot(true));
    expect(jsonDecode(savedProfile)['tailnetHost'], '100.64.0.1');
  }, variant: ios);

  testWidgets('Tailnet login is explicit and streaming uses its saved peer',
      (tester) async {
    var state = 'NeedsLogin';
    var loginCount = 0;
    String? connectedId;
    MethodCall? streamCall;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      switch (call.method) {
        case 'tailnetAvailable':
          return true;
        case 'tailnetLogin':
          loginCount++;
          return {'state': state};
        case 'tailnetStatus':
          return {'state': state};
        case 'open':
          streamCall = call;
          return null;
      }
      throw MissingPluginException();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"pc-rustdesk","host":"gaming-pc.local",'
              '"tailnetHost":"100.127.255.254","useTailnet":true}',
          saveProfile: (_) async {},
          connectDesktop: (id) => connectedId = id,
          buildWakeAction: (peerId, useTailnet) =>
              Text('Wake route: $peerId / $useTailnet'),
          translate: (name) => name,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Wake route: pc-rustdesk / true'), findsNothing);
    await tester.tap(find.byKey(const Key('md-device-details')));
    await tester.pumpAndSettle();
    expect(find.text('Wake route: pc-rustdesk / true'), findsOneWidget);
    await tester.tap(find.byKey(const Key('md-device-details')));
    await tester.pumpAndSettle();
    expect(loginCount, 0);
    await tester.tap(find.text('Stream'), warnIfMissed: false);
    expect(streamCall, isNull);

    await tester.tap(find.text('Sign in to Tailscale'));
    await tester.pumpAndSettle();
    expect(loginCount, 1);
    state = 'Running';
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Remote desktop'));
    await tester.pumpAndSettle();
    expect(connectedId, 'pc-rustdesk');
    expect(streamCall, isNull);
    await tester.tap(find.text('Stream'));
    await tester.pumpAndSettle();
    expect(streamCall?.arguments, {
      'host': '100.127.255.254',
      'useTailnet': true,
      'labels': _streamLabels,
    });
  }, variant: ios);

  testWidgets('a missing Tailnet bridge requires an explicit switch to LAN',
      (tester) async {
    MethodCall? streamCall;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method != 'open') throw MissingPluginException();
      streamCall = call;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WindowsPcProfileCard(
          initialProfile: '{"peerId":"pc-rustdesk","host":"gaming-pc.local",'
              '"tailnetHost":"100.64.0.1","useTailnet":true}',
          saveProfile: (_) async {},
          connectDesktop: (_) {},
          translate: (name) => name,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to Tailscale'), findsNothing);
    expect(
        find.text(
            'Tailscale is unavailable in this build. Edit the Windows PC to use its LAN address.'),
        findsOneWidget);
    await tester.tap(find.text('Stream'), warnIfMissed: false);
    expect(streamCall, isNull);
    await _chooseDeviceAction(tester, 'Edit device');
    await tester.tap(find.text('Use Tailscale for game streaming'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stream'));
    await tester.pumpAndSettle();
    expect(streamCall?.arguments,
        {'host': 'gaming-pc.local', 'labels': _streamLabels});
  }, variant: ios);
}
