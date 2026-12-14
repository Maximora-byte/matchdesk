class MatchDeskStreamProfile {
  const MatchDeskStreamProfile({
    this.resolution,
    this.swapCommandControl,
    this.fps,
    this.bitrate,
    this.codec,
    this.displayMode,
    this.trackpad,
    this.swapButtons,
    this.hdr,
    this.yuv444,
    this.requirePrivacy = false,
  });

  static const office = MatchDeskStreamProfile(
    resolution: '1920x1080',
    fps: 60,
    bitrate: 20000,
    hdr: false,
  );
  static const game = MatchDeskStreamProfile(
    resolution: '1920x1080',
    fps: 120,
    bitrate: 40000,
    hdr: false,
  );

  static const ultra = MatchDeskStreamProfile(
    resolution: '3840x2160',
    fps: 60,
    bitrate: 80000,
    codec: 'HEVC',
    hdr: false,
  );
  static const wide = MatchDeskStreamProfile(
    resolution: '2560x1600',
    fps: 120,
    bitrate: 80000,
    codec: 'HEVC',
    hdr: false,
  );

  static const resolutions = [
    '1280x720',
    '1920x1080',
    '2560x1440',
    '2560x1600',
    '3840x2160',
  ];
  static const embeddedResolutions = [
    ...resolutions,
    'matchDisplay',
    'matchSafeArea',
  ];
  static const frameRates = [30, 60, 90, 120];
  static const embeddedFrameRates = [30, 60, 120];
  static const bitrates = [5000, 10000, 20000, 40000, 80000];
  static const windowsBitrates = [
    ...bitrates,
    100000,
    120000,
    150000,
    200000,
    300000,
    500000
  ];
  static const legacyCodecs = ['auto', 'H.264', 'HEVC'];
  static const codecs = [...legacyCodecs, 'AV1'];
  static const displayModes = ['fullscreen', 'windowed', 'borderless'];

  final String? resolution;
  final bool? swapCommandControl;
  final int? fps;
  final int? bitrate;
  final String? codec;
  final String? displayMode;
  final bool? trackpad;
  final bool? swapButtons;
  final bool? hdr;
  final bool? yuv444;
  final bool requirePrivacy;

  factory MatchDeskStreamProfile.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return const MatchDeskStreamProfile();
    return MatchDeskStreamProfile(
      resolution: _valid(value['resolution'], embeddedResolutions),
      swapCommandControl:
          _valid(value['swapCommandControl'], const [true, false]),
      fps: _valid(value['fps'], frameRates),
      bitrate: _valid(value['bitrate'], windowsBitrates),
      codec: _valid(value['codec'], codecs),
      displayMode: _valid(value['displayMode'], displayModes),
      trackpad: _valid(value['trackpad'], const [true, false]),
      swapButtons: _valid(value['swapButtons'], const [true, false]),
      hdr: _valid(value['hdr'], const [true, false]),
      yuv444: _valid(value['yuv444'], const [true, false]),
      requirePrivacy: value['requirePrivacy'] == true,
    );
  }

  static T? _valid<T>(Object? value, List<T> choices) =>
      value is T && choices.contains(value) ? value : null;

  Map<String, Object> toJson() => {
        if (requirePrivacy) 'requirePrivacy': true,
        if (resolution case final value?) 'resolution': value,
        if (swapCommandControl case final value?) 'swapCommandControl': value,
        if (fps case final value?) 'fps': value,
        if (bitrate case final value?) 'bitrate': value,
        if (codec case final value?) 'codec': value,
        if (displayMode case final value?) 'displayMode': value,
        if (trackpad case final value?) 'trackpad': value,
        if (swapButtons case final value?) 'swapButtons': value,
        if (hdr case final value?) 'hdr': value,
        if (yuv444 case final value?) 'yuv444': value,
      };

  bool get hasOverrides => toJson().isNotEmpty;

  Map<String, Object> embeddedArguments() => {
        if (requirePrivacy) 'requirePrivacy': true,
        if (swapCommandControl case final value?) 'swapCommandControl': value,
        if (swapButtons case final value?) 'swapButtons': value,
        if (_valid(resolution, embeddedResolutions) case final value?)
          'resolution': value,
        if (_valid(fps, embeddedFrameRates) case final value?) 'fps': value,
        if (_valid(bitrate, bitrates) case final value?) 'bitrate': value,
        if (_valid(codec, codecs) case final value?) 'codec': value,
        if (hdr case final value?) 'hdr': value,
      };

  Map<String, Object> androidArguments() {
    final dimensions = _valid(resolution, resolutions)?.split('x');
    return {
      if (dimensions != null) 'width': int.parse(dimensions[0]),
      if (dimensions != null) 'height': int.parse(dimensions[1]),
      if (_valid(fps, frameRates) case final value?) 'fps': value,
      if (_valid(bitrate, bitrates) case final value?)
        'bitrateMbps': value ~/ 1000,
      if (_valid(codec, codecs) case final value?)
        'codec': value == 'H.264' ? 'h264' : value.toLowerCase(),
      if (trackpad case final value?) 'trackpad': value,
      if (swapButtons case final value?) 'swapButtons': value,
    };
  }

  // Installed players may predate the bundled Qt player's CLI options.
  List<String> desktopArguments({bool bundledWindows = false}) => [
        if (_valid(resolution, resolutions) case final value?) ...[
          '--resolution',
          value,
        ],
        if (_valid(fps, frameRates) case final value?) ...[
          '--fps',
          value.toString(),
        ],
        if (_valid(bitrate, bundledWindows ? windowsBitrates : bitrates)
            case final value?) ...[
          '--bitrate',
          value.toString(),
        ],
        if (_valid(codec, bundledWindows ? codecs : legacyCodecs)
            case final value?) ...['--video-codec', value],
        if (bundledWindows && hdr != null) hdr! ? '--hdr' : '--no-hdr',
        if (bundledWindows && yuv444 != null)
          yuv444! ? '--yuv444' : '--no-yuv444',
        if (_valid(displayMode, displayModes) case final value?) ...[
          '--display-mode',
          value,
        ],
        if (trackpad case final value?)
          value ? '--touchscreen-trackpad' : '--no-touchscreen-trackpad',
        if (swapButtons case final value?)
          value ? '--swap-gamepad-buttons' : '--no-swap-gamepad-buttons',
      ];
}

