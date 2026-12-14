import 'dart:async';

import 'package:flutter/material.dart';

import '../stream_host_backend.dart';

export '../stream_host_backend.dart' show DisplayAction, DisplayState;

class Display4KControls extends StatefulWidget {
  const Display4KControls(
      {super.key, required this.run, required this.translate});
  final Future<DisplayState> Function(DisplayAction) run;
  final String Function(String) translate;

  @override
  State<Display4KControls> createState() => _Display4KControlsState();
}

class _Display4KControlsState extends State<Display4KControls> {
  DisplayState? state;
  Timer? expiry;
  bool busy = false, failed = false, wide = false, hdr = false;
  String t(String key) => widget.translate(key);

  @override
  void dispose() {
    expiry?.cancel();
    super.dispose();
  }

  Future<void> run(DisplayAction action) async {
    if (busy) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final next = await widget.run(action);
      if (!mounted) return;
      state = next;
      if (!next.wide) wide = false;
      expiry?.cancel();
      if (next.trial) {
        expiry =
            Timer(const Duration(seconds: 3), () => run(DisplayAction.status));
      }
    } catch (_) {
      failed = true;
      if (action != DisplayAction.status) {
        try {
          state = await widget.run(DisplayAction.status);
        } catch (_) {
          state = null;
        }
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = state;
    final test = wide
        ? (hdr ? DisplayAction.trial120hdr : DisplayAction.trial120)
        : (hdr ? DisplayAction.trialhdr : DisplayAction.trial);
    Widget button(String label, DisplayAction action, {bool primary = false}) {
      final press = busy ? null : () => run(action);
      return primary
          ? FilledButton(onPressed: press, child: Text(t(label)))
          : OutlinedButton(onPressed: press, child: Text(t(label)));
    }

    return ExpansionTile(
      title: Text(t('Virtual display and encoding')),
      leading: const Icon(Icons.monitor_outlined),
      onExpansionChanged: (open) {
        if (open) run(DisplayAction.status);
      },
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        if (busy) const LinearProgressIndicator(),
        if (failed)
          Text(
              t('Change failed. Check your display, driver and administrator prompt.'),
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (data != null) ...[
          Text(t(
              'Ctrl+Alt+F10 switches to 4K. Ctrl+Alt+F11 restores the physical displays.')),
          const SizedBox(height: 12),
          if (data.needsRestore) ...[
            if (!data.active && data.pendingSnapshot)
              Text(t('Reconnect the original displays and retry restoration.'))
            else
              Text(t(data.trial
                  ? 'Keep this display within 30 seconds or the original layout will return.'
                  : 'The virtual display is active.')),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (data.trial && data.active)
                button('Keep virtual display', DisplayAction.confirm,
                    primary: true),
              button('Restore physical displays', DisplayAction.on),
            ]),
          ] else ...[
            if (data.ready) ...[
              DropdownButton<bool>(
                value: wide,
                isExpanded: true,
                onChanged:
                    busy ? null : (v) => setState(() => wide = v ?? false),
                items: [
                  const DropdownMenuItem(
                      value: false, child: Text('3840 × 2160 · 60 Hz')),
                  if (data.wide)
                    const DropdownMenuItem(
                        value: true, child: Text('2560 × 1600 · 120 Hz')),
                ],
              ),
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('HDR'),
                  value: hdr,
                  onChanged: busy ? null : (v) => setState(() => hdr = v)),
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title:
                      Text(t('Pause Wallpaper Engine on the virtual display')),
                  value: data.pauseWallpaper,
                  onChanged: busy
                      ? null
                      : (v) => run(v
                          ? DisplayAction.pauseWallpaper
                          : DisplayAction.leaveWallpaper)),
              Text(t(
                  'Testing turns off physical displays. Test before connecting to a stream.')),
              Wrap(spacing: 8, runSpacing: 8, children: [
                button('Test for 30 seconds', test, primary: true),
                if (data.running)
                  button('Stop display hotkeys', DisplayAction.quit)
                else
                  button('Enable display hotkeys', DisplayAction.start),
              ]),
            ] else if (data.managed) ...[
              Text(t(
                  'Display preflight failed. Restore the physical displays and check the driver.')),
              if (data.running)
                button('Stop display hotkeys', DisplayAction.quit),
            ] else ...[
              Text(t(
                  'Install the optional MTT driver to use a virtual display.')),
              Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: button(
                      'Install virtual display driver', DisplayAction.install)),
            ],
            const Divider(height: 24),
            Text(t('Quick Sync restarts Sunshine. End active streams first.')),
            Wrap(spacing: 8, runSpacing: 8, children: [
              button('Use Intel Quick Sync', DisplayAction.enableQsv),
              button('Restore encoder settings', DisplayAction.undoQsv),
            ]),
            if (data.managed && !data.running)
              Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                      onPressed: busy
                          ? null
                          : () async {
                              final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                        title: Text(t(
                                            'Remove managed virtual display?')),
                                        actions: [
                                          TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(ctx, false),
                                              child: Text(t('Cancel'))),
                                          TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(ctx, true),
                                              child: Text(t('Remove'))),
                                        ],
                                      ));
                              if (mounted && ok == true) {
                                await run(DisplayAction.remove);
                              }
                            },
                      child: Text(t('Remove managed virtual display')))),
          ],
        ],
        Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
                onPressed: busy ? null : () => run(DisplayAction.status),
                icon: const Icon(Icons.refresh),
                label: Text(t('Refresh status')))),
      ],
    );
  }
}
