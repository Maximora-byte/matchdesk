import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/matchdesk_privacy_screensaver.dart';
import 'package:flutter_hbb/desktop/widgets/privacy_screensaver_controls.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('chooses and resets the image using the local screen saver',
      (tester) async {
    var image = PrivacyScreensaverImage.black;
    final selections = <String>[];
    String? picked;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PrivacyScreensaverControls(
          translate: (source) => source,
          readImage: () async => image,
          start: () async {},
          chooseImage: () async => picked,
          saveImage: (path) async {
            selections.add(path);
            image = PrivacyScreensaverImage.custom;
          },
          resetImage: () async => image = PrivacyScreensaverImage.black,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Black background'), findsOneWidget);
    await tester.tap(find.text('Choose screensaver image'));
    await tester.pumpAndSettle();
    expect(selections, isEmpty);

    picked = r'C:\Pictures\my privacy image.jpg';
    await tester.tap(find.text('Choose screensaver image'));
    await tester.pumpAndSettle();
    expect(selections, [picked]);
    expect(find.text('Custom image'), findsOneWidget);

    await tester.tap(find.text('Use black screensaver'));
    await tester.pumpAndSettle();
    expect(find.text('Black background'), findsOneWidget);
  });

  testWidgets('a start in progress disables repeats and an error is readable',
      (tester) async {
    final completion = Completer<void>();
    var launches = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PrivacyScreensaverControls(
          translate: (source) => source,
          readImage: () async => PrivacyScreensaverImage.black,
          start: () {
            launches++;
            return completion.future;
          },
          chooseImage: () async => null,
          saveImage: (_) async {},
          resetImage: () async {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final start =
        find.widgetWithText(ElevatedButton, 'Start Privacy Screensaver');
    await tester.tap(start);
    await tester.pump();
    expect(launches, 1);
    expect(tester.widget<ElevatedButton>(start).onPressed, isNull);
    completion.completeError(StateError('private source path'));
    await tester.pumpAndSettle();

    expect(
        find.text('Could not start the privacy screensaver.'), findsOneWidget);
    expect(find.textContaining('private source path'), findsNothing);
    expect(tester.widget<ElevatedButton>(start).onPressed, isNotNull);
  });

  testWidgets('unavailable helper exposes no actions', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PrivacyScreensaverControls(
          translate: (source) => source,
          readImage: () async => PrivacyScreensaverImage.unavailable,
          start: () => throw StateError('unavailable'),
          chooseImage: () => throw StateError('unavailable'),
          saveImage: (_) => throw StateError('unavailable'),
          resetImage: () => throw StateError('unavailable'),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('The privacy screensaver is unavailable on this PC.'),
        findsOneWidget);
    expect(find.text('Start Privacy Screensaver'), findsNothing);
  });
}
