import 'package:flutter_hbb/desktop/widgets/update_progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('standard Windows builds link only to MatchDesk releases', () {
    expect(usesMatchDeskWindowsReleases(windows: true, customClient: false),
        isTrue);
    expect(matchDeskWindowsReleases.toString(),
        'https://github.com/Maximora-byte/matchdesk/releases');
  });

  test('other platforms and custom Windows clients keep their update policy',
      () {
    expect(usesMatchDeskWindowsReleases(windows: false, customClient: false),
        isFalse);
    expect(usesMatchDeskWindowsReleases(windows: true, customClient: true),
        isFalse);
  });
}
