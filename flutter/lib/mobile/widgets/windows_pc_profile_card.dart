import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common/formatter/id_formatter.dart';
import '../../common/matchdesk_stream_profile.dart';
import '../../common/matchdesk_streaming.dart';
import 'matchdesk_stream_profile_dialog.dart';

const _moonlightChannel = MethodChannel('rustdesk/moonlight');
final _peerIdPattern = RegExp(r'^[A-Za-z0-9_-]+(?:[/\\]r)?$');
final _sunshineAddressPattern = RegExp(r'^[A-Za-z0-9.:\[\]-]+$');
final _ipv4Pattern =
    RegExp(r'^100\.(0|[1-9]\d{0,2})\.(0|[1-9]\d{0,2})\.(0|[1-9]\d{0,2})$');

// Hostnames need an explicit RustDesk direct-access port.
final _bracketedEndpointPattern = RegExp(r'^\[([^\]]+)\](?::(\d{1,5}))?$');
final _ipv4OrDomainEndpointPattern = RegExp(r'^([^:]+)(?::(\d{1,5}))?$');
final _domainPattern = RegExp(
    r'^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z-]{0,61}[a-z]$',
    caseSensitive: false);

bool _isDirectAccessEndpoint(String endpoint) {
  final bracketed = _bracketedEndpointPattern.firstMatch(endpoint);
  final hostAndPort = _ipv4OrDomainEndpointPattern.firstMatch(endpoint);
  final port = bracketed?[2] ?? hostAndPort?[2];
  if (port != null) {
    final value = int.parse(port);
    if (value == 0 || value > 65535) return false;
  }

  final host = bracketed?[1] ?? hostAndPort?[1] ?? endpoint;
  final ip = InternetAddress.tryParse(host);
  if (ip?.type == InternetAddressType.IPv6) {
    return !host.contains('%');
  }
  if (bracketed != null) return false;
  return ip?.type == InternetAddressType.IPv4 ||
      (port != null && _domainPattern.hasMatch(host));
}

bool _isTailnetAddress(String address) {
  final match = _ipv4Pattern.firstMatch(address);
  if (match == null) return false;
  final secondOctet = int.parse(match[1]!);
  return secondOctet >= 64 &&
      secondOctet <= 127 &&
      int.parse(match[2]!) <= 255 &&
      int.parse(match[3]!) <= 255;
}

class _WindowsPcProfile {
  const _WindowsPcProfile(
    this.peerId,
    this.host, {
    this.tailnetHost = '',
    this.useTailnet = false,
    this.streamProfile = const MatchDeskStreamProfile(),
    this.fileTargetConfirmation,
  });

  final String peerId;
  final String host;
  final String tailnetHost;
  final bool useTailnet;
  final MatchDeskStreamProfile streamProfile;
  final String? fileTargetConfirmation;

  static _WindowsPcProfile? fromJson(Object? json) {
    if (json is! Map<String, dynamic> ||
        json['peerId'] is! String ||
        json['host'] is! String) {
      return null;
    }
    return _WindowsPcProfile(
      json['peerId'],
      json['host'],
      tailnetHost: json['tailnetHost'] is String ? json['tailnetHost'] : '',
      useTailnet: json['useTailnet'] == true,
      streamProfile: MatchDeskStreamProfile.fromJson(json['streamProfile']),
      fileTargetConfirmation: json['fileTargetConfirmation'] is String
          ? json['fileTargetConfirmation']
          : null,
    );
  }

  Map<String, Object> toJson() => {
        'peerId': peerId,
        'host': host,
        if (tailnetHost.isNotEmpty) 'tailnetHost': tailnetHost,
        if (useTailnet) 'useTailnet': true,
        if (streamProfile.hasOverrides) 'streamProfile': streamProfile.toJson(),
        if (fileTargetConfirmation != null)
          'fileTargetConfirmation': fileTargetConfirmation!,
      };
}

