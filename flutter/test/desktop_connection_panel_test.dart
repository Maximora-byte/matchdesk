import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/connection_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/main.dart' show clientAppBuilder;

void main() {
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
