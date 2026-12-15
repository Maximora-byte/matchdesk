import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

typedef QualityMode = ({int width, int height});

class RemoteQualityPreset {
  const RemoteQualityPreset(this.mode, this.fps, this.mbps);

  final QualityMode mode;
  final int fps;
  final int mbps;

  static const fullHD = (width: 1920, height: 1080);
  static const tablet = (width: 2560, height: 1600);
  static const ultraHD = (width: 3840, height: 2160);
  static const choices = [
    RemoteQualityPreset(fullHD, 30, 5),
    RemoteQualityPreset(fullHD, 60, 15),
    RemoteQualityPreset(tablet, 60, 30),
    RemoteQualityPreset(tablet, 120, 60),
    RemoteQualityPreset(ultraHD, 60, 50),
    RemoteQualityPreset(ultraHD, 60, 80),
  ];

  String get label => '${mode.width}×${mode.height} · $fps fps · $mbps Mbps';
}

// Build 75 reads a percentage of twice the codec base rate. Keep the estimate
// within the old slider range. The new host reads the absolute target above it.
int encodeQualityTarget(int mbps, QualityMode? mode) {
  RangeError.checkValueInInterval(mbps, 1, 120, 'mbps');
  final pixels = mode == null ? 0 : mode.width * mode.height;
  final base = pixels <= 0
      ? 5000
      : pixels >= 6000000
          ? (5000 * pixels / (3840 * 2160))
          : pixels >= 2800000
              ? (3000 * pixels / (2560 * 1440))
              : (2073 * pixels / (1920 * 1080));
  final legacy = (mbps * 50000 / base).round().clamp(10, 2000).toInt();
  return (mbps << 12) | legacy;
}

class RemoteQualityEditor extends StatefulWidget {
  const RemoteQualityEditor({
    super.key,
    required this.percent,
    required this.fps,
    required this.mbps,
    required this.current,
    required this.available,
    required this.trueColor,
    required this.translate,
    required this.onApply,
  });

  final int percent;
  final int fps;
  final int? mbps;
  final QualityMode? current;
  final Set<QualityMode> available;
  final bool? trueColor;
  final String Function(String) translate;
  final Future<void> Function(
      int quality, int fps, QualityMode? mode, bool? i444) onApply;

  @override
  State<RemoteQualityEditor> createState() => _RemoteQualityEditorState();
}

class _RemoteQualityEditorState extends State<RemoteQualityEditor> {
  late int fps = widget.fps;
  late bool? trueColor = widget.trueColor;
  late bool target = widget.mbps != null;
  late int percent = widget.percent;
  late bool more = percent > 100;
  late final rate = TextEditingController(text: (widget.mbps ?? 25).toString());
  RemoteQualityPreset? preset;
  bool resize = false;
  bool applying = false;

  @override
  void dispose() {
    rate.dispose();
    super.dispose();
  }

  void choose(RemoteQualityPreset? choice) {
    if (choice == null) return;
    setState(() {
      preset = choice;
      rate.text = choice.mbps.toString();
      fps = choice.fps;
      target = true;
      resize = widget.available.contains(choice.mode) &&
          widget.current != choice.mode;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tr = widget.translate;
    final mode = preset?.mode;
    final supported = widget.available.contains(mode);
    final mbps = int.tryParse(rate.text) ?? 0;
    final invalid = target && (mbps < 1 || mbps > 120);
    final change = target && resize && supported ? mode : null;
    final quality = target && !invalid
        ? encodeQualityTarget(mbps, change ?? widget.current)
        : percent;
    return SizedBox(
      width: 430,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButton<RemoteQualityPreset>(
            isExpanded: true,
            hint: Text(tr('Custom')),
            value: target && fps == preset?.fps && mbps == preset?.mbps
                ? preset
                : null,
            items: [
              for (final p in RemoteQualityPreset.choices)
                DropdownMenuItem(
                  value: p,
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(p.label)),
                ),
            ],
            onChanged: choose,
          ),
          if (target && mode != null && mode != widget.current)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${tr("Resolution")} · ${mode.width}×${mode.height}'),
              subtitle: supported ? null : Text(tr('Unsupported')),
              value: change != null,
              onChanged:
                  supported ? (v) => setState(() => resize = v == true) : null,
            ),
          Wrap(spacing: 8, children: [
            ChoiceChip(
              label: const Text('Mbps'),
              selected: target,
              onSelected: (_) => setState(() => target = true),
            ),
            ChoiceChip(
              label: const Text('%'),
              selected: !target,
              onSelected: (_) => setState(() => target = false),
            ),
          ]),
          if (target) ...[
            TextField(
              controller: rate,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: tr('Target bitrate'),
                suffixText: 'Mbps',
                errorText: invalid ? '1–120 Mbps' : null,
              ),
            ),
            Wrap(spacing: 8, children: [
              for (final speed in [25, 50, 80, 120])
                ChoiceChip(
                  label: Text('$speed'),
                  selected: mbps == speed,
                  onSelected: (_) => setState(() => rate.text = '$speed'),
                ),
            ]),
            if (!invalid)
              Text(
                  '${tr("Older hosts use a bitrate percentage.")} ${quality & 0xfff}%',
                  style: Theme.of(context).textTheme.bodySmall),
          ] else ...[
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('${tr("Bitrate")} · $percent%'),
                FilterChip(
                  label: Text(tr('More')),
                  selected: more,
                  onSelected: (v) => setState(() {
                    more = v;
                    if (!more && percent > 100) percent = 100;
                  }),
                ),
              ],
            ),
            Slider(
              value: percent.toDouble(),
              min: 10,
              max: more ? 2000 : 100,
              divisions: more ? 398 : 18,
              onChanged: (v) => setState(() => percent = v.round()),
            ),
          ],
          Text('${tr("FPS")} · $fps'),
          Slider(
            value: fps.toDouble(),
            min: 5,
            max: 120,
            divisions: 23,
            onChanged: (v) => setState(() => fps = v.round()),
          ),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${tr("Text clarity")} · ${tr("True color (4:4:4)")}'),
            subtitle: trueColor == null ? const Text('VP9 / AV1') : null,
            value: trueColor == true,
            onChanged: trueColor == null
                ? null
                : (v) => setState(() => trueColor = v == true),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton(
              onPressed: invalid || applying
                  ? null
                  : () async {
                      setState(() => applying = true);
                      try {
                        await widget.onApply(quality, fps, change, trueColor);
                      } finally {
                        if (mounted) setState(() => applying = false);
                      }
                    },
              child: Text(tr('Apply')),
            ),
          ),
        ],
      ),
    );
  }
}
