import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/mobile/ios_soft_keyboard_edit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sends a Chinese candidate once when its composing range clears', () {
    const sentinel = '111';
    var previous = sentinel;
    final controller = TextEditingController(text: previous);
    addTearDown(controller.dispose);
    final edits = <({int backspaces, String text})>[];
    controller.addListener(() {
      final edit = iosSoftKeyboardEdit(previous, controller.value);
      if (edit != null) {
        edits.add(edit);
        previous = controller.text;
      }
    });

    controller.value = const TextEditingValue(
      text: '111nihao',
      composing: TextRange(start: 3, end: 8),
    );
    controller.value = const TextEditingValue(
      text: '111你好',
      composing: TextRange(start: 3, end: 5),
    );
    expect(edits, isEmpty);

    controller.clearComposing();
    controller.selection = const TextSelection.collapsed(offset: 5);
    expect(edits, [(backspaces: 0, text: '你好')]);
  });

  test('cancelling composition keeps previously committed text', () {
    const previous = '111你好';
    const composing = TextEditingValue(
      text: '111你好shi',
      composing: TextRange(start: 5, end: 8),
    );
    expect(iosSoftKeyboardEdit(previous, composing), isNull);
    expect(
        iosSoftKeyboardEdit(previous, const TextEditingValue(text: previous)),
        isNull);
    expect(
        iosSoftKeyboardEdit(previous, const TextEditingValue(text: '111你好世界')),
        (backspaces: 0, text: '世界'));
  });
}
