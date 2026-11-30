import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common.dart';
import '../../models/platform_model.dart';

class MatchDeskWakeAction extends StatefulWidget {
  const MatchDeskWakeAction({
    super.key,
    required this.peerId,
    required this.useEmbeddedTailnet,
  });

  final String peerId;
  final bool useEmbeddedTailnet;

  @override
  State<MatchDeskWakeAction> createState() => _MatchDeskWakeActionState();
}

class _MatchDeskWakeActionState extends State<MatchDeskWakeAction> {
  String get _option => 'matchdesk-wake-${widget.peerId}';
  bool _busy = false;

  Map<String, String>? _load() {
    final raw = bind.getLocalFlutterOption(k: _option);
    if (raw.isEmpty) return null;
    try {
      final values = jsonDecode(raw);
      if (values is Map<String, dynamic> &&
          values['name'] is String &&
          values['peer'] is String &&
          values['target'] is String) {
        return {
          'name': values['name'],
          'peer': values['peer'],
          'target': values['target'],
        };
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  Future<void> _configure(Map<String, String>? current) async {
    final option = _option;
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => _WakeSettings(values: current),
    );
    if (!mounted || values == null || option != _option) return;
    await bind.setLocalFlutterOption(
        k: option, v: values.isEmpty ? '' : jsonEncode(values));
    if (mounted) setState(() {});
  }

  Future<void> _wake(Map<String, String> settings) async {
    setState(() => _busy = true);
    String result;
    try {
      if (Platform.isIOS && widget.useEmbeddedTailnet) {
        await const MethodChannel('rustdesk/moonlight')
            .invokeMethod<void>('tailnetWake', settings);
      } else {
        await _wakeWithSystemTailnet(settings);
      }
      result = translate('Wake packet sent');
    } on PlatformException catch (error) {
      result = error.message ?? translate('Wake request failed');
    } on Exception {
      result = translate('Wake request failed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(result)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final values = _load();
    return Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton.icon(
          onPressed: _busy
              ? null
              : values == null
                  ? () => _configure(null)
                  : () => _wake(values),
          icon: const Icon(Icons.power_settings_new),
          label: Text(translate('Wake on LAN')),
        ),
        if (values != null)
          IconButton(
            onPressed: _busy ? null : () => _configure(values),
            tooltip: translate('Wake relay'),
            icon: const Icon(Icons.settings_outlined),
          ),
      ],
    );
  }
}

final _relayName =
    RegExp(r'^[a-z0-9][a-z0-9-]{0,62}\.[a-z0-9][a-z0-9-]{0,62}\.ts\.net$');
final _targetName = RegExp(r'^[a-z0-9][a-z0-9-]{0,47}$');

bool _validPeer(String text) {
  final address = InternetAddress.tryParse(text);
  if (address == null || address.type != InternetAddressType.IPv4) return false;
  final bytes = address.rawAddress;
  return bytes[0] == 100 && bytes[1] >= 64 && bytes[1] <= 127;
}

Future<void> _wakeWithSystemTailnet(Map<String, String> settings) async {
  final name = settings['name'] ?? '';
  final peer = settings['peer'] ?? '';
  final target = settings['target'] ?? '';
  if (!_relayName.hasMatch(name) ||
      !_validPeer(peer) ||
      !_targetName.hasMatch(target)) {
    throw const FormatException('Invalid wake relay.');
  }
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..findProxy = (_) => 'DIRECT';
  // Keep the HTTPS hostname for certificate verification and use the saved
  // Tailnet address even when the system client has MagicDNS disabled.
  client.connectionFactory = (uri, proxyHost, proxyPort) async {
    if (uri.scheme != 'https' ||
        uri.host != name ||
        uri.port != 443 ||
        proxyHost != null ||
        proxyPort != null) {
      throw const FormatException('Unexpected wake relay destination.');
    }
    final task = await Socket.startConnect(peer, uri.port);
    return ConnectionTask.fromSocket<Socket>(
      task.socket.then((socket) => SecureSocket.secure(socket, host: name)),
      task.cancel,
    );
  };
  try {
    final request = await client
        .postUrl(Uri.https(name, '/wake/$target'))
        .timeout(const Duration(seconds: 6));
    request.followRedirects = false;
    request.contentLength = 0;
    request.headers.set('X-MatchDesk-Wake', '1');
    final response = await request.close().timeout(const Duration(seconds: 6));
    if (response.statusCode != HttpStatus.accepted) {
      throw HttpException('Wake relay HTTP ${response.statusCode}');
    }
  } finally {
    client.close(force: true);
  }
}

class _WakeSettings extends StatefulWidget {
  const _WakeSettings({this.values});

  final Map<String, String>? values;

  @override
  State<_WakeSettings> createState() => _WakeSettingsState();
}

class _WakeSettingsState extends State<_WakeSettings> {
  final _form = GlobalKey<FormState>();
  final _draft = <String, String>{};

  Widget _field(
      String key, String label, String hint, bool Function(String) valid) {
    return TextFormField(
      initialValue: widget.values?[key],
      autocorrect: false,
      decoration: InputDecoration(labelText: translate(label), hintText: hint),
      validator: (input) =>
          valid(input?.trim() ?? '') ? null : translate('Invalid input'),
      onSaved: (input) => _draft[key] = input?.trim() ?? '',
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(translate('Wake relay')),
      scrollable: true,
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _field('name', 'Host', 'relay.tailnet.ts.net', _relayName.hasMatch),
            _field('peer', 'Tailscale IPv4 address', '100.64.1.2', _validPeer),
            _field('target', 'Name', 'game-pc', _targetName.hasMatch),
          ],
        ),
      ),
      actions: [
        if (widget.values != null)
          TextButton(
              onPressed: () => Navigator.pop(context, <String, String>{}),
              child: Text(translate('Remove'))),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(translate('Cancel'))),
        FilledButton(
          onPressed: () {
            final form = _form.currentState!;
            if (!form.validate()) return;
            form.save();
            Navigator.pop(context, _draft);
          },
          child: Text(translate('Save')),
        ),
      ],
    );
  }
}
