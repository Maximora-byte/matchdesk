import 'package:flutter/material.dart';

abstract final class MdSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

abstract final class MdRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
}

enum MdMode { desktop, stream, files }

typedef MdModePalette = ({
  Color fill,
  Color onFill,
  Color container,
  Color onContainer,
});

@immutable
class MdModeColors extends ThemeExtension<MdModeColors> {
  const MdModeColors({
    required this.desktop,
    required this.onDesktop,
    required this.desktopContainer,
    required this.onDesktopContainer,
    required this.stream,
    required this.onStream,
    required this.streamContainer,
    required this.onStreamContainer,
    required this.files,
    required this.onFiles,
    required this.filesContainer,
    required this.onFilesContainer,
    required this.success,
    required this.warning,
    required this.danger,
  });

  final Color desktop;
  final Color onDesktop;
  final Color desktopContainer;
  final Color onDesktopContainer;
  final Color stream;
  final Color onStream;
  final Color streamContainer;
  final Color onStreamContainer;
  final Color files;
  final Color onFiles;
  final Color filesContainer;
  final Color onFilesContainer;
  final Color success;
  final Color warning;
  final Color danger;

  static const light = MdModeColors(
    desktop: Color(0xFF2355D8),
    onDesktop: Color(0xFFFFFFFF),
    desktopContainer: Color(0xFFE7EEFF),
    onDesktopContainer: Color(0xFF1D429F),
    stream: Color(0xFF6D3FD6),
    onStream: Color(0xFFFFFFFF),
    streamContainer: Color(0xFFEFE8FF),
    onStreamContainer: Color(0xFF4A23A8),
    files: Color(0xFF0F7B6C),
    onFiles: Color(0xFFFFFFFF),
    filesContainer: Color(0xFFDDF4EF),
    onFilesContainer: Color(0xFF0B5A4F),
    success: Color(0xFF1B7F45),
    warning: Color(0xFF9A5B00),
    danger: Color(0xFFC62828),
  );

  static const dark = MdModeColors(
    desktop: Color(0xFFA9C2FF),
    onDesktop: Color(0xFF14284F),
    desktopContainer: Color(0xFF253B6D),
    onDesktopContainer: Color(0xFFDCE7FF),
    stream: Color(0xFFCDB8FF),
    onStream: Color(0xFF2A1659),
    streamContainer: Color(0xFF3D2A6E),
    onStreamContainer: Color(0xFFEDE3FF),
    files: Color(0xFF7FD8C6),
    onFiles: Color(0xFF07302A),
    filesContainer: Color(0xFF14463F),
    onFilesContainer: Color(0xFFCDF3EA),
    success: Color(0xFF6FD39A),
    warning: Color(0xFFF2B65C),
    danger: Color(0xFFFF8A80),
  );

  MdModePalette of(MdMode mode) => switch (mode) {
        MdMode.desktop => (
            fill: desktop,
            onFill: onDesktop,
            container: desktopContainer,
            onContainer: onDesktopContainer,
          ),
        MdMode.stream => (
            fill: stream,
            onFill: onStream,
            container: streamContainer,
            onContainer: onStreamContainer,
          ),
        MdMode.files => (
            fill: files,
            onFill: onFiles,
            container: filesContainer,
            onContainer: onFilesContainer,
          ),
      };

  static MdModeColors from(BuildContext context) =>
      Theme.of(context).extension<MdModeColors>() ?? light;

  @override
  MdModeColors copyWith({
    Color? desktop,
    Color? onDesktop,
    Color? desktopContainer,
    Color? onDesktopContainer,
    Color? stream,
    Color? onStream,
    Color? streamContainer,
    Color? onStreamContainer,
    Color? files,
    Color? onFiles,
    Color? filesContainer,
    Color? onFilesContainer,
    Color? success,
    Color? warning,
    Color? danger,
  }) =>
      MdModeColors(
        desktop: desktop ?? this.desktop,
        onDesktop: onDesktop ?? this.onDesktop,
        desktopContainer: desktopContainer ?? this.desktopContainer,
        onDesktopContainer: onDesktopContainer ?? this.onDesktopContainer,
        stream: stream ?? this.stream,
        onStream: onStream ?? this.onStream,
        streamContainer: streamContainer ?? this.streamContainer,
        onStreamContainer: onStreamContainer ?? this.onStreamContainer,
        files: files ?? this.files,
        onFiles: onFiles ?? this.onFiles,
        filesContainer: filesContainer ?? this.filesContainer,
        onFilesContainer: onFilesContainer ?? this.onFilesContainer,
        success: success ?? this.success,
        warning: warning ?? this.warning,
        danger: danger ?? this.danger,
      );

  @override
  MdModeColors lerp(covariant MdModeColors? other, double t) {
    if (other == null) return this;
    return MdModeColors(
      desktop: Color.lerp(desktop, other.desktop, t)!,
      onDesktop: Color.lerp(onDesktop, other.onDesktop, t)!,
      desktopContainer:
          Color.lerp(desktopContainer, other.desktopContainer, t)!,
      onDesktopContainer:
          Color.lerp(onDesktopContainer, other.onDesktopContainer, t)!,
      stream: Color.lerp(stream, other.stream, t)!,
      onStream: Color.lerp(onStream, other.onStream, t)!,
      streamContainer: Color.lerp(streamContainer, other.streamContainer, t)!,
      onStreamContainer:
          Color.lerp(onStreamContainer, other.onStreamContainer, t)!,
      files: Color.lerp(files, other.files, t)!,
      onFiles: Color.lerp(onFiles, other.onFiles, t)!,
      filesContainer: Color.lerp(filesContainer, other.filesContainer, t)!,
      onFilesContainer:
          Color.lerp(onFilesContainer, other.onFilesContainer, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}

IconData mdModeIcon(MdMode mode) => switch (mode) {
      MdMode.desktop => Icons.desktop_windows_outlined,
      MdMode.stream => Icons.sports_esports_outlined,
      MdMode.files => Icons.folder_copy_outlined,
    };

IconData mdPlatformIcon(String platform) => switch (platform) {
      'Windows' => Icons.desktop_windows_outlined,
      'Mac OS' => Icons.laptop_mac,
      'Linux' => Icons.computer,
      'Android' => Icons.phone_android,
      'iOS' => Icons.phone_iphone,
      _ => Icons.devices_other,
    };
