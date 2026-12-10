import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

({int backspaces, String text})? iosSoftKeyboardEdit(
    String previousText, TextEditingValue value) {
  if (value.isComposingRangeValid && !value.composing.isCollapsed) return null;
  if (value.text == previousText) return null;

  final previous = previousText.characters.iterator;
  final current = value.text.characters.iterator;
  var commonLength = 0;
  while (previous.moveNext() &&
      current.moveNext() &&
      previous.current == current.current) {
    commonLength += current.current.length;
  }
  return (
    backspaces: previousText.substring(commonLength).characters.length,
    text: value.text.substring(commonLength),
  );
}
