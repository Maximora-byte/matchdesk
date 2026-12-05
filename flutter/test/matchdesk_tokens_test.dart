import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/matchdesk_tokens.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color first, Color second) {
  final firstLuminance = first.computeLuminance();
  final secondLuminance = second.computeLuminance();
  final lighter = math.max(firstLuminance, secondLuminance);
  final darker = math.min(firstLuminance, secondLuminance);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  test('mode palettes meet WCAG AA in both themes', () {
    for (final (name, colors) in [
      ('light', MdModeColors.light),
      ('dark', MdModeColors.dark),
    ]) {
      for (final mode in MdMode.values) {
        final palette = colors.of(mode);
        expect(
            _contrast(palette.fill, palette.onFill), greaterThanOrEqualTo(4.5),
            reason: '$name ${mode.name} fill');
        expect(_contrast(palette.container, palette.onContainer),
            greaterThanOrEqualTo(4.5),
            reason: '$name ${mode.name} container');
      }
    }
  });

  test('status colors are readable on the theme surface', () {
    for (final (theme, colors) in [
      (MyTheme.lightTheme, MdModeColors.light),
      (MyTheme.darkTheme, MdModeColors.dark),
    ]) {
      final surface = theme.colorScheme.surface;
      for (final (name, color) in [
        ('success', colors.success),
        ('warning', colors.warning),
        ('danger', colors.danger),
      ]) {
        expect(_contrast(color, surface), greaterThanOrEqualTo(4.5),
            reason: '${theme.brightness.name} $name on surface');
      }
    }
  });

  test('themes register MatchDesk mode colors', () {
    expect(MyTheme.lightTheme.extension<MdModeColors>(), MdModeColors.light);
    expect(MyTheme.darkTheme.extension<MdModeColors>(), MdModeColors.dark);
  });
}