class WindowsPcProfileCard extends StatefulWidget {
  const WindowsPcProfileCard({
    super.key,
    required this.initialProfile,
    required this.saveProfile,
    required this.connectDesktop,
    this.connectFiles,
    this.readRustDeskIdentity,
    this.connectTerminal,
    this.buildWakeAction,
    this.streamingAvailable = true,
    required this.translate,
  });

  final String initialProfile;
  final Future<void> Function(String) saveProfile;
  final ValueChanged<String> connectDesktop;
  final ValueChanged<String>? connectFiles;
  final Future<String> Function(String peerId)? readRustDeskIdentity;
  final ValueChanged<String>? connectTerminal;
  final Widget Function(String peerId, bool useEmbeddedTailnet)?
      buildWakeAction;
  final String Function(String) translate;
  final bool streamingAvailable;

  static const profileOptionKey = 'matchdesk-device-workspace';
  static const legacyProfileOptionKey = 'ipad-windows-pc-profile';

  static Future<bool> isAvailable() => MatchDeskStreaming.isAvailable();

  @override
  State<WindowsPcProfileCard> createState() => _WindowsPcProfileCardState();
}

class _WindowsPcProfileCardState extends State<WindowsPcProfileCard> {
  final _devices = <String, _WindowsPcProfile>{};
  String? _selectedId;
  _WindowsPcProfile? get _profile => _devices[_selectedId];
  ({String route, MatchDeskFileHandoff handoff})? _pendingResume;

  String _streamRoute(_WindowsPcProfile profile) => jsonEncode([
        profile.peerId,
        profile.useTailnet,
        profile.useTailnet ? profile.tailnetHost : profile.host,
        profile.streamProfile.toJson(),
      ]);
  bool _busy = false;
  bool _embeddedAndroidPlayer = false;
  String? _actionError;
  bool? _tailnetAvailable;
  bool _tailnetBusy = false;
  String? _tailnetState;
  String? _tailnetError;

  bool get _androidHandoff =>
      MatchDeskStreaming.isAndroid && !_embeddedAndroidPlayer;

  @override
  void initState() {
    super.initState();
    _loadDevices();
    if (widget.streamingAvailable &&
        MatchDeskStreaming.supportsEmbeddedTailnet) {
      _checkTailnetAvailability();
    }
    if (widget.streamingAvailable && MatchDeskStreaming.isAndroid) {
      _checkAndroidPlayer();
    }
  }

  Future<void> _checkAndroidPlayer() async {
    try {
      if (await MatchDeskStreaming.hasEmbeddedAndroidPlayer() && mounted) {
        setState(() => _embeddedAndroidPlayer = true);
      }
    } on PlatformException catch (error) {
      _showStreamingError(error);
    }
  }

  void _loadDevices() {
    if (widget.initialProfile.isEmpty) return;
    try {
      final json = jsonDecode(widget.initialProfile);
      if (json is Map<String, dynamic> && json['devices'] is List<dynamic>) {
        for (final entry in json['devices']) {
          final device = _WindowsPcProfile.fromJson(entry);
          if (device != null) _devices.putIfAbsent(device.peerId, () => device);
        }
        if (_devices.containsKey(json['selectedId'])) {
          _selectedId = json['selectedId'] as String;
        }
      } else if (_WindowsPcProfile.fromJson(json) case final device?) {
        _devices[device.peerId] = device;
      }
    } on FormatException {
      return;
    }
    if (_selectedId == null && _devices.isNotEmpty) {
      _selectedId = _devices.keys.first;
    }
  }

