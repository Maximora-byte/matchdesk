import 'package:flutter_hbb/common/matchdesk_native_labels.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('native label delivery matches the source manifest', () {
    expect(
      matchDeskNativeLabels((source) => source),
      kMatchDeskNativeLabelSources,
    );
  });

  test('native format translations preserve exactly one object placeholder',
      () {
    for (final translation in [
      '正在查找 %@…',
      '正在查找 %@ %d',
      '正在查找',
      '正在查找 %@ %@',
    ]) {
      final labels = matchDeskNativeLabels(
        (source) => source == 'Looking for %@…' ? translation : source,
      );
      expect(
        labels['lookingFor'],
        translation == '正在查找 %@…' ? translation : 'Looking for %@…',
      );
    }
  });
}
