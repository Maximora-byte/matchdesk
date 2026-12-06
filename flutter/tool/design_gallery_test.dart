import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' show MyTheme;
import 'package:flutter_hbb/common/matchdesk_device.dart';
import 'package:flutter_hbb/common/matchdesk_device_selection.dart';
import 'package:flutter_hbb/common/matchdesk_stream_profile.dart';
import 'package:flutter_hbb/common/matchdesk_tokens.dart';
import 'package:flutter_hbb/common/widgets/matchdesk_mark.dart';
import 'package:flutter_hbb/desktop/pages/connection_page.dart'
    show DesktopConnectionPanel;
import 'package:flutter_hbb/desktop/widgets/desktop_connection_layout.dart';
import 'package:flutter_hbb/mobile/widgets/connection_workspace.dart';
import 'package:flutter_hbb/mobile/widgets/device_workspace/mode_action_bar.dart';
import 'package:flutter_hbb/mobile/widgets/mobile_home_shell.dart';
import 'package:flutter_hbb/mobile/widgets/windows_pc_profile_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

const _devices = [
  (name: 'phone', size: Size(390, 844), platform: TargetPlatform.iOS),
  (name: 'tablet', size: Size(1180, 820), platform: TargetPlatform.iOS),
  (name: 'desktop', size: Size(1440, 900), platform: TargetPlatform.windows),
];

const _zh = {
  'Connection': '连接',
  'Settings': '设置',
  'Control remote desktop': '控制远程桌面',
  'Remote desktop': '远程桌面',
  'Full control and clipboard': '完整控制 · 剪贴板',
  'Stream': '串流',
  'Low latency and gamepad': '低延迟 · 手柄',
  'Stream preset': '串流预设',
  'Office preset': '办公预设',
  'Game preset': '游戏预设',
  'Custom': '自定义',
  'Files': '文件',
  'Send and receive': '收发文件',
  'Stream address': '串流地址',
  'Pair streaming': '串流配对',
  'Device details': '设备详情',
  'More actions': '更多操作',
  'Add device': '添加设备',
  'Edit device': '编辑设备',
  'Remove device': '移除设备',
  'Device name': '设备名称',
  'Stream not set up': '未设置串流',
  'Set up streaming': '设置串流',
  'Privacy required': '需防窥',
  'Device is offline': '设备离线',
  'No devices yet': '还没有设备',
  'Pick a device from the list': '从列表选择一台设备',
  'Switch to streaming': '切换到串流',
  'Start Privacy Screensaver': '启动隐私屏保',
  'Back': '返回',
  'Performance overlay': '性能浮层',
  'Touch layout': '触控布局',
  'Reset': '重置',
  'Touch controls are hidden': '触控按键已隐藏',
  'Remote ID': '远程 ID',
  'Online': '在线',
  'Offline': '离线',
  'Streaming settings': '串流设置',
};

const _robotoFamily = 'Gallery Roboto';
const _cjkFamily = 'Gallery CJK';

Future<ByteData> _fontFile(String filename) async =>
    ByteData.sublistView(await File(filename).readAsBytes());

Future<void> _loadFonts() async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot == null || flutterRoot.isEmpty) {
    throw StateError('Set FLUTTER_ROOT to the Flutter SDK directory.');
  }
  final materialFonts =
      path.join(flutterRoot, 'bin', 'cache', 'artifacts', 'material_fonts');
  final cjkFont = Platform.environment['MD_GALLERY_CJK_FONT'] ??
      r'C:\Windows\Fonts\simhei.ttf';
  await Future.wait([
    (FontLoader(_robotoFamily)
          ..addFont(_fontFile(path.join(materialFonts, 'roboto-regular.ttf'))))
        .load(),
    (FontLoader('MaterialIcons')
          ..addFont(
            _fontFile(path.join(materialFonts, 'materialicons-regular.otf')),
          ))
        .load(),
    (FontLoader(_cjkFamily)..addFont(_fontFile(cjkFont))).load(),
  ]);
}

