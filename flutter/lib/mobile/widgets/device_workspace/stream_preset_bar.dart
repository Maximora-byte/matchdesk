import 'package:flutter/material.dart';

import '../../../common/matchdesk_stream_profile.dart';
import '../../../common/matchdesk_tokens.dart';

class StreamPresetBar extends StatelessWidget {
  const StreamPresetBar({
    super.key,
    required this.preset,
    required this.onSelected,
    required this.translate,
    this.enabled = true,
  });

  final MatchDeskStreamPreset preset;
  final ValueChanged<MatchDeskStreamPreset> onSelected;
  final String Function(String) translate;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final tr = translate;
    final colors = MdModeColors.from(context);

    ChoiceChip chip(MatchDeskStreamPreset value, String label) {
      final selected = value == preset;
      return ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: enabled
            ? (selected) {
                if (selected) onSelected(value);
              }
            : null,
        backgroundColor: colors.streamContainer,
        selectedColor: colors.stream,
        disabledColor: selected ? colors.stream : colors.streamContainer,
        checkmarkColor: colors.onStream,
        labelStyle: TextStyle(
          color: selected ? colors.onStream : colors.onStreamContainer,
        ),
        materialTapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
      );
    }

    return Semantics(
      label: tr('Stream preset'),
      container: true,
      explicitChildNodes: true,
      child: Wrap(
        spacing: MdSpace.sm,
        children: [
          chip(MatchDeskStreamPreset.office, tr('Office preset')),
          chip(MatchDeskStreamPreset.game, tr('Game preset')),
          chip(MatchDeskStreamPreset.ultra, tr('4K · 60 fps · 80 Mbps')),
          chip(MatchDeskStreamPreset.wide, tr('2560×1600 · 120 fps · HEVC')),
          if (preset == MatchDeskStreamPreset.custom)
            Semantics(
              selected: true,
              child: Chip(
                label: Text(tr('Custom')),
                backgroundColor: colors.stream,
                labelStyle: TextStyle(color: colors.onStream),
                materialTapTargetSize: MaterialTapTargetSize.padded,
                visualDensity: VisualDensity.standard,
              ),
            ),
        ],
      ),
    );
  }
}
