import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/connection_workspace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('resizing into split view preserves input and peer actions',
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
          connection: const TextField(),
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
    await tester.enterText(field, 'workstation');
    expect(
        tester.getTopLeft(peer).dy, greaterThan(tester.getTopLeft(field).dy));
    view.physicalSize = const Size(1024, 768);
    await tester.pumpAndSettle();
    expect(
        tester.getTopLeft(peer).dx, greaterThan(tester.getTopRight(field).dx));
    expect(find.text('workstation'), findsOneWidget);
    await tester.tap(peer);
    expect(presses, 1);
    view.physicalSize = const Size(360, 640);
    await tester.pumpAndSettle();
    expect(find.text('workstation'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