  Future<void> _saveDevices(
      Map<String, _WindowsPcProfile> devices, String? selectedId) async {
    setState(() {
      _actionError = null;
      _busy = true;
    });
    try {
      // Keep single-device snapshots readable by the legacy card. Persist an
      // explicit empty workspace so removing the last device survives reload.
      final payload = devices.length == 1
          ? devices.values.single.toJson()
          : {
              'devices':
                  devices.values.map((device) => device.toJson()).toList(),
              if (selectedId != null) 'selectedId': selectedId,
            };
      await widget.saveProfile(jsonEncode(payload));
      if (!mounted) return;
      setState(() {
        _devices
          ..clear()
          ..addAll(devices);
        _selectedId = selectedId;
      });
    } catch (_) {
      _showError(
          widget.translate('Could not save the remote computer. Try again.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _selectDevice(String id) async {
    if (id == _selectedId) return;
    await _saveDevices(Map.of(_devices), id);
    if (mounted && _profile?.useTailnet == true && _tailnetAvailable == true) {
      await _updateTailnet();
    }
  }

  Future<void> _removeDevice(_WindowsPcProfile device) async {
    final tr = widget.translate;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Remove')),
        content: Text(formatID(device.peerId)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Remove')),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final updated = Map.of(_devices)..remove(device.peerId);
    await _saveDevices(updated, updated.isEmpty ? null : updated.keys.first);
    if (mounted && _profile?.useTailnet == true && _tailnetAvailable == true) {
      await _updateTailnet();
    }
  }

  Future<void> _checkTailnetAvailability() async {
    bool available;
    try {
      available =
          await _moonlightChannel.invokeMethod<bool>('tailnetAvailable') ==
              true;
    } on MissingPluginException {
      available = false;
    } on PlatformException {
      available = false;
    }
    if (!mounted) return;
    setState(() => _tailnetAvailable = available);
    if (available && _profile?.useTailnet == true) await _updateTailnet();
  }

  Future<void> _updateTailnet({bool login = false}) async {
    if (_tailnetBusy) return;
    setState(() {
      _tailnetBusy = true;
      _tailnetError = null;
    });
    try {
      final status = await _moonlightChannel.invokeMapMethod<String, String>(
          login ? 'tailnetLogin' : 'tailnetStatus');
      if (!mounted) return;
      setState(() {
        _tailnetState = status?['state'];
        _tailnetError = status?['error'];
      });
    } on MissingPluginException {
      if (mounted) setState(() => _tailnetAvailable = false);
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _tailnetError = error.message ??
          widget.translate('Could not check Tailscale. Try again.'));
    } finally {
      if (mounted) setState(() => _tailnetBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    final tr = widget.translate;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final actionShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    final primaryButtonStyle = FilledButton.styleFrom(
      backgroundColor: colors.primary,
      foregroundColor: colors.onPrimary,
      minimumSize: const Size(0, 48),
      shape: actionShape,
    );
    final useTailnet = profile?.useTailnet == true;
    final streamHost = useTailnet ? profile?.tailnetHost : profile?.host;
    final useEmbeddedTailnet =
        useTailnet && MatchDeskStreaming.supportsEmbeddedTailnet;
    final tailnetCanOpen = _tailnetAvailable == true &&
        !_tailnetBusy &&
        _tailnetState != 'NeedsLogin' &&
        _tailnetState != 'NeedsMachineAuth' &&
        _isTailnetAddress(profile?.tailnetHost ?? '');
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 0,
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(builder: (context, constraints) {
              final heading = Row(children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SizedBox.square(
                    dimension: 48,
                    child: Icon(
                      Icons.desktop_windows_outlined,
                      color: colors.onPrimaryContainer,
                      size: 22,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      tr('Remote Computer'),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.35,
                      ),
                    ),
                  ),
                ),
              ]);
              if (profile == null) return heading;
              final compact = constraints.maxWidth <
                  24 * MediaQuery.textScalerOf(context).scale(16);
              return Row(children: [
                Expanded(child: heading),
                IconButton(
                  tooltip: tr('Edit'),
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: _busy ? null : () => _editProfile(profile),
                ),
                if (compact)
                  PopupMenuButton<bool>(
                    enabled: !_busy,
                    tooltip: tr('More'),
                    onSelected: (add) =>
                        add ? _editProfile() : _removeDevice(profile),
                    itemBuilder: (_) => [
                      PopupMenuItem(value: true, child: Text(tr('Add'))),
                      PopupMenuItem(value: false, child: Text(tr('Remove'))),
                    ],
                  )
                else ...[
                  IconButton(
                    tooltip: tr('Add'),
                    icon: const Icon(Icons.add),
                    onPressed: _busy ? null : () => _editProfile(),
                  ),
                  IconButton(
                    tooltip: tr('Remove'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _busy ? null : () => _removeDevice(profile),
                  ),
                ],
              ]);
            }),
            if (profile == null) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                style: primaryButtonStyle,
                onPressed: _busy ? null : () => _editProfile(),
                icon: const Icon(Icons.add),
                label: Text(tr('Add')),
              ),
            ] else ...[
              if (_devices.length > 1)
                DropdownButton<String>(
                  key: const Key('matchdesk-selected-device'),
                  value: profile.peerId,
                  isExpanded: true,
                  items: [
                    for (final device in _devices.values)
                      DropdownMenuItem(
                        key: ValueKey('matchdesk-device-${device.peerId}'),
                        value: device.peerId,
                        child: Text(
                          device.host.isEmpty
                              ? formatID(device.peerId)
                              : '${formatID(device.peerId)} · ${device.host}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (id) {
                          if (id != null) _selectDevice(id);
                        },
                ),
              const SizedBox(height: 16),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: LayoutBuilder(builder: (context, constraints) {
                    final remote = _endpoint(
                      tr(_isDirectAccessEndpoint(profile.peerId)
                          ? 'Direct IP Access'
                          : 'Remote ID'),
                      formatID(profile.peerId),
                    );
                    if (streamHost == null || streamHost.isEmpty) return remote;
                    final streaming = _endpoint(
                        tr(useTailnet
                            ? 'Tailscale IPv4 address'
                            : 'Sunshine address'),
                        streamHost);
                    if (constraints.maxWidth >=
                        27 * MediaQuery.textScalerOf(context).scale(16)) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: remote),
                          const SizedBox(width: 16),
                          Expanded(child: streaming),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [remote, const SizedBox(height: 8), streaming],
                    );
                  }),
                ),
              ),
              if (widget.streamingAvailable && useEmbeddedTailnet) ...[
                const SizedBox(height: 8),
                ..._tailnetControls(),
              ],
              const SizedBox(height: 16),
              LayoutBuilder(builder: (context, constraints) {
                final desktop = OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    shape: actionShape,
                  ),
                  onPressed: _busy
                      ? null
                      : () => widget.connectDesktop(profile.peerId),
                  icon: const Icon(Icons.desktop_windows_outlined),
                  label: Text(tr('Open desktop'), textAlign: TextAlign.center),
                );
                if (!widget.streamingAvailable) return desktop;
                final gaming = FilledButton.icon(
                  style: primaryButtonStyle,
                  onPressed: _busy ||
                          streamHost?.isNotEmpty != true ||
                          (useEmbeddedTailnet && !tailnetCanOpen)
                      ? null
                      : () => _openGame(profile),
                  icon: const Icon(Icons.sports_esports_outlined),
                  label:
                      Text(tr('Game streaming'), textAlign: TextAlign.center),
                );
                if (constraints.maxWidth >=
                    30 * MediaQuery.textScalerOf(context).scale(16)) {
                  return Row(children: [
                    Expanded(child: desktop),
                    const SizedBox(width: 8),
                    Expanded(child: gaming),
                  ]);
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [desktop, const SizedBox(height: 8), gaming],
                );
              }),
              if (widget.connectFiles != null ||
                  widget.connectTerminal != null ||
                  (widget.streamingAvailable &&
                      MatchDeskStreaming.supportsStreamProfileEditor)) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    if (widget.streamingAvailable &&
                        _pendingResume?.route == _streamRoute(profile))
                      TextButton.icon(
                        onPressed:
                            _busy || (useEmbeddedTailnet && !tailnetCanOpen)
                                ? null
                                : () => _openGame(profile,
                                    resume: _pendingResume?.handoff),
                        icon: const Icon(Icons.play_arrow),
                        label: Text(tr('Resume stream')),
                      ),
                    if (widget.connectFiles case final connectFiles?)
                      TextButton.icon(
                        onPressed:
                            _busy ? null : () => connectFiles(profile.peerId),
                        icon: const Icon(Icons.folder_copy_outlined),
                        label: Text(tr('Transfer file')),
                      ),
                    if (widget.connectTerminal case final connectTerminal?)
                      TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () => connectTerminal(profile.peerId),
                        icon: const Icon(Icons.terminal),
                        label: Text("${tr('Terminal')} (beta)"),
                      ),
                    if (widget.streamingAvailable &&
                        MatchDeskStreaming.supportsStreamProfileEditor) ...[
                      TextButton.icon(
                        onPressed: _busy ? null : () => _editStreaming(profile),
                        icon: const Icon(Icons.tune_outlined),
                        label: Text(tr('Streaming settings')),
                      ),
                      if (MatchDeskStreaming.canPairHost &&
                          streamHost?.isNotEmpty == true)
                        TextButton.icon(
                          onPressed: _busy ? null : () => _pairGame(profile),
                          icon: const Icon(Icons.link),
                          label: Text(tr('Pair in Moonlight')),
                        ),
                    ],
                  ],
                ),
              ],
              if (widget.streamingAvailable &&
                  _androidHandoff &&
                  streamHost?.isNotEmpty == true)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    tr('Paste the copied host address in Moonlight.'),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              if (widget.buildWakeAction case final buildWakeAction?)
                buildWakeAction(profile.peerId, useEmbeddedTailnet),
            ],
            if (_actionError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _actionError!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.error,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _endpoint(String label, String value) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            )),
        const SizedBox(height: 4),
        Text(value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            )),
      ],
    );
  }

  List<Widget> _tailnetControls() {
    final tr = widget.translate;
    if (_tailnetAvailable == false) {
      return [
        Text(tr(
            'Tailscale is unavailable in this build. Edit the Windows PC to use its LAN address.')),
      ];
    }
    final message = switch (_tailnetState) {
      'Running' => tr('Tailscale is connected.'),
      'Starting' => tr('Tailscale is starting.'),
      'NeedsMachineAuth' =>
        tr('Approve this iPad in the Tailscale admin console.'),
      'NeedsLogin' => tr('Sign in to connect this iPad to Tailscale.'),
      _ => tr('Tailscale is disconnected.'),
    };
    return [
      Semantics(
        liveRegion: true,
        child: Text(_tailnetBusy || _tailnetAvailable == null
            ? tr('Checking Tailscale…')
            : _tailnetError ?? message),
      ),
      if (_tailnetAvailable == true)
        Wrap(
          spacing: 8,
          children: [
            if (_tailnetState != 'Running' &&
                _tailnetState != 'NeedsMachineAuth')
              TextButton(
                onPressed: _busy || _tailnetBusy
                    ? null
                    : () => _updateTailnet(login: true),
                child: Text(tr('Sign in to Tailscale')),
              ),
            TextButton(
              onPressed: _busy || _tailnetBusy ? null : _updateTailnet,
              child: Text(tr('Refresh')),
            ),
          ],
        ),
    ];
  }

  Future<void> _editProfile([_WindowsPcProfile? current]) async {
    if (_actionError != null) setState(() => _actionError = null);
    final tr = widget.translate;
    final formKey = GlobalKey<FormState>();
    var peerId = current?.peerId ?? '';
    var host = current?.host ?? '';
    var tailnetHost = current?.tailnetHost ?? '';
    var tailnetDraft = tailnetHost;
    var useTailnet = current?.useTailnet ?? false;
    final showTailnetSwitch =
        _tailnetAvailable == true || _embeddedAndroidPlayer || useTailnet;
    final profile = await showDialog<_WindowsPcProfile>(
      context: context,
      builder: (dialogContext) {
        void save() {
          final form = formKey.currentState;
          if (form == null || !form.validate()) return;
          form.save();
          Navigator.of(dialogContext).pop(_WindowsPcProfile(
            peerId,
            host,
            tailnetHost: tailnetHost,
            useTailnet: useTailnet,
            streamProfile: peerId == current?.peerId
                ? current?.streamProfile ?? const MatchDeskStreamProfile()
                : MatchDeskStreamProfile(
                    requirePrivacy:
                        current?.streamProfile.requirePrivacy ?? false,
                  ),
            fileTargetConfirmation: current != null &&
                    peerId == current.peerId &&
                    host == current.host &&
                    tailnetHost == current.tailnetHost &&
                    useTailnet == current.useTailnet
                ? current.fileTargetConfirmation
                : null,
          ));
        }

        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(tr('Remote Computer')),
          scrollable: true,
          content: StatefulBuilder(
            builder: (context, setDialogState) => Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    initialValue: formatID(peerId),
                    decoration: InputDecoration(
                      labelText: tr('Remote ID or direct address'),
                      hintText: '192.168.1.20:21118',
                    ),
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      final id = trimID(value ?? '');
                      if (!_peerIdPattern.hasMatch(id) &&
                          !_isDirectAccessEndpoint(id)) {
                        return tr('Enter a RustDesk ID or a direct address.');
                      }
                      return id != current?.peerId && _devices.containsKey(id)
                          ? tr('ID already exists')
                          : null;
                    },
                    onSaved: (value) => peerId = trimID(value ?? ''),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    initialValue: host,
                    decoration: InputDecoration(
                      labelText: tr(useTailnet
                          ? 'Sunshine LAN address (optional)'
                          : 'Sunshine address'),
                      hintText: '192.168.1.20',
                    ),
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    textInputAction: useTailnet
                        ? TextInputAction.next
                        : TextInputAction.done,
                    validator: (value) {
                      final address = value?.trim() ?? '';
                      if (address.isEmpty) return null;
                      return address.length <= 255 &&
                              _sunshineAddressPattern.hasMatch(address)
                          ? null
                          : tr('Enter a Sunshine IP address or hostname.');
                    },
                    onSaved: (value) => host = value?.trim() ?? '',
                    onFieldSubmitted: useTailnet ? null : (_) => save(),
                  ),
                  if (showTailnetSwitch)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr('Use Tailscale for game streaming')),
                      value: useTailnet,
                      onChanged: (value) =>
                          setDialogState(() => useTailnet = value),
                    ),
                  if (useTailnet)
                    TextFormField(
                      initialValue: tailnetDraft,
                      decoration: InputDecoration(
                        labelText: tr('Tailscale IPv4 address'),
                        hintText: '100.64.0.1',
                      ),
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.done,
                      validator: (value) =>
                          _isTailnetAddress(value?.trim() ?? '')
                              ? null
                              : tr('Enter the Tailscale IPv4 address.'),
                      onChanged: (value) => tailnetDraft = value.trim(),
                      onSaved: (value) => tailnetHost = value?.trim() ?? '',
                      onFieldSubmitted: (_) => save(),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(tr('Cancel')),
            ),
            FilledButton(onPressed: save, child: Text(tr('Save'))),
          ],
        );
      },
    );
    if (!mounted || profile == null) return;
    final updated = Map.of(_devices);
    if (current != null && current.peerId != profile.peerId) {
      updated.remove(current.peerId);
    }
    updated[profile.peerId] = profile;
    await _saveDevices(updated, profile.peerId);
    if (mounted && _profile?.useTailnet == true && _tailnetAvailable == true) {
      await _updateTailnet();
    }
  }

  Future<void> _editStreaming(_WindowsPcProfile profile) async {
    final settings = await showDialog<MatchDeskStreamProfile>(
      context: context,
      builder: (context) => MatchDeskStreamProfileDialog(
        profile: profile.streamProfile,
        androidHandoff: _androidHandoff,
        embedded: MatchDeskStreaming.supportsEmbeddedTailnet,
        embeddedAndroid: _embeddedAndroidPlayer,
        translate: widget.translate,
      ),
    );
    if (!mounted || settings == null) return;
    final updated = _WindowsPcProfile(profile.peerId, profile.host,
        tailnetHost: profile.tailnetHost,
        useTailnet: profile.useTailnet,
        streamProfile: settings,
        fileTargetConfirmation: profile.fileTargetConfirmation);
    await _saveDevices(
        Map.of(_devices)..[profile.peerId] = updated, profile.peerId);
  }

  Future<void> _openGame(_WindowsPcProfile profile,
      {MatchDeskFileHandoff? resume}) async {
    setState(() {
      _actionError = null;
      _busy = true;
      if (resume == null) _pendingResume = null;
    });
    try {
      final handoff = await MatchDeskStreaming.open(
        host: profile.useTailnet ? profile.tailnetHost : profile.host,
        useTailnet: profile.useTailnet,
        profile: profile.streamProfile,
        resume: resume,
        openFilesTitle: widget.connectFiles == null
            ? null
            : widget.translate('Leave stream and transfer files'),
      );
      if (mounted && handoff != null) {
        await _openFilesFromStream(profile, handoff);
      }
    } on MissingPluginException {
      _showError(widget.translate(
          'Install the iPad build with Moonlight to use game streaming.'));
    } on PlatformException catch (error) {
      _showStreamingError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted &&
        profile.useTailnet &&
        MatchDeskStreaming.supportsEmbeddedTailnet) {
      await _updateTailnet();
    }
  }

  Future<void> _openFilesFromStream(
      _WindowsPcProfile profile, MatchDeskFileHandoff handoff) async {
    final connectFiles = widget.connectFiles;
    if (connectFiles == null) return;
    final rustDeskIdentity =
        await widget.readRustDeskIdentity?.call(profile.peerId);
    if (!mounted) return;
    final streamHost = profile.useTailnet ? profile.tailnetHost : profile.host;
    final confirmation = jsonEncode([
      profile.peerId,
      rustDeskIdentity,
      profile.useTailnet,
      streamHost,
      handoff.certificateDigest,
    ]);
    if (profile.fileTargetConfirmation != confirmation) {
      final tr = widget.translate;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Confirm file transfer target')),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr(
                  'Confirm that both addresses belong to the same computer.')),
              const SizedBox(height: 12),
              _endpoint(tr('Remote ID'), formatID(profile.peerId)),
              const SizedBox(height: 8),
              _endpoint(
                  tr(profile.useTailnet
                      ? 'Tailscale IPv4 address'
                      : 'Sunshine address'),
                  streamHost),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Continue')),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      final updated = _WindowsPcProfile(
        profile.peerId,
        profile.host,
        tailnetHost: profile.tailnetHost,
        useTailnet: profile.useTailnet,
        streamProfile: profile.streamProfile,
        fileTargetConfirmation: confirmation,
      );
      await _saveDevices(
          Map.of(_devices)..[profile.peerId] = updated, profile.peerId);
    }
    if (mounted) {
      if (handoff.appId != null) {
        setState(() =>
            _pendingResume = (route: _streamRoute(profile), handoff: handoff));
      }
      connectFiles(profile.peerId);
    }
  }

  Future<void> _pairGame(_WindowsPcProfile profile) async {
    setState(() {
      _actionError = null;
      _busy = true;
    });
    try {
      await MatchDeskStreaming.pairHost(
        host: profile.useTailnet ? profile.tailnetHost : profile.host,
      );
    } on PlatformException catch (error) {
      _showStreamingError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showStreamingError(PlatformException error) {
    final message = error.message;
    if (message != null && message.isNotEmpty) {
      _showError(message);
      return;
    }
    final label = switch (error.code) {
      'moonlight_not_installed' => 'Install Moonlight before connecting.',
      'invalid_host' => 'Enter a Sunshine IP address or hostname.',
      _ => 'Could not open Moonlight. Close any open session and try again.',
    };
    _showError(widget.translate(label));
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _actionError = message);
  }
}
