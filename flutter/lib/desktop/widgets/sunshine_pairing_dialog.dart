import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/matchdesk_tokens.dart';

import '../sunshine_pairing.dart';

Future<bool?> showSunshinePairingDialog(
  BuildContext context, {
  required SunshinePairingBackend backend,
  required String Function(String) translate,
  required Future<void> Function() openInBrowser,
}) =>
    showDialog<bool>(
      context: context,
      builder: (context) => _SunshinePairingDialog(
        backend: backend,
        translate: translate,
        openInBrowser: openInBrowser,
      ),
    );

enum _PairingStep { checking, createAccount, signIn, devices, paired }

class _SunshinePairingDialog extends StatefulWidget {
  const _SunshinePairingDialog({
    required this.backend,
    required this.translate,
    required this.openInBrowser,
  });

  final SunshinePairingBackend backend;
  final String Function(String) translate;
  final Future<void> Function() openInBrowser;

  @override
  State<_SunshinePairingDialog> createState() => _SunshinePairingDialogState();
}

class _SunshinePairingDialogState extends State<_SunshinePairingDialog> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  final _pin = TextEditingController();
  var _step = _PairingStep.checking;
  var _devices = <SunshinePendingPairing>[];
  var _busy = false;
  var _unsupported = false;
  String? _selectedId;
  String? _message;

  String t(String text) => widget.translate(text);

  @override
  void initState() {
    super.initState();
    _checkAccount();
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _confirmation.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _unsupported = false;
      _message = null;
    });
    try {
      await action();
    } on SunshinePairingException catch (error) {
      if (!mounted) return;
      _unsupported = error.error == SunshinePairingError.unsupported;
      if (_unsupported || error.error == SunshinePairingError.untrusted) {
        _password.clear();
        _confirmation.clear();
        _pin.clear();
        _step = _PairingStep.checking;
      } else if (error.error == SunshinePairingError.credentialsRejected &&
          _step != _PairingStep.createAccount) {
        _password.clear();
        _pin.clear();
        _step = _PairingStep.signIn;
      }
      _message = switch (error.error) {
        SunshinePairingError.unsupported =>
          'In-app pairing is unavailable on this PC.',
        SunshinePairingError.untrusted =>
          'Could not verify the local streaming service.',
        SunshinePairingError.credentialsRejected =>
          'The streaming service rejected the username or password.',
        SunshinePairingError.invalidInput =>
          'The streaming service could not use these details. Check what you entered.',
        SunshinePairingError.timeout =>
          'Pairing timed out. Refresh and try again.',
        _ => 'Could not connect to the local streaming service. Try again.',
      };
    } on TimeoutException {
      if (mounted) _message = 'Pairing timed out. Refresh and try again.';
    } catch (_) {
      if (mounted) {
        _message =
            'Could not connect to the local streaming service. Try again.';
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkAccount() => _run(() async {
        final account = await widget.backend.accountState();
        if (!mounted) return;
        _step = account == SunshineAccountState.unconfigured
            ? _PairingStep.createAccount
            : _PairingStep.signIn;
      });

  Future<void> _readDevices() async {
    final devices = await widget.backend.pendingPairings(
      username: _username.text.trim(),
      password: _password.text,
    );
    if (!mounted) return;
    _devices = devices;
    _step = _PairingStep.devices;
    final previousSelection = _selectedId;
    if (devices.length == 1) {
      _selectedId = devices.single.id;
    } else if (devices.every((device) => device.id != _selectedId)) {
      _selectedId = null;
    }
    if (_selectedId != previousSelection) _pin.clear();
  }

  Future<void> _openDevices() async {
    if (_formKey.currentState?.validate() != true) return;
    await _run(() async {
      if (_step == _PairingStep.createAccount) {
        await widget.backend.createAccount(
          username: _username.text.trim(),
          password: _password.text,
          confirmPassword: _confirmation.text,
        );
        if (!mounted) return;
        _confirmation.clear();
        _step = _PairingStep.signIn;
      }
      await _readDevices();
    });
  }

  Future<void> _pair() async {
    if (_selectedId == null || _formKey.currentState?.validate() != true) {
      return;
    }
    final device = _devices.firstWhere((device) => device.id == _selectedId);
    await _run(() async {
      final paired = await widget.backend.submitPin(
        username: _username.text.trim(),
        password: _password.text,
        pairingId: device.id,
        pin: _pin.text,
        name: device.name,
      );
      if (!mounted) return;
      _pin.clear();
      if (paired) {
        _password.clear();
        _step = _PairingStep.paired;
      } else {
        _message = 'The PIN was rejected. Check the code on your device.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final create = _step == _PairingStep.createAccount;
    final paired = _step == _PairingStep.paired;
    final (title, primary, action) = switch (_step) {
      _PairingStep.checking => (
          'Pair a streaming device',
          'Retry',
          _checkAccount,
        ),
      _PairingStep.createAccount => (
          'Create a local streaming account',
          'Create account',
          _openDevices,
        ),
      _PairingStep.signIn => (
          'Sign in to the local streaming service',
          'Continue',
          _openDevices,
        ),
      _PairingStep.devices => ('Pair a streaming device', 'Pair device', _pair),
      _PairingStep.paired => ('Device paired', 'Close', null),
    };
    final allowSubmit = !_busy &&
        !_unsupported &&
        (_step != _PairingStep.devices || _selectedId != null);

    return AlertDialog(
      scrollable: true,
      title: Text(t(title)),
      content: SizedBox(
        width: 400,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              switch (_step) {
                _PairingStep.checking => _busy
                    ? Text(t('Checking the local streaming service…'))
                    : const SizedBox.shrink(),
                _PairingStep.createAccount ||
                _PairingStep.signIn =>
                  _accountFields(create: create),
                _PairingStep.devices => _deviceFields(),
                _PairingStep.paired =>
                  Text(t('You can now stream from the paired device.')),
              },
              if (_message case final message?) ...[
                const SizedBox(height: MdSpace.sm),
                Semantics(
                  liveRegion: true,
                  child: Text(t(message),
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ),
              ],
              if (_busy) ...[
                const SizedBox(height: MdSpace.md),
                const LinearProgressIndicator(),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (!paired)
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(t('Cancel')),
          ),
        if (!_busy && _step == _PairingStep.devices && !_unsupported)
          TextButton(
            onPressed: () => _run(_readDevices),
            child: Text(t('Refresh devices')),
          ),
        if (!_busy && _unsupported)
          TextButton(
            onPressed: () => _run(() async {
              try {
                await widget.openInBrowser();
                if (context.mounted) Navigator.pop(context);
              } catch (_) {
                if (!mounted) return;
                _unsupported = true;
                _message = 'Could not open the local pairing page.';
              }
            }),
            child: Text(t('Open local pairing page')),
          ),
        if (_step != _PairingStep.checking || !_busy)
          FilledButton(
            onPressed: paired
                ? () => Navigator.pop(context, true)
                : (allowSubmit || _step == _PairingStep.checking
                    ? action
                    : null),
            child: Text(t(primary)),
          ),
      ],
    );
  }

  Widget _accountFields({required bool create}) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t(create
              ? 'Choose a username and password for streaming on this PC.'
              : 'Enter the username and password set up for streaming on this PC.')),
          const SizedBox(height: MdSpace.md),
          TextFormField(
            key: const ValueKey('pairingUsername'),
            controller: _username,
            enabled: !_busy,
            autofocus: true,
            decoration: InputDecoration(labelText: t('Username')),
            textInputAction: TextInputAction.next,
            validator: (value) => value == null || value.trim().isEmpty
                ? t('Enter the streaming username.')
                : null,
          ),
          const SizedBox(height: MdSpace.sm),
          TextFormField(
            key: const ValueKey('pairingPassword'),
            controller: _password,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            obscureText: true,
            decoration: InputDecoration(labelText: t('Password')),
            textInputAction:
                create ? TextInputAction.next : TextInputAction.done,
            onFieldSubmitted: create ? null : (_) => _openDevices(),
            validator: (value) => value == null || value.isEmpty
                ? t('Enter the streaming password.')
                : null,
          ),
          if (create) ...[
            const SizedBox(height: MdSpace.sm),
            TextFormField(
              key: const ValueKey('pairingPasswordConfirmation'),
              controller: _confirmation,
              enabled: !_busy,
              autocorrect: false,
              enableSuggestions: false,
              obscureText: true,
              decoration: InputDecoration(labelText: t('Confirm password')),
              onFieldSubmitted: (_) => _openDevices(),
              validator: (value) => value != _password.text
                  ? t('The passwords do not match.')
                  : null,
            ),
          ],
        ],
      );

  Widget _deviceFields() {
    if (_devices.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t('No device is waiting to pair.')),
          const SizedBox(height: MdSpace.sm),
          Text(
              t('Start streaming on your phone or tablet, then refresh here.')),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(t('Choose the device that shows the PIN.')),
        const SizedBox(height: MdSpace.sm),
        for (final device in _devices)
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            value: device.id,
            groupValue: _selectedId,
            title: Text(device.name),
            subtitle: Text(device.address),
            onChanged: _busy
                ? null
                : (id) => setState(() {
                      if (id != _selectedId) _pin.clear();
                      _selectedId = id;
                      _message = null;
                    }),
          ),
        const SizedBox(height: MdSpace.sm),
        TextFormField(
          key: const ValueKey('pairingPin'),
          controller: _pin,
          enabled: !_busy && _selectedId != null,
          decoration: InputDecoration(labelText: t('4-digit pairing PIN')),
          keyboardType: TextInputType.number,
          maxLength: 4,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onFieldSubmitted: (_) => _pair(),
          validator: (value) =>
              value?.length == 4 ? null : t('Enter all 4 digits.'),
        ),
      ],
    );
  }
}
