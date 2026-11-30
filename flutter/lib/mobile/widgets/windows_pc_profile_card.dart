import 'dart:convert';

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
  });

  final String peerId;
  final String host;
  final String tailnetHost;
  final bool useTailnet;
  final MatchDeskStreamProfile streamProfile;

  static _WindowsPcProfile? fromJson(String value) {
    if (value.isEmpty) return null;
    try {
      final json = jsonDecode(value);
      if (json is Map<String, dynamic> &&
          json['peerId'] is String &&
          json['host'] is String) {
        return _WindowsPcProfile(
          json['peerId'],
          json['host'],
          tailnetHost: json['tailnetHost'] is String ? json['tailnetHost'] : '',
          useTailnet: json['useTailnet'] == true,
          streamProfile: MatchDeskStreamProfile.fromJson(json['streamProfile']),
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  String encode() => jsonEncode({
        'peerId': peerId,
        'host': host,
        if (tailnetHost.isNotEmpty) 'tailnetHost': tailnetHost,
        if (useTailnet) 'useTailnet': true,
        if (streamProfile.hasOverrides) 'streamProfile': streamProfile.toJson(),
      });
}

class WindowsPcProfileCard extends StatefulWidget {
  const WindowsPcProfileCard({
    super.key,
    required this.initialProfile,
    required this.saveProfile,
    required this.connectDesktop,
    this.connectFiles,
    this.connectTerminal,
    this.buildWakeAction,
    required this.translate,
  });

  final String initialProfile;
  final Future<void> Function(String) saveProfile;
  final ValueChanged<String> connectDesktop;
  final ValueChanged<String>? connectFiles;
  final ValueChanged<String>? connectTerminal;
  final Widget Function(String peerId, bool useEmbeddedTailnet)?
      buildWakeAction;
  final String Function(String) translate;

  static const profileOptionKey = 'ipad-windows-pc-profile';

  static Future<bool> isAvailable() => MatchDeskStreaming.isAvailable();

  @override
  State<WindowsPcProfileCard> createState() => _WindowsPcProfileCardState();
}

class _WindowsPcProfileCardState extends State<WindowsPcProfileCard> {
  late _WindowsPcProfile? _profile =
      _WindowsPcProfile.fromJson(widget.initialProfile);
  bool _busy = false;
  String? _actionError;
  bool? _tailnetAvailable;
  bool _tailnetBusy = false;
  String? _tailnetState;
  String? _tailnetError;

  @override
  void initState() {
    super.initState();
    if (!MatchDeskStreaming.usesExternalClient) _checkTailnetAvailability();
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
    final primaryButtonStyle = FilledButton.styleFrom(
      backgroundColor: const Color(0xFF246BFE),
      foregroundColor: Colors.white,
      minimumSize: const Size(0, 48),
    );
    final useTailnet = profile?.useTailnet == true;
    final useEmbeddedTailnet =
        useTailnet && !MatchDeskStreaming.usesExternalClient;
    final tailnetCanOpen = _tailnetAvailable == true &&
        !_tailnetBusy &&
        _tailnetState != 'NeedsLogin' &&
        _tailnetState != 'NeedsMachineAuth' &&
        _isTailnetAddress(profile?.tailnetHost ?? '');
    return Card(
      margin: const EdgeInsets.fromLTRB(2, 0, 2, 12),
      elevation: 0,
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SizedBox.square(
                    dimension: 42,
                    child: Icon(
                      Icons.desktop_windows_outlined,
                      color: colors.onPrimaryContainer,
                      size: 22,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      tr('Remote Computer'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                if (profile != null)
                  IconButton(
                    tooltip: tr('Edit'),
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: _busy ? null : _editProfile,
                  ),
              ],
            ),
            if (profile == null) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                style: primaryButtonStyle,
                onPressed: _busy ? null : _editProfile,
                icon: const Icon(Icons.add),
                label: Text(tr('Add')),
              ),
            ] else ...[
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withOpacity(.4),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _endpoint(tr('Remote ID'), formatID(profile.peerId)),
                      const SizedBox(height: 8),
                      if (useTailnet)
                        _endpoint(
                            tr('Tailscale IPv4 address'), profile.tailnetHost)
                      else
                        _endpoint(tr('Sunshine address'), profile.host),
                    ],
                  ),
                ),
              ),
              if (useEmbeddedTailnet) ...[
                const SizedBox(height: 10),
                ..._tailnetControls(),
              ],
              const SizedBox(height: 16),
              LayoutBuilder(builder: (context, constraints) {
                final desktop = OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: _busy
                      ? null
                      : () => widget.connectDesktop(profile.peerId),
                  icon: const Icon(Icons.desktop_windows_outlined),
                  label: Text(tr('Open desktop'), textAlign: TextAlign.center),
                );
                final gaming = FilledButton.icon(
                  style: primaryButtonStyle,
                  onPressed: _busy || (useEmbeddedTailnet && !tailnetCanOpen)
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
                    const SizedBox(width: 12),
                    Expanded(child: gaming),
                  ]);
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [desktop, const SizedBox(height: 8), gaming],
                );
              }),
              if (widget.connectFiles != null || widget.connectTerminal != null)
                Wrap(
                  spacing: 8,
                  children: [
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
                  ],
                ),
              if (MatchDeskStreaming.usesExternalClient)
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton.icon(
                      onPressed: _busy ? null : () => _editStreaming(profile),
                      icon: const Icon(Icons.tune_outlined),
                      label: Text(tr('Streaming settings')),
                    ),
                    if (MatchDeskStreaming.canPairHost)
                      TextButton.icon(
                        onPressed: _busy ? null : () => _pairGame(profile),
                        icon: const Icon(Icons.link),
                        label: Text(tr('Pair in Moonlight')),
                      ),
                  ],
                ),
              if (MatchDeskStreaming.copiesHostToClipboard)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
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
                padding: const EdgeInsets.only(top: 10),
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
        Text(label, style: theme.textTheme.labelMedium),
        Text(value, style: theme.textTheme.bodyMedium),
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

  Future<void> _editProfile() async {
    if (_actionError != null) setState(() => _actionError = null);
    final tr = widget.translate;
    final formKey = GlobalKey<FormState>();
    var peerId = _profile?.peerId ?? '';
    var host = _profile?.host ?? '';
    var tailnetHost = _profile?.tailnetHost ?? '';
    var tailnetDraft = tailnetHost;
    var useTailnet = _profile?.useTailnet ?? false;
    final showTailnetSwitch = _tailnetAvailable == true || useTailnet;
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
            streamProfile: peerId == _profile?.peerId
                ? _profile?.streamProfile ?? const MatchDeskStreamProfile()
                : const MatchDeskStreamProfile(),
          ));
        }

        return AlertDialog(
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
                    decoration: InputDecoration(labelText: tr('Remote ID')),
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.next,
                    validator: (value) =>
                        _peerIdPattern.hasMatch(trimID(value ?? ''))
                            ? null
                            : tr('Enter the RustDesk ID.'),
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
                      if (useTailnet && address.isEmpty) return null;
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
    setState(() => _busy = true);
    try {
      await widget.saveProfile(profile.encode());
      if (mounted) setState(() => _profile = profile);
    } catch (_) {
      _showError(tr('Could not save the remote computer. Try again.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && _profile?.useTailnet == true && _tailnetAvailable == true) {
      await _updateTailnet();
    }
  }

  Future<void> _editStreaming(_WindowsPcProfile profile) async {
    final settings = await showDialog<MatchDeskStreamProfile>(
      context: context,
      builder: (context) => MatchDeskStreamProfileDialog(
        profile: profile.streamProfile,
        androidHandoff: MatchDeskStreaming.copiesHostToClipboard,
        translate: widget.translate,
      ),
    );
    if (!mounted || settings == null) return;
    final updated = _WindowsPcProfile(profile.peerId, profile.host,
        tailnetHost: profile.tailnetHost,
        useTailnet: profile.useTailnet,
        streamProfile: settings);
    setState(() {
      _actionError = null;
      _busy = true;
    });
    try {
      await widget.saveProfile(updated.encode());
      if (mounted) setState(() => _profile = updated);
    } catch (_) {
      _showError(
          widget.translate('Could not save the remote computer. Try again.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openGame(_WindowsPcProfile profile) async {
    setState(() {
      _actionError = null;
      _busy = true;
    });
    try {
      await MatchDeskStreaming.open(
        host: profile.useTailnet ? profile.tailnetHost : profile.host,
        useTailnet: profile.useTailnet,
        profile: profile.streamProfile,
      );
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
        !MatchDeskStreaming.usesExternalClient) {
      await _updateTailnet();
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
