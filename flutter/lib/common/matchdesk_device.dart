import 'dart:convert';

import 'matchdesk_stream_profile.dart';
import 'matchdesk_tokens.dart';

class MatchDeskDevice {
  const MatchDeskDevice(
    this.peerId,
    this.host, {
    this.alias = '',
    this.platform = '',
    this.tailnetHost = '',
    this.useTailnet = false,
    this.streamProfile = const MatchDeskStreamProfile(),
    this.fileTargetConfirmation,
    this.lastMode,
  });

  final String peerId;
  final String host;
  final String alias;
  final String platform;
  final String tailnetHost;
  final bool useTailnet;
  final MatchDeskStreamProfile streamProfile;
  final String? fileTargetConfirmation;
  final MdMode? lastMode;

  String get streamHost => useTailnet ? tailnetHost : host;

  String title(String Function(String) formatId) =>
      alias.isEmpty ? formatId(peerId) : alias;

  MdMode preferredMode({required bool streamingAvailable}) {
    final canStream = streamingAvailable && streamHost.isNotEmpty;
    final mode = lastMode ?? (canStream ? MdMode.stream : MdMode.desktop);
    return mode == MdMode.stream && !canStream ? MdMode.desktop : mode;
  }

  MatchDeskDevice copyWith({
    String? host,
    String? alias,
    String? platform,
    String? tailnetHost,
    bool? useTailnet,
    MatchDeskStreamProfile? streamProfile,
    String? fileTargetConfirmation,
    MdMode? lastMode,
  }) =>
      MatchDeskDevice(
        peerId,
        host ?? this.host,
        alias: alias ?? this.alias,
        platform: platform ?? this.platform,
        tailnetHost: tailnetHost ?? this.tailnetHost,
        useTailnet: useTailnet ?? this.useTailnet,
        streamProfile: streamProfile ?? this.streamProfile,
        fileTargetConfirmation:
            fileTargetConfirmation ?? this.fileTargetConfirmation,
        lastMode: lastMode ?? this.lastMode,
      );

  static MatchDeskDevice? fromJson(Object? json) {
    if (json is! Map<String, dynamic> ||
        json['peerId'] is! String ||
        json['host'] is! String) {
      return null;
    }
    return MatchDeskDevice(
      json['peerId'],
      json['host'],
      alias: json['alias'] is String ? json['alias'] : '',
      platform: json['platform'] is String ? json['platform'] : '',
      tailnetHost: json['tailnetHost'] is String ? json['tailnetHost'] : '',
      useTailnet: json['useTailnet'] == true,
      streamProfile: MatchDeskStreamProfile.fromJson(json['streamProfile']),
      fileTargetConfirmation: json['fileTargetConfirmation'] is String
          ? json['fileTargetConfirmation']
          : null,
      lastMode: MdMode.values
          .where((mode) => mode.name == json['lastMode'])
          .firstOrNull,
    );
  }

  Map<String, Object> toJson() => {
        'peerId': peerId,
        'host': host,
        if (tailnetHost.isNotEmpty) 'tailnetHost': tailnetHost,
        if (useTailnet) 'useTailnet': true,
        if (streamProfile.hasOverrides) 'streamProfile': streamProfile.toJson(),
        if (fileTargetConfirmation case final confirmation?)
          'fileTargetConfirmation': confirmation,
        if (alias.isNotEmpty) 'alias': alias,
        if (platform.isNotEmpty) 'platform': platform,
        if (lastMode case final mode?) 'lastMode': mode.name,
      };
}

class MatchDeskWorkspace {
  const MatchDeskWorkspace(this.devices, this.selectedId);

  final Map<String, MatchDeskDevice> devices;
  final String? selectedId;

  MatchDeskDevice? get selected => devices[selectedId];

  static MatchDeskWorkspace decode(String raw) {
    if (raw.isEmpty) return const MatchDeskWorkspace({}, null);
    try {
      final json = jsonDecode(raw);
      if (json is Map<String, dynamic> && json['devices'] is List<dynamic>) {
        final devices = <String, MatchDeskDevice>{};
        for (final entry in json['devices']) {
          final device = MatchDeskDevice.fromJson(entry);
          if (device != null) devices.putIfAbsent(device.peerId, () => device);
        }
        final selectedId = json['selectedId'];
        return MatchDeskWorkspace(
          devices,
          devices.containsKey(selectedId)
              ? selectedId as String
              : devices.keys.firstOrNull,
        );
      }
      if (MatchDeskDevice.fromJson(json) case final device?) {
        return MatchDeskWorkspace({device.peerId: device}, device.peerId);
      }
    } on FormatException {
      return const MatchDeskWorkspace({}, null);
    }
    return const MatchDeskWorkspace({}, null);
  }

  String encode() {
    // The legacy card reads a single device object. An explicit empty list
    // keeps the last device removed when the workspace is reloaded.
    if (devices.length == 1) return jsonEncode(devices.values.single.toJson());
    return jsonEncode({
      'devices': devices.values.map((device) => device.toJson()).toList(),
      if (devices.isNotEmpty && selectedId != null) 'selectedId': selectedId,
    });
  }

  MatchDeskWorkspace upsert(MatchDeskDevice device, {bool select = true}) =>
      MatchDeskWorkspace(
        {...devices, device.peerId: device},
        select ? device.peerId : selectedId,
      );

  MatchDeskWorkspace remove(String peerId) {
    final updated = Map.of(devices)..remove(peerId);
    return MatchDeskWorkspace(
      updated,
      selectedId == peerId ? updated.keys.firstOrNull : selectedId,
    );
  }

  MatchDeskWorkspace select(String peerId) =>
      devices.containsKey(peerId) ? MatchDeskWorkspace(devices, peerId) : this;

  MatchDeskWorkspace ensure(String peerId,
      {String alias = '', String platform = ''}) {
    final device = devices[peerId];
    return upsert(device == null
        ? MatchDeskDevice(peerId, '', alias: alias, platform: platform)
        : device.copyWith(
            alias: device.alias.isEmpty ? alias : device.alias,
            platform: device.platform.isEmpty ? platform : device.platform,
          ));
  }
}

MatchDeskDevice? matchDeskStreamTarget(String raw, String peerId) {
  final device = MatchDeskWorkspace.decode(raw).devices[peerId];
  return device != null && device.streamHost.isNotEmpty ? device : null;
}
