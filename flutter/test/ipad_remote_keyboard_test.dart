import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/ipad_remote_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('opening the remote keyboard requests typing without Scribble',
      (tester) async {
    final controller = TextEditingController(text: '111');
    final focusNode = FocusNode();
    final canvasFocusNode = FocusNode();
    final keyboardKey = GlobalKey<EditableTextState>();
    addTearDown(controller.dispose);
    addTearDown(focusNode.dispose);
    addTearDown(canvasFocusNode.dispose);

    var keyboardOpen = false;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.iOS),
      home: Scaffold(
        body: StatefulBuilder(builder: (context, setState) {
          return Stack(children: [
            Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (context) => FocusScope(
                    autofocus: true,
                    child: Focus(
                      autofocus: true,
                      focusNode: canvasFocusNode,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ],
            ),
            TextButton(
              onPressed: () {
                if (keyboardOpen) {
                  keyboardKey.currentState!.requestKeyboard();
                } else {
                  setState(() => keyboardOpen = true);
                }
              },
              child: const Text('Keyboard'),
            ),
            if (keyboardOpen)
              PositionedDirectional(
                start: 0,
                bottom: 0,
                child: IPadRemoteKeyboard(
                  editorKey: keyboardKey,
                  controller: controller,
                  focusNode: focusNode,
                ),
              )
          ]);
        }),
      ),
    ));

    await tester.pumpAndSettle();
    expect(canvasFocusNode.hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.text('Keyboard'));
    await tester.pumpAndSettle();
    expect(focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.widget<EditableText>(find.byKey(keyboardKey)).scribbleEnabled,
        isFalse);

    controller.value = const TextEditingValue(
      text: '111ni',
      selection: TextSelection.collapsed(offset: 5),
      composing: TextRange(start: 3, end: 5),
    );
    tester.testTextInput.log.clear();
    await tester.tap(find.text('Keyboard'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.log.map((call) => call.method),
        contains('TextInput.show'));
    expect(controller.value.composing, const TextRange(start: 3, end: 5));
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
}