ThemeData _galleryTheme(ThemeData theme) {
  TextTheme withGalleryFonts(TextTheme textTheme) => textTheme.apply(
        fontFamily: _robotoFamily,
        fontFamilyFallback: const [_cjkFamily],
      );

  return theme.copyWith(
    textTheme: withGalleryFonts(theme.textTheme),
    primaryTextTheme: withGalleryFonts(theme.primaryTextTheme),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  for (final device in _devices) {
    for (final brightness in Brightness.values) {
      for (final language in ['en', 'zh']) {
        for (final scale in [1.0, 2.0]) {
          final name =
              '${device.name}-${brightness.name}-$language-$scale-shell';
          testWidgets(name, (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = device.size;
            addTearDown(tester.view.resetDevicePixelRatio);
            addTearDown(tester.view.resetPhysicalSize);

            final chinese = language == 'zh';
            String translate(String key) => chinese ? _zh[key] ?? key : key;
            final studio = MatchDeskDevice(
              '100001',
              'studio.local',
              alias: chinese ? '书房 PC' : 'Studio PC',
              platform: 'Windows',
              streamProfile: const MatchDeskStreamProfile(requirePrivacy: true)
                  .withPreset(MatchDeskStreamProfile.game),
            );
            final office = MatchDeskDevice(
              '100002',
              '',
              alias: chinese ? '办公笔记本' : 'Office laptop',
              platform: 'Windows',
            );
            final workspace = MatchDeskWorkspace(
              {studio.peerId: studio, office.peerId: office},
              studio.peerId,
            );
            final selection = MatchDeskDeviceSelection.selected;
            addTearDown(() => selection.value = null);

            MatchDeskPeerSummary summarize(MatchDeskDevice profile) => (
                  id: profile.peerId,
                  title: profile.alias,
                  platform: profile.platform,
                  online: profile == studio,
                );

            final desktop = device.platform == TargetPlatform.windows;
            final idField = TextField(
              decoration: InputDecoration(labelText: translate('Remote ID')),
            );
            final detail = WindowsPcProfileCard(
              initialProfile: workspace.encode(),
              registerForSelection: true,
              peerSummary: summarize(studio),
              saveProfile: (_) async {},
              connectDesktop: (_) {},
              connectFiles: (_) {},
              translate: translate,
            );
            final peers = ValueListenableBuilder(
              valueListenable: selection,
              builder: (context, selected, _) => SingleChildScrollView(
                child: Column(children: [
                  for (final profile in workspace.devices.values)
                    ListTile(
                      key: ValueKey(profile.peerId),
                      leading: Icon(mdPlatformIcon(profile.platform)),
                      title: Text(profile.alias),
                      subtitle: Text(
                        translate(profile == studio ? 'Online' : 'Offline'),
                      ),
                      selected:
                          (selected?.id ?? studio.peerId) == profile.peerId,
                      onTap: () => selection.value = summarize(profile),
                    ),
                ]),
              ),
            );

            await tester.pumpWidget(MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: _galleryTheme(MyTheme.lightTheme),
              darkTheme: _galleryTheme(MyTheme.darkTheme),
              themeMode: brightness == Brightness.dark
                  ? ThemeMode.dark
                  : ThemeMode.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                ),
                child: child!,
              ),
              home: desktop
                  ? Scaffold(
                      body: Builder(
                        builder: (context) => Row(children: [
                          SizedBox(
                            width: 280,
                            child: ColoredBox(
                              color: Theme.of(context).colorScheme.surface,
                            ),
                          ),
                          const VerticalDivider(width: 1),
                          Expanded(
                            child: DesktopConnectionLayout(
                              connectionForm: DesktopConnectionPanel(
                                title:
                                    Text(translate('Control remote desktop')),
                                child: idField,
                              ),
                              peers: peers,
                              workspace: detail,
                              footer: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text(translate('Online')),
                              ),
                            ),
                          ),
                        ]),
                      ),
                    )
                  : MobileHomeShell(
                      title: const MatchDeskMark(),
                      destinations: [
                        (
                          icon: const Icon(Icons.devices_outlined),
                          label: translate('Connection'),
                        ),
                        (
                          icon: const Icon(Icons.settings_outlined),
                          label: translate('Settings'),
                        ),
                      ],
                      selectedIndex: 0,
                      onSelected: (_) {},
                      body: ConnectionWorkspace(
                        selection: selection,
                        idField: idField,
                        detail: detail,
                        peers: peers,
                      ),
                    ),
            ));
            await tester.pumpAndSettle();

            expect(find.text(translate('Privacy required')), findsOneWidget);
            expect(
                find.text(
                    '${translate('Game preset')} · 1080p · 120 fps · 40 Mbps'),
                findsOneWidget);
            expect(find.text(studio.host), findsNothing);
            expect(
                tester
                    .widget<ModeActionBar>(find.byType(ModeActionBar))
                    .preferred,
                MdMode.stream);
            _expectNoTruncation(tester);
            await expectLater(find.byType(MaterialApp),
                matchesGoldenFile('gallery/$name.png'));

            final officePeer = find.widgetWithText(ListTile, office.alias);
            if (officePeer.evaluate().isEmpty) {
              await tester.scrollUntilVisible(officePeer, 150,
                  scrollable: find
                      .descendant(
                        of: find.byType(CustomScrollView),
                        matching: find.byType(Scrollable),
                      )
                      .first);
            }
            await tester.ensureVisible(officePeer);
            await tester.tap(officePeer);
            await tester.pumpAndSettle();

            expect(find.text(translate('Set up streaming')), findsOneWidget);
            expect(
                tester
                    .widget<ModeActionBar>(find.byType(ModeActionBar))
                    .preferred,
                MdMode.desktop);
            _expectNoTruncation(tester);
          }, variant: TargetPlatformVariant.only(device.platform));
        }
      }
    }
  }
}

void _expectNoTruncation(WidgetTester tester) {
  expect(tester.takeException(), isNull);
  final paragraphs = tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  );
  for (final paragraph in paragraphs) {
    expect(paragraph.didExceedMaxLines, isFalse,
        reason: paragraph.text.toPlainText());
  }
}
