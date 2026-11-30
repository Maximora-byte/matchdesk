import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common/formatter/id_formatter.dart';

const _moonlightChannel = MethodChannel('rustdesk/moonlight');
final _peerIdPattern = RegExp(r'^[A-Za-z0-9_-]+(?:[/\\]r)?$');
final _sunshineAddressPattern = RegExp(r'^[A-Za-z0-9.:\[\]-]+$');

class _WindowsPcProfile {
  const _WindowsPcProfile(this.peerId, this.host);

  final String peerId;
  final String host;

  static _WindowsPcProfile? fromJson(String value) {
    if (value.isEmpty) return null;
    try {
      final json = jsonDecode(value);
      if (json is Map<String, dynamic> &&
          json['peerId'] is String &&
          json['host'] is String) {
        return _WindowsPcProfile(json['peerId'], json['host']);
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  String encode() => jsonEncode({'peerId': peerId, 'host': host});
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

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    final tr = widget.translate;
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
                    onPressed: _busy ? null : () => _openGame(profile.host),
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

  Future<void> _editProfile() async {
    final tr = widget.translate;
    final formKey = GlobalKey<FormState>();
    var peerId = _profile?.peerId ?? '';
    var host = _profile?.host ?? '';
    final profile = await showDialog<_WindowsPcProfile>(
      context: context,
      builder: (dialogContext) {
        void save() {
          final form = formKey.currentState;
          if (form == null || !form.validate()) return;
          form.save();
          Navigator.of(dialogContext).pop(_WindowsPcProfile(peerId, host));
        }

        return AlertDialog(
          title: Text(tr('Windows PC')),
          scrollable: true,
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Enter both addresses for the same Windows PC.')),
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
                    labelText: tr('Sunshine address'),
                    hintText: '192.168.1.20',
                  ),
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.done,
                  validator: (value) {
                    final address = value?.trim() ?? '';
                    return address.length <= 255 &&
                            _sunshineAddressPattern.hasMatch(address)
                        ? null
                        : tr('Enter a Sunshine IP address or hostname.');
                  },
                  onSaved: (value) => host = value?.trim() ?? '',
                  onFieldSubmitted: (_) => save(),
                ),
              ],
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
  }

  Future<void> _openGame(String host) async {
    setState(() => _busy = true);
    try {
      await _moonlightChannel.invokeMethod<void>('open', {'host': host});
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
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
