import 'package:flutter_hbb/common/matchdesk_stream_profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('high quality presets are explicit, round trip and preserve privacy',
      () {
    const old = MatchDeskStreamProfile(
      codec: 'H.264',
      requirePrivacy: true,
      swapCommandControl: true,
    );
    for (final (preset, name, resolution, fps) in [
      (
        MatchDeskStreamProfile.ultra,
        MatchDeskStreamPreset.ultra,
        '3840x2160',
        60
      ),
      (
        MatchDeskStreamProfile.wide,
        MatchDeskStreamPreset.wide,
        '2560x1600',
        120
      ),
    ]) {
      final saved =
          MatchDeskStreamProfile.fromJson(old.withPreset(preset).toJson());
      expect(saved.preset, name);
      expect(saved.embeddedArguments(), {
        'resolution': resolution,
        'fps': fps,
        'bitrate': 80000,
        'codec': 'HEVC',
        'hdr': false,
        'requirePrivacy': true,
        'swapCommandControl': true,
      });
    }
    expect(const MatchDeskStreamProfile().toJson(), isEmpty);
  });

  test('only the bundled Qt player receives 4:4:4 and its high bitrate', () {
    final profile = MatchDeskStreamProfile.fromJson({
      'resolution': '2560x1600',
      'fps': 120,
      'codec': 'AV1',
      'hdr': true,
      'yuv444': true,
      'bitrate': 200000,
    });
    expect(profile.desktopArguments(bundledWindows: true), [
      '--resolution',
      '2560x1600',
      '--fps',
      '120',
      '--bitrate',
      '200000',
      '--video-codec',
      'AV1',
      '--hdr',
      '--yuv444',
    ]);
    expect(profile.desktopArguments(),
        ['--resolution', '2560x1600', '--fps', '120']);
    expect(profile.summary(embedded: false, externalQt: true),
        '2560×1600 · 120 fps');
    expect(profile.summary(embedded: false),
        '2560×1600 · 120 fps · 200 Mbps · AV1 · HDR · 4:4:4');
    expect(
        MatchDeskStreamProfile.ultra.summary(embedded: false, externalQt: true),
        '4K · 60 fps · 80 Mbps · HEVC');
    expect(profile.androidArguments(), {
      'width': 2560,
      'height': 1600,
      'fps': 120,
      'codec': 'av1',
    });
    expect(profile.embeddedArguments(), {
      'resolution': '2560x1600',
      'fps': 120,
      'codec': 'AV1',
      'hdr': true,
    });
    expect(MatchDeskStreamProfile.fromJson(profile.toJson()).yuv444, isTrue);
  });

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
