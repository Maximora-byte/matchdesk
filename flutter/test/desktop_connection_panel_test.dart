import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' show MyTheme, gFFI, initGlobalFFI;
import 'package:flutter_hbb/common/matchdesk_device_selection.dart';
import 'package:flutter_hbb/desktop/pages/connection_page.dart';
import 'package:flutter_hbb/desktop/widgets/desktop_connection_layout.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/main.dart' show clientAppBuilder;
import 'package:flutter_hbb/mobile/widgets/windows_pc_profile_card.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

class _Binding extends Fake implements RustdeskImpl {
  static const initialProfile =
      '{"peerId":"123456789","host":"","alias":"Studio PC"}';
  String profile = initialProfile;
  Completer<void>? pendingSave;

  @override
  Future<void> setLocalFlutterOption(
      {required String k, required String v, dynamic hint}) async {
    if (k == WindowsPcProfileCard.profileOptionKey) {
      await pendingSave?.future;
      profile = v;
    }
  }

  @override
  dynamic noSuchMethod(Invocation call) {
    switch (call.memberName) {
      case #translate:
        return call.namedArguments[#name];
      case #isOutgoingOnly:
        return true;
      case #isDisableAb:
      case #isDisableAccount:
      case #isDisableGroupPanel:
      case #mainIsOptionFixed:
        return false;
      case #getLocalFlutterOption:
        return call.namedArguments[#k] == WindowsPcProfileCard.profileOptionKey
            ? profile
            : '';
      case #mainGetBuildinOption:
      case #mainGetLocalOption:
        return '';
      case #mainIsUsingPublicServer:
      case #optionSynced:
        return Future.value(false);
      case #mainGetOption:
      case #mainGetTemporaryPassword:
      case #mainGetLastRemoteId:
        return Future.value('');
      case #mainGetConnectStatus:
        return Future.value('{"status_num":1,"video_conn_count":0}');
      case #mainLoadRecentPeers:
      case #queryOnlines:
        return Future<void>.value();
    }
    return super.noSuchMethod(call);
  }
}

Future<void> _showConnectionPage(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(ChangeNotifierProvider.value(
    value: gFFI.peerTabModel,
    child: GetMaterialApp(
      theme: MyTheme.lightTheme,
      home: Scaffold(
        body: LayoutBuilder(builder: (context, constraints) {
          // Model DesktopHomePage's sidebar without its native controls.
          final idWidthGrowth =
              (MediaQuery.textScalerOf(context).scale(22) - 22).clamp(0, 24) *
                  5;
          final sidebarWidth = constraints.maxWidth >= 1080 ? 248.0 : 208.0;
          return Row(children: [
            SizedBox(width: sidebarWidth + idWidthGrowth),
            const VerticalDivider(width: 1),
            const Expanded(child: ConnectionPage()),
          ]);
        }),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final binding = _Binding();

  setUpAll(() async {
    platformFFI.setBindingForTesting(binding);
    await initGlobalFFI();
  });
  setUp(() {
    binding.profile = _Binding.initialProfile;
    binding.pendingSave = null;
  });

  final windows = TargetPlatformVariant({TargetPlatform.windows});

  testWidgets('layout docks a 400 wide workspace', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> show(Widget? workspace) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DesktopConnectionLayout(
            connectionForm: const SizedBox(),
            peers: const SizedBox(),
            workspace: workspace,
          ),
        ),
      ));
    }

    final workspace = find.byKey(const Key('ws'));
    await show(const SizedBox(key: Key('ws')));
    expect(tester.getSize(workspace).width, 400);

    await show(null);
    expect(workspace, findsNothing);
  });

  testWidgets('wide desktop shows the device panel inline', (tester) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _showConnectionPage(tester, const Size(1440, 900));

    final card = find.byType(WindowsPcProfileCard);
    expect(card, findsOneWidget);
    expect(tester.getSize(card).width, 400);
    final backdrop = find.ancestor(
      of: card,
      matching: find.byWidgetPredicate((widget) =>
          widget is Ink &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).gradient is LinearGradient),
    );
    expect(backdrop, findsOneWidget);
    expect(tester.getSize(backdrop).width, 400);
    expect(tester.widget<WindowsPcProfileCard>(card).framed, isTrue);
    expect(MatchDeskDeviceSelection.workspaceMounted, isTrue);
    expect(find.text('Remote Computer'), findsNothing);

    tester.view.physicalSize = const Size(1180, 900);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(ConnectionPage)).width, 931);
    expect(card, findsOneWidget);
    expect(find.text('Remote Computer'), findsNothing);

    tester.view.physicalSize = const Size(1179, 900);
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(backdrop, findsNothing);
    expect(MatchDeskDeviceSelection.workspaceMounted, isFalse);
    expect(find.text('Remote Computer'), findsOneWidget);

    tester.platformDispatcher.textScaleFactorTestValue = 2;
    tester.view.physicalSize = const Size(1180, 340);
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 8));
    expect(MatchDeskDeviceSelection.workspaceMounted, isFalse);
  }, variant: windows);

  testWidgets('narrow desktop keeps the dialog without a nested frame',
      (tester) async {
    await _showConnectionPage(tester, const Size(1000, 700));

    await tester.tap(find.text('Remote Computer'));
    await tester.pumpAndSettle();

    final card = find.descendant(
      of: find.byType(DesktopDeviceWorkspaceDialog),
      matching: find.byType(WindowsPcProfileCard),
    );
    expect(card, findsOneWidget);
    expect(tester.widget<WindowsPcProfileCard>(card).framed, isFalse);
    expect(find.text('Studio PC'), findsOneWidget);

    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
    expect(find.byType(WindowsPcProfileCard), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Close'));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.byType(WindowsPcProfileCard), findsOneWidget);
    expect(find.text('Studio PC'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 8));
  }, variant: windows);

  testWidgets('docking reads a device edit saved as the dialog closes',
      (tester) async {
    await _showConnectionPage(tester, const Size(1000, 700));
    await tester.tap(find.text('Remote Computer'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit device'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Device name'), 'Updated Studio PC');

    final pending = binding.pendingSave = Completer<void>();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1180, 900);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    pending.complete();
    await tester.pumpAndSettle();

    expect(find.byType(DesktopDeviceWorkspaceDialog), findsNothing);
    expect(find.text('Updated Studio PC'), findsOneWidget);
    expect(find.text('Studio PC'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 8));
  }, variant: windows);

  testWidgets('device workspace stays accessible as the window narrows',
      (tester) async {
    var openedWorkspace = false;

    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    Future<void> show(double width, {double scale = 1}) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpWidget(MaterialApp(
        builder: clientAppBuilder((_, child) => child!),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: DesktopConnectionPanel(
                title: const Text('Control remote desktop'),
                workspaceAction: OutlinedButton(
                  onPressed: () => openedWorkspace = true,
                  child: const Text('Remote computer'),
                ),
                child: const TextField(),
              ),
            ),
          ),
        ),
      ));
    }

    final title = find.text('Control remote desktop');
    final workspaceAction =
        find.widgetWithText(OutlinedButton, 'Remote computer');

    await show(600);
    expect(tester.getCenter(workspaceAction).dy, tester.getCenter(title).dy);

    await show(278);
    expect(tester.getTopLeft(workspaceAction).dy,
        greaterThan(tester.getBottomLeft(title).dy));
    expect(tester.getTopLeft(find.byType(TextField)).dy,
        greaterThan(tester.getBottomLeft(workspaceAction).dy));
    await tester.tap(workspaceAction);
    expect(openedWorkspace, isTrue);

    await show(600, scale: 1.8);
    expect(tester.getTopLeft(workspaceAction).dy,
        greaterThan(tester.getBottomLeft(title).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('device workspace scrolls while its close action stays visible',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(460, 360);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: Builder(
      builder: (context) => TextButton(
          onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => DesktopDeviceWorkspaceDialog(
                  closeLabel: 'Close',
                  child: LayoutBuilder(
                      builder: (context, constraints) => const SizedBox(
                          height: 800,
                          child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Text('Last device')))),
                ),
              ),
          child: const Text('Open')),
    )));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(0, -750));
    await tester.pumpAndSettle();
    expect(find.text('Last device').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopDeviceWorkspaceDialog), findsNothing);
  });
}
