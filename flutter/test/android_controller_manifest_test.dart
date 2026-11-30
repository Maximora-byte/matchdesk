import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('controller APK omits Android host services and screen capture', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final declarations = RegExp(r'''android:name\s*=\s*["']([^"']+)["']''')
        .allMatches(manifest)
        .map((attribute) => attribute.group(1));

    expect(declarations, contains('.MainActivity'));
    expect(declarations, contains('android.permission.INTERNET'));
    expect(declarations, contains('android.permission.RECORD_AUDIO'));
    expect(
      declarations,
      isNot(contains(anyOf([
        '.BootReceiver',
        '.MainService',
        '.InputService',
        '.PermissionRequestTransparentActivity',
        '.FloatingWindowService',
        'android.permission.FOREGROUND_SERVICE_MEDIA_PROJECTION',
        'android.permission.RECEIVE_BOOT_COMPLETED',
        'android.permission.SYSTEM_ALERT_WINDOW',
      ]))),
    );
  });
}
