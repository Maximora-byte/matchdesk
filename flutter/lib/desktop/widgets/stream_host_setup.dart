import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/matchdesk_tokens.dart';

import '../stream_host_backend.dart';
import '../sunshine_pairing.dart';
import 'sunshine_pairing_dialog.dart';
import 'display4k_controls.dart';

export '../stream_host_backend.dart'
    show HostSetupBackend, HostSetupStatus, HostSetupStep;

class StreamHostSetup extends StatefulWidget {
  const StreamHostSetup({
    super.key,
    required this.backend,
    this.translate = _identity,
  });

  final HostSetupBackend backend;
  final String Function(String) translate;

  static String _identity(String text) => text;

  @override
  State<StreamHostSetup> createState() => _StreamHostSetupState();
}

class _StreamHostSetupState extends State<StreamHostSetup>
    with WidgetsBindingObserver {
  HostSetupStatus? _status;
  bool _busy = false;
  bool _readFailed = false;
  bool _actionFailed = false;

  String t(String text) => widget.translate(text);

  Widget _copyableValue(BuildContext context, String label, String value) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(t(label), style: text.labelMedium),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: MdSpace.sm,
          children: [
            SelectableText(value, style: text.titleMedium),
            IconButton(
              tooltip: '${t('Copy to clipboard')} · ${t(label)}',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: value));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(t('Copied'))),
                  );
                }
              },
              icon: const Icon(Icons.copy_outlined),
            ),
          ],
        ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh([Future<void> Function()? action]) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _readFailed = false;
      _actionFailed = false;
    });
    try {
      if (action != null) {
        try {
          await action();
        } catch (_) {
          if (!mounted) return;
          _actionFailed = true;
        }
      }
      final status = await widget.backend.status();
      if (mounted) _status = status;
    } catch (_) {
      if (mounted) _readFailed = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showPairing() async {
    await showSunshinePairingDialog(
      context,
      backend: SunshinePairingBackend.windows(),
      translate: widget.translate,
      openInBrowser: widget.backend.pair,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final stream = MdModeColors.from(context).of(MdMode.stream);
    final step = _readFailed ? null : _status?.step;
    final (title, detail, label, action) = switch (step) {
      HostSetupStep.install => (
          'Set up this PC for streaming',
          'MatchDesk will install the required components. Approve the Windows prompt to continue.',
          'Set up streaming',
          widget.backend.install,
        ),
      HostSetupStep.missingInstaller || HostSetupStep.missingRepair => (
          'Streaming setup is unavailable',
          'Use the MatchDesk Windows x64 package that includes streaming setup.',
          null,
          null,
        ),
      HostSetupStep.repair => (
          'Streaming needs attention',
          'Run setup again to restore the streaming service and keep your saved settings.',
          'Repair streaming',
          widget.backend.install,
        ),
      HostSetupStep.update => (
          'Update streaming',
          'Update the host for pairing, virtual displays and encoding controls.',
          'Update streaming',
          widget.backend.install,
        ),
      HostSetupStep.signIn => (
          'Connect this PC to your account',
          'Sign in to the same Tailscale network as MatchDesk on your phone or tablet, then return here.',
          'Sign in to Tailscale',
          widget.backend.signIn,
        ),
      HostSetupStep.approval => (
          'This PC is waiting for approval',
          'Ask your Tailscale administrator to approve this PC, then refresh.',
          null,
          null,
        ),
      HostSetupStep.waiting => (
          'This PC is connecting',
          'Wait a moment and refresh the status.',
          null,
          null,
        ),
      HostSetupStep.ready => (
          'This PC is ready to pair',
          'On your phone or tablet, add this PC using its ID. Enable Tailscale for game streaming and enter the streaming address. Start streaming to get a PIN.',
          'Enter pairing PIN',
          _showPairing,
        ),
      null when _readFailed => (
          'Could not check streaming status',
          'Refresh to check this PC again.',
          null,
          null,
        ),
      null => ('Checking this PC', '', null, null),
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.all(MdSpace.xl),
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t('Stream from this PC'),
                  style: theme.textTheme.headlineSmall),
              const SizedBox(height: MdSpace.lg),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(MdRadius.lg),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(MdSpace.xl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.cast_connected_rounded,
                          color: stream.fill, size: 28),
                      const SizedBox(height: MdSpace.md),
                      Text(t(title), style: theme.textTheme.titleLarge),
                      if (detail.isNotEmpty) ...[
                        const SizedBox(height: MdSpace.sm),
                        Text(t(detail),
                            style: TextStyle(color: colors.onSurfaceVariant)),
                      ],
                      if (step == HostSetupStep.ready) ...[
                        const SizedBox(height: MdSpace.lg),
                        Wrap(
                          spacing: MdSpace.xxl,
                          children: [
                            if (_status!.pcId case final id?)
                              _copyableValue(context, 'ID', id),
                            _copyableValue(context, 'Streaming address',
                                _status!.address!),
                          ],
                        ),
                      ],
                      if (_actionFailed) ...[
                        const SizedBox(height: MdSpace.md),
                        Text(
                            t('The action did not finish. Check for a Windows prompt and try again.'),
                            style: TextStyle(color: colors.error)),
                      ],
                      const SizedBox(height: MdSpace.lg),
                      Wrap(
                        spacing: MdSpace.sm,
                        runSpacing: MdSpace.sm,
                        children: [
                          if (label != null && action != null)
                            FilledButton(
                              onPressed: _busy ? null : () => _refresh(action),
                              child: Text(t(label)),
                            ),
                          TextButton.icon(
                            onPressed: _busy ? null : _refresh,
                            icon: const Icon(Icons.refresh),
                            label: Text(t('Refresh status')),
                          ),
                        ],
                      ),
                      if (_busy) ...[
                        const SizedBox(height: MdSpace.md),
                        const LinearProgressIndicator(),
                      ],
                    ],
                  ),
                ),
              ),
              if (_status?.displayTools == true && widget.backend.display != null)
                Display4KControls(
                  run: widget.backend.display!,
                  translate: widget.translate,
                  canUpdateHost: _status!.installerAvailable && !_busy,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
