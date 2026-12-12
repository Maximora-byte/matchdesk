import 'dart:async';

import 'package:flutter/material.dart';

import '../../common/matchdesk_tokens.dart';
import '../matchdesk_privacy_screensaver.dart';

class PrivacyScreensaverControls extends StatefulWidget {
  const PrivacyScreensaverControls({
    super.key,
    required this.translate,
    required this.readImage,
    required this.start,
    required this.chooseImage,
    required this.saveImage,
    required this.resetImage,
  });

  final String Function(String) translate;
  final Future<PrivacyScreensaverImage> Function() readImage;
  final Future<void> Function() start;
  final Future<String?> Function() chooseImage;
  final Future<void> Function(String) saveImage;
  final Future<void> Function() resetImage;

  @override
  State<PrivacyScreensaverControls> createState() => _PrivacyScreensaverState();
}

class _PrivacyScreensaverState extends State<PrivacyScreensaverControls> {
  PrivacyScreensaverImage? _image;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_readImage());
  }

  Future<void> _readImage() =>
      _apply(widget.readImage, 'Could not read screensaver settings.');

  Future<void> _apply(Future<PrivacyScreensaverImage?> Function() operation,
      String error) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final image = await operation();
      if (!mounted) return;
      setState(() {
        _image = image ?? _image;
        _busy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = widget.translate;
    final theme = Theme.of(context);
    final buttonSize = const Size(44, 44);
    final available = _image == PrivacyScreensaverImage.black ||
        _image == PrivacyScreensaverImage.custom;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_image == PrivacyScreensaverImage.unavailable)
          Text(tr('The privacy screensaver is unavailable on this PC.')),
        if (available) ...[
          Text(_image == PrivacyScreensaverImage.custom
              ? tr('Custom image')
              : tr('Black background')),
          const SizedBox(height: MdSpace.xs),
          Text(tr('Press Esc on this PC to exit.'),
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: MdSpace.md),
          Wrap(
            spacing: MdSpace.sm,
            runSpacing: MdSpace.sm,
            children: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(minimumSize: buttonSize),
                onPressed: _busy
                    ? null
                    : () => _apply(() async {
                          await widget.start();
                          return null;
                        }, 'Could not start the privacy screensaver.'),
                child: Text(tr('Start Privacy Screensaver')),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: buttonSize),
                onPressed: _busy
                    ? null
                    : () => _apply(() async {
                          final path = await widget.chooseImage();
                          if (path == null || !mounted) return null;
                          await widget.saveImage(path);
                          return PrivacyScreensaverImage.custom;
                        }, 'Could not change the screensaver image.'),
                child: Text(tr('Choose screensaver image')),
              ),
              if (_image == PrivacyScreensaverImage.custom)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: buttonSize),
                  onPressed: _busy
                      ? null
                      : () => _apply(() async {
                            await widget.resetImage();
                            return PrivacyScreensaverImage.black;
                          }, 'Could not change the screensaver image.'),
                  child: Text(tr('Use black screensaver')),
                ),
            ],
          ),
        ],
        if (_busy) ...[
          if (available) const SizedBox(height: MdSpace.sm),
          const LinearProgressIndicator(),
        ],
        if (_error case final error?) ...[
          if (available) const SizedBox(height: MdSpace.sm),
          Semantics(
            liveRegion: true,
            child: Text(tr(error),
                style: TextStyle(color: theme.colorScheme.error)),
          ),
          if (_image == null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                style: TextButton.styleFrom(minimumSize: buttonSize),
                onPressed: _readImage,
                child: Text(tr('Retry')),
              ),
            ),
        ],
      ],
    );
  }
}
