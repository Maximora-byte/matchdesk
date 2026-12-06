import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/mobile_home_shell.dart';
import 'package:flutter_test/flutter_test.dart';

const _destinations = [
  (icon: Icon(Icons.devices_outlined), label: 'Connections'),
  (icon: Icon(Icons.settings_outlined), label: 'Settings'),
];

Future<void> _showShell(
  WidgetTester tester,
  double width, {
  List<MobileShellDestination> destinations = _destinations,
  ValueChanged<int>? onSelected,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  await tester.pumpWidget(MaterialApp(
    home: MobileHomeShell(
      title: const Text('MatchDesk'),
      destinations: destinations,
      selectedIndex: 0,
      onSelected: onSelected ?? (_) {},
      body: const SizedBox(),
    ),
  ));
}

void main() {
  testWidgets('phone shows bottom navigation', (tester) async {
    await _showShell(tester, 390);

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });

  testWidgets('tablet shows a navigation rail', (tester) async {
    await _showShell(tester, 1024);

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('tapping the second destination reports its index',
      (tester) async {
    int? selected;
    await _showShell(tester, 390, onSelected: (value) => selected = value);
    await tester.tap(find.byIcon(Icons.settings_outlined));

    expect(selected, 1);
  });

  for (final width in [390.0, 1024.0]) {
    testWidgets('a single destination hides navigation at width $width',
        (tester) async {
      await _showShell(tester, width, destinations: [_destinations.first]);

      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(NavigationRail), findsNothing);
    });
  }
}
