import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/widgets/remote_quality_editor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const uhd = RemoteQualityPreset.ultraHD;
  const fhd = RemoteQualityPreset.fullHD;
  final values = <(int, int, QualityMode?, bool?)>[];

  Future<void> show(WidgetTester tester, {bool supported = true}) async {
    values.clear();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            child: AlertDialog(
              scrollable: true,
              content: RemoteQualityEditor(
                percent: 80,
                fps: 30,
                mbps: null,
                current: fhd,
                available: {if (supported) uhd},
                trueColor: supported ? false : null,
                translate: (key) => key,
                onApply: (quality, fps, mode, color) async {
                  values.add((quality, fps, mode, color));
                },
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byType(DropdownButton<RemoteQualityPreset>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3840×2160 · 60 fps · 80 Mbps').last);
    await tester.pumpAndSettle();
  }

  Future<void> apply(WidgetTester tester) async {
    final button = find.text('Apply');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('4K preset changes resolution and bitrate only when applied',
      (tester) async {
    await show(tester);
    expect(values, isEmpty);
    final textMode = find.textContaining('Text clarity');
    await tester.ensureVisible(textMode);
    await tester.tap(textMode);
    await tester.pumpAndSettle();
    await apply(tester);
    expect(values.single, ((80 << 12) | 800, 60, uhd, true));
  });

  testWidgets('unsupported display keeps resolution and validates the target',
      (tester) async {
    await show(tester, supported: false);
    expect(find.text('Unsupported'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '121');
    await tester.pump();
    expect(tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNull);
    await tester.enterText(find.byType(TextField), '37');
    await tester.pump();
    await apply(tester);
    expect(values.single, (encodeQualityTarget(37, fhd), 60, null, null));
  });

  testWidgets('percentage mode sends only the legacy value', (tester) async {
    await show(tester);
    await tester.tap(find.text('%'));
    await tester.pumpAndSettle();
    await apply(tester);
    expect(values.single, (80, 60, null, false));
  });
}