enum MatchDeskStreamPreset { office, game, ultra, wide, custom }

extension MatchDeskStreamProfilePresets on MatchDeskStreamProfile {
  (String?, int?, int?, bool?) get _videoSettings =>
      (resolution, fps, bitrate, hdr);

  MatchDeskStreamPreset get preset {
    final settings = _videoSettings;
    if (settings == MatchDeskStreamProfile.office._videoSettings) {
      return MatchDeskStreamPreset.office;
    }
    if (settings == MatchDeskStreamProfile.game._videoSettings) {
      return MatchDeskStreamPreset.game;
    }
    if (codec == 'HEVC' &&
        settings == MatchDeskStreamProfile.ultra._videoSettings) {
      return MatchDeskStreamPreset.ultra;
    }
    if (codec == 'HEVC' &&
        settings == MatchDeskStreamProfile.wide._videoSettings) {
      return MatchDeskStreamPreset.wide;
    }
    return MatchDeskStreamPreset.custom;
  }

  MatchDeskStreamProfile withPreset(MatchDeskStreamProfile preset) =>
      MatchDeskStreamProfile(
        resolution: preset.resolution,
        fps: preset.fps,
        bitrate: preset.bitrate,
        hdr: preset.hdr,
        swapCommandControl: swapCommandControl,
        codec: preset.codec ?? codec,
        yuv444: yuv444,
        displayMode: displayMode,
        trackpad: trackpad,
        swapButtons: swapButtons,
        requirePrivacy: requirePrivacy,
      );

  String summary({
    String Function(String)? translate,
    bool embedded = true,
    bool externalQt = false,
  }) =>
      [
        if (resolution case final value?
            when embedded || MatchDeskStreamProfile.resolutions.contains(value))
          mdResolutionLabel(value, translate: translate),
        if (fps case final value?) '$value fps',
        if (bitrate case final value?
            when !externalQt || MatchDeskStreamProfile.bitrates.contains(value))
          '${value % 1000 == 0 ? value ~/ 1000 : value / 1000} Mbps',
        if (codec case final value?
            when value != 'auto' &&
                (!externalQt ||
                    MatchDeskStreamProfile.legacyCodecs.contains(value)))
          value,
        if (!externalQt && hdr == true) 'HDR',
        if (!externalQt && yuv444 == true) '4:4:4',
      ].join(' · ');
}

String mdResolutionLabel(String resolution,
        {String Function(String)? translate}) =>
    switch (resolution) {
      'matchDisplay' => translate?.call('Match display resolution') ??
          'Match display resolution',
      'matchSafeArea' => translate?.call('Match safe area resolution') ??
          'Match safe area resolution',
      '1280x720' => '720p',
      '1920x1080' => '1080p',
      '2560x1440' => '1440p',
      '2560x1600' => '2560×1600',
      '3840x2160' => '4K',
      _ => resolution,
    };
