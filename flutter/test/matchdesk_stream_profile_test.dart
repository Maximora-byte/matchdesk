import 'package:flutter_hbb/common/matchdesk_stream_profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('matches presets by their video settings only', () {
    expect(MatchDeskStreamProfile.office.preset, MatchDeskStreamPreset.office);
    expect(MatchDeskStreamProfile.game.preset, MatchDeskStreamPreset.game);
    expect(const MatchDeskStreamProfile(fps: 90).preset,
        MatchDeskStreamPreset.custom);
    expect(const MatchDeskStreamProfile().preset, MatchDeskStreamPreset.custom);
  });

  test('replaces video settings and preserves other stream preferences', () {
    final profile = const MatchDeskStreamProfile(
      requirePrivacy: true,
      swapCommandControl: true,
      swapButtons: true,
      trackpad: false,
      codec: 'HEVC',
      displayMode: 'windowed',
      hdr: true,
    ).withPreset(MatchDeskStreamProfile.game);

    expect(profile.toJson(), {
      'resolution': '1920x1080',
      'fps': 120,
      'bitrate': 40000,
      'hdr': false,
      'requirePrivacy': true,
      'swapCommandControl': true,
      'swapButtons': true,
      'trackpad': false,
      'codec': 'HEVC',
      'displayMode': 'windowed',
    });
    expect(profile.preset, MatchDeskStreamPreset.game);
  });

  test('iOS display modes are never sent as Android or Qt dimensions', () {
    for (final mode in ['matchDisplay', 'matchSafeArea']) {
      final profile = MatchDeskStreamProfile.fromJson({
        'resolution': mode,
        'fps': 60,
      });
      expect(profile.embeddedArguments(), {'resolution': mode, 'fps': 60});
      expect(profile.androidArguments(), {'fps': 60});
      expect(profile.summary(embedded: false), '60 fps');
      expect(profile.desktopArguments(), ['--fps', '60']);
    }
  });

  test('summarizes configured video settings in display units', () {
    expect(MatchDeskStreamProfile.game.summary(), '1080p · 120 fps · 40 Mbps');
    expect(const MatchDeskStreamProfile(fps: 90).summary(), '90 fps');
    expect(const MatchDeskStreamProfile().summary(), '');
    expect(mdResolutionLabel('3840x2160'), '4K');
  });
}
