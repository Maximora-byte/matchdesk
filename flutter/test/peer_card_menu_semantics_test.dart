import 'dart:async';
import 'dart:ui' show PointerDeviceKind, SemanticsAction;

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/matchdesk_device_selection.dart';
import 'package:flutter_hbb/common/widgets/peer_card.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _PeerBinding extends Fake implements RustdeskImpl {
  final connectionIds = <String>[];

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;

  @override
  Future<String> mainHandleRelayId({required String id, dynamic hint}) {
    connectionIds.add(id);
    return Completer<String>().future;
  }

  @override
  dynamic noSuchMethod(Invocation call) {
    switch (call.memberName) {
      case #isDisableAb:
      case #isDisableAccount:
      case #isDisableGroupPanel:
        return false;
      case #getLocalFlutterOption:
      case #mainGetBuildinOption:
      case #mainGetLocalOption:
        return '';
    }
    return super.noSuchMethod(call);
  }
}

void main() {
  const doubleClickInterval = Duration(milliseconds: 75);
  const dragOffset = Offset(150, 0);
  // Keep pointer cases semantics-off to cover parent/child gesture competition.
  // VM taps bypass browser click-to-semantics conversion; verify that in a browser.
  for (final action in ['physical clicks', 'semantic tap', 'keyboard']) {
    testWidgets('More $action opens once without connecting the card',
        (tester) async {
      var opened = 0;
      var connected = 0;
      await tester.pumpWidget(MaterialApp(
        home: Material(
          child: GestureDetector(
            excludeFromSemantics: true,
            onTap: () {},
            onDoubleTap: () => connected++,
            onLongPress: () {},
            child: Builder(builder: (context) {
              return Center(
                  child: build_more(context, onTap: () {
                opened++;
                showMenu<void>(
                  context: context,
                  position: RelativeRect.fill,
                  items: const [PopupMenuItem(child: Text('Connect'))],
                );
              }));
            }),
          ),
        ),
      ));
      final button = find.byIcon(Icons.more_vert);
      final position = tester.getCenter(button);
      if (action == 'semantic tap') {
        final node = tester.getSemantics(button);
        node.owner!.performAction(node.id, SemanticsAction.tap);
      } else if (action == 'keyboard') {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      } else {
        await tester.tapAt(position,
            kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        expect(opened, 0, reason: 'A secondary click must not open More');
        await tester.dragFrom(position, dragOffset,
            kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(opened, 0, reason: 'Dragging out must cancel the More tap');
        await tester.tapAt(position, kind: PointerDeviceKind.mouse);
      }
      expect(opened, 1,
          reason: 'More must not wait for a possible double click');
      await tester.pump();
      if (action == 'physical clicks') {
        await tester.pump(doubleClickInterval);
        await tester.tapAt(position, kind: PointerDeviceKind.mouse);
      }
      await tester.pumpAndSettle();
      expect({'menu': opened, 'connection': connected},
          {'menu': 1, 'connection': 0});
    }, semanticsEnabled: action != 'physical clicks');
  }

  test('peer summaries prefer alias, hostname, then formatted ID', () {
    final peer = Peer.fromJson({
      'id': '123456789',
      'alias': 'Studio',
      'hostname': 'studio-pc',
      'platform': 'Windows',
    })
      ..online = true;

    expect(MatchDeskDeviceSelection.summarize(peer), (
      id: '123456789',
      title: 'Studio',
      platform: 'Windows',
      online: true,
    ));
    peer.alias = '';
    expect(MatchDeskDeviceSelection.summarize(peer).title, 'studio-pc');
    peer.hostname = '';
    expect(MatchDeskDeviceSelection.summarize(peer).title, '123 456 789');
  });

  test('only the last workspace detaching clears the selected peer', () async {
    addTearDown(() => MatchDeskDeviceSelection.selected.value = null);
    MatchDeskDeviceSelection.attach();
    MatchDeskDeviceSelection.attach();
    final peer = (id: '123456789', title: 'Studio', platform: '', online: true);
    MatchDeskDeviceSelection.selected.value = peer;

    MatchDeskDeviceSelection.detach();
    expect(MatchDeskDeviceSelection.workspaceMounted, isTrue);
    expect(MatchDeskDeviceSelection.selected.value, peer);

    MatchDeskDeviceSelection.detach();
    expect(MatchDeskDeviceSelection.workspaceMounted, isFalse);
    await Future<void>.value();
    expect(MatchDeskDeviceSelection.selected.value, isNull);
  });

  testWidgets('grid subtitle drops a duplicated hostname', (tester) async {
    final initialPortrait = stateGlobal.isPortrait.value;
    final initialUiType = peerCardUiType.value;
    final initialHideUsername = hideUsernameOnCard;
    final initialTest = isTest;
    addTearDown(() {
      stateGlobal.isPortrait.value = initialPortrait;
      peerCardUiType.value = initialUiType;
      hideUsernameOnCard = initialHideUsername;
      isTest = initialTest;
    });
    isTest = true;
    platformFFI.setBindingForTesting(_PeerBinding());
    await initGlobalFFI();
    stateGlobal.isPortrait.value = false;
    peerCardUiType.value = PeerUiType.grid;
    hideUsernameOnCard = null;
    final duplicate =
        Peer.fromJson({'id': 'Studio PC', 'hostname': 'Studio PC'})
          ..online = true;
    final distinct = Peer.fromJson({
      'id': '123456789',
      'alias': 'Office',
      'username': 'alex',
      'hostname': 'office-pc',
    });

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: gFFI.peerTabModel,
      child: MaterialApp(
        home: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final peer in [duplicate, distinct])
                SizedBox(
                  width: 220,
                  height: 160,
                  child: RecentPeerCard(peer: peer),
                ),
            ],
          ),
        ),
      ),
    ));

    expect(find.text('Studio PC'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Online · Studio PC'), findsNothing);
    expect(find.text('Offline · alex@office-pc'), findsOneWidget);
  });

  testWidgets('a workspace tap selects and outlines a peer in both layouts',
      (tester) async {
    final ffi = _PeerBinding();
    final initialPortrait = stateGlobal.isPortrait.value;
    final initialMobile = isMobile;
    final initialTest = isTest;
    addTearDown(() {
      stateGlobal.isPortrait.value = initialPortrait;
      isMobile = initialMobile;
      isTest = initialTest;
      MatchDeskDeviceSelection.selected.value = null;
    });
    isTest = true;
    platformFFI.setBindingForTesting(ffi);
    await initGlobalFFI();
    stateGlobal.isPortrait.value = true;
    isMobile = true;
    final peer = Peer.fromJson({'id': '123456789', 'alias': 'Studio'});
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: gFFI.peerTabModel,
      child: MaterialApp(
        home: Center(
          child: SizedBox(width: 320, child: RecentPeerCard(peer: peer)),
        ),
      ),
    ));

    await tester.tap(find.text('Studio'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(ffi.connectionIds, ['123456789']);
    expect(MatchDeskDeviceSelection.selected.value, isNull);
    ffi.connectionIds.clear();

    MatchDeskDeviceSelection.attach();
    addTearDown(MatchDeskDeviceSelection.detach);
    final observedIds = <String?>[];
    void onSelection() =>
        observedIds.add(MatchDeskDeviceSelection.selected.value?.id);
    MatchDeskDeviceSelection.selected.addListener(onSelection);
    addTearDown(
        () => MatchDeskDeviceSelection.selected.removeListener(onSelection));

    await tester.tap(find.text('Studio'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(MatchDeskDeviceSelection.selected.value?.id, '123456789');
    expect(ffi.connectionIds, isEmpty);
    final card = find.byType(Card);
    final primary = Theme.of(tester.element(card)).colorScheme.primary;
    final shape = tester.widget<Card>(card).shape as OutlinedBorder;
    expect(shape.side, BorderSide(color: primary, width: 2));

    await tester.tap(find.text('Studio'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(observedIds, ['123456789', '123456789']);

    stateGlobal.isPortrait.value = false;
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((widget) {
      final decoration = switch (widget) {
        Container(:final foregroundDecoration) => foregroundDecoration,
        DecoratedBox(:final decoration) => decoration,
        _ => null,
      };
      final border = decoration is BoxDecoration ? decoration.border : null;
      return border is Border &&
          border.top == BorderSide(color: primary, width: 2);
    }), findsWidgets);

    MatchDeskDeviceSelection.selected.value = null;
    await tester.tap(find.text('Studio'));
    await tester.pump(doubleClickInterval);
    await tester.tap(find.text('Studio'));
    await tester.pumpAndSettle();
    expect(ffi.connectionIds, ['123456789']);
    expect(MatchDeskDeviceSelection.selected.value, isNull);

    gFFI.peerTabModel.setMultiSelectionMode(true);
    gFFI.peerTabModel.setShiftDown(true);
    await tester.pump();
    await tester.tap(find.text('Studio'));
    await tester.pumpAndSettle();
    expect(gFFI.peerTabModel.selectedPeers, [peer]);
    expect(MatchDeskDeviceSelection.selected.value, isNull);

    await tester.longPress(find.text('Studio'));
    expect(gFFI.peerTabModel.selectedPeers, isEmpty);
    expect(MatchDeskDeviceSelection.selected.value, isNull);
  });
}
