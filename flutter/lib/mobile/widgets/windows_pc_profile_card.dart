import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common/formatter/id_formatter.dart';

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
  });

  final String peerId;
  final String host;
  final String tailnetHost;
  final bool useTailnet;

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
      });
}

class WindowsPcProfileCard extends StatefulWidget {
  const WindowsPcProfileCard({
    super.key,
    required this.initialProfile,
    required this.saveProfile,
    required this.connectDesktop,
    required this.translate,
  });

  final String initialProfile;
  final Future<void> Function(String) saveProfile;
  final ValueChanged<String> connectDesktop;
  final String Function(String) translate;

  static Future<bool> isAvailable() async {
    try {
      return await _moonlightChannel.invokeMethod<bool>('available') == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  State<WindowsPcProfileCard> createState() => _WindowsPcProfileCardState();
}

class _WindowsPcProfileCardState extends State<WindowsPcProfileCard> {
  late _WindowsPcProfile? _profile =
      _WindowsPcProfile.fromJson(widget.initialProfile);
  bool _busy = false;
  bool? _tailnetAvailable;
  bool _tailnetBusy = false;
  String? _tailnetState;
  String? _tailnetError;

  @override
  void initState() {
    super.initState();
    _checkTailnetAvailability();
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
    final useTailnet = profile?.useTailnet == true;
    final tailnetCanOpen = _tailnetAvailable == true &&
        !_tailnetBusy &&
        _tailnetState != 'NeedsLogin' &&
        _tailnetState != 'NeedsMachineAuth' &&
        _isTailnetAddress(profile?.tailnetHost ?? '');
    return Card(
      margin: const EdgeInsets.fromLTRB(2, 0, 2, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(tr('Windows PC'),
                      style: Theme.of(context).textTheme.titleMedium),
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
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : _editProfile,
                icon: const Icon(Icons.add),
                label: Text(tr('Add Windows PC')),
              ),
            ] else ...[
              Text('${tr('Remote ID')}  ${formatID(profile.peerId)}'),
              if (useTailnet) ...[
                Text('${tr('Tailscale IPv4 address')}  ${profile.tailnetHost}'),
                ..._tailnetControls(),
              ] else
                Text('${tr('Sunshine address')}  ${profile.host}'),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => widget.connectDesktop(profile.peerId),
                    icon: const Icon(Icons.desktop_windows_outlined),
                    label: Text(tr('Open desktop')),
                  ),
                  FilledButton.icon(
                    onPressed: _busy || (useTailnet && !tailnetCanOpen)
                        ? null
                        : () => _openGame(profile),
                    icon: const Icon(Icons.sports_esports_outlined),
                    label: Text(tr('Game streaming')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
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
      Text(_tailnetBusy || _tailnetAvailable == null
          ? tr('Checking Tailscale…')
          : _tailnetError ?? message),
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
          ));
        }

        return AlertDialog(
          title: Text(tr('Windows PC')),
          scrollable: true,
          content: StatefulBuilder(
            builder: (context, setDialogState) => Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr(useTailnet
                      ? 'Enter the RustDesk ID and Tailscale IPv4 address for the same Windows PC.'
                      : 'Enter both addresses for the same Windows PC.')),
                  const SizedBox(height: 12),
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
      _showError(tr('Could not save the Windows PC. Try again.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && _profile?.useTailnet == true && _tailnetAvailable == true) {
      await _updateTailnet();
    }
  }

  Future<void> _openGame(_WindowsPcProfile profile) async {
    setState(() => _busy = true);
    try {
      await _moonlightChannel.invokeMethod<void>('open', {
        'host': profile.useTailnet ? profile.tailnetHost : profile.host,
        if (profile.useTailnet) 'useTailnet': true,
      });
    } on MissingPluginException {
      _showError(widget.translate(
          'Install the iPad build with Moonlight to use game streaming.'));
    } on PlatformException catch (error) {
      final message = error.message;
      _showError(message == null || message.isEmpty
          ? widget.translate(
              'Could not open Moonlight. Close any open session and try again.')
          : message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && profile.useTailnet) await _updateTailnet();
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
