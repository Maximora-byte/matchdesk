import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' show MyTheme;
import 'package:flutter_hbb/mobile/widgets/connection_workspace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('workspace paints its tonal backdrop in the local ink layer',
      (tester) async {
    for (final theme in [MyTheme.lightTheme, MyTheme.darkTheme]) {
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          body: const ConnectionWorkspace(
            idField: TextField(),
            detail: null,
            peers: SizedBox.expand(),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final workspace = find.byType(ConnectionWorkspace);
      final backdrop = find.descendant(
        of: workspace,
        matching: find.byWidgetPredicate((widget) =>
            widget is Ink &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).gradient is LinearGradient),
      );
      expect(backdrop, findsOneWidget);
      expect(tester.getSize(backdrop), tester.getSize(workspace));
      final inkLayer = find.ancestor(
        of: backdrop,
        matching:
            find.descendant(of: workspace, matching: find.byType(Material)),
      );
      expect(tester.widget<Material>(inkLayer).type, MaterialType.transparency);
      final decoration =
          tester.widget<Ink>(backdrop).decoration as BoxDecoration;
      final gradient = decoration.gradient! as LinearGradient;
      expect(gradient.colors.first, isNot(theme.scaffoldBackgroundColor));
      expect(gradient.colors.last, theme.scaffoldBackgroundColor);
    }
  });

  testWidgets('phone keeps a gap between the ID field and the device card',
      (tester) async {
    final view = tester.view;
    view.devicePixelRatio = 1;
    view.physicalSize = const Size(390, 844);
    addTearDown(view.resetDevicePixelRatio);
    addTearDown(view.resetPhysicalSize);
    const detail = Key('device-detail');

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: ConnectionWorkspace(
          idField: TextField(),
          detail: SizedBox(key: detail, height: 200),
          peers: SizedBox.expand(),
        ),
      ),
    ));

    final idBottom = tester.getBottomLeft(find.byType(TextField)).dy;
    final detailTop = tester.getTopLeft(find.byKey(detail)).dy;
    expect(detailTop - idBottom, greaterThanOrEqualTo(8));
  });

  testWidgets('wide workspace without device detail gives the list full width',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1180, 820);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    const peers = Key('peers');
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: ConnectionWorkspace(
          idField: TextField(),
          detail: null,
          peers: SizedBox.expand(key: peers),
        ),
      ),
    ));
    expect(tester.getSize(find.byKey(peers)).width, greaterThan(1000));
  });

  testWidgets(
      'resizing into split view preserves focused input and peer actions',
      (tester) async {
    final view = tester.view;
    view.devicePixelRatio = 1;
    view.physicalSize = const Size(390, 844);
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);
    var presses = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConnectionWorkspace(
          idField: const TextField(),
          detail: const Text('Device detail'),
          peers: Align(
            alignment: Alignment.topCenter,
            child: TextButton(
              onPressed: () => presses++,
              child: const Text('Peer'),
            ),
          ),
        ),
      ),
    ));
    final field = find.byType(TextField);
    final peer = find.text('Peer');
    final detail = find.text('Device detail');
    await tester.enterText(field, 'workstation');
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    editable.controller.selection = const TextSelection.collapsed(offset: 4);
    expect(tester.getTopLeft(field).dy, lessThan(tester.getTopLeft(detail).dy));
    expect(tester.getTopLeft(detail).dy, lessThan(tester.getTopLeft(peer).dy));
    for (final size in const [
      Size(1024, 768),
      Size(390, 844),
      Size(760, 768)
    ]) {
      view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(find.text('workstation'), findsOneWidget);
      expect(editable.focusNode.hasFocus, isTrue);
      expect(editable.controller.selection.baseOffset, 4);
      if (size.width >= 760) {
        expect(
            tester.getTopLeft(peer).dx, lessThan(tester.getTopLeft(detail).dx));
        expect(
            tester.getTopLeft(field).dy, lessThan(tester.getTopLeft(peer).dy));
      }
    }
    await tester.tap(peer);
    expect(presses, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selection scrolls the detail into view only on narrow screens',
      (tester) async {
    final view = tester.view;
    view.devicePixelRatio = 1;
    view.physicalSize = const Size(390, 844);
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);
    final selection = ValueNotifier<int>(0);
    addTearDown(selection.dispose);
    const detailKey = Key('detail');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConnectionWorkspace(
          selection: selection,
          idField: const SizedBox(height: 160),
          detail: const SizedBox(key: detailKey, height: 960),
          peers: Align(
            alignment: Alignment.topCenter,
            child: TextButton(
              onPressed: () => selection.value++,
              child: const Text('Select device'),
            ),
          ),
        ),
      ),
    ));
    final detail = find.byKey(detailKey, skipOffstage: false);
    final select = find.text('Select device');
    await tester.scrollUntilVisible(select, 200);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(detail).dy, lessThan(0));
    await tester.tap(select);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(detail).dy, closeTo(8, 0.1));

    view.physicalSize = const Size(1024, 768);
    await tester.pumpAndSettle();
    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(0, -120));
    await tester.pumpAndSettle();
    final detailTop = tester.getTopLeft(detail).dy;
    expect(detailTop, lessThan(0));
    await tester.tap(select);
    await tester.pumpAndSettle();
    expect(selection.value, 2);
    expect(tester.getTopLeft(detail).dy, detailTop);
    expect(tester.takeException(), isNull);
  });
}
