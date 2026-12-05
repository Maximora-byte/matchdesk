import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/desktop_home_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const message = 'Install MatchDesk to start the service automatically when '
      'this computer restarts and make it available for remote connections.';
  final desktopTheme =
      ThemeData(useMaterial3: false, visualDensity: VisualDensity.compact);

  testWidgets(
      'installation notice keeps its text and action in one compact row',
      (tester) async {
    var installed = false;
    await tester.pumpWidget(MaterialApp(
      theme: desktopTheme,
      home: Material(
        child: Center(
          child: SizedBox(
            width: 208,
            child: DesktopInstallNotice(
              message: message,
              actionLabel: 'Install',
              onAction: () => installed = true,
            ),
          ),
        ),
      ),
    ));

    final warning = find.byIcon(Icons.warning_amber_rounded);
    final text = find.text(message);
    final action = find.widgetWithText(TextButton, 'Install');
    expect(warning, findsOneWidget);
    expect(tester.getCenter(warning).dy, tester.getCenter(action).dy);
    expect(tester.widget<Text>(text).maxLines, 2);
    expect(tester.widget<Text>(text).overflow, TextOverflow.ellipsis);
    expect(find.byTooltip(message), findsOneWidget);
    expect(tester.getSize(action).height, greaterThanOrEqualTo(44));
    await tester.tap(action);
    expect(installed, isTrue);
  });

  testWidgets(
      'installation notice actions fit the sidebar at two times text size',
      (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final selected = <String>[];
    await tester.pumpWidget(MaterialApp(
      theme: desktopTheme,
      home: Material(
        child: Center(
          child: SizedBox(
            width: 208,
            child: DesktopInstallNotice(
              title: 'Status',
              message: message,
              actionLabel: 'Update',
              onAction: () => selected.add('update'),
              helpLabel: 'Changelog',
              onHelp: () => selected.add('help'),
              closeLabel: 'Close',
              onClose: () => selected.add('close'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.widgetWithText(TextButton, 'Update'));
    await tester.tap(find.widgetWithText(TextButton, 'Changelog'));
    await tester.tap(find.byTooltip('Close'));
    expect(selected, ['update', 'help', 'close']);
    expect(tester.takeException(), isNull);
  });
}
