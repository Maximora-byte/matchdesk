import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/connection_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('device workspace stays accessible as the window narrows',
      (tester) async {
    var openedWorkspace = false;

    Future<void> show(double width, {double scale = 1}) =>
        tester.pumpWidget(MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
            ),
            child: child!,
          ),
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
}
