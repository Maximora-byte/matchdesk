import 'package:flutter/material.dart';

import '../../../common/matchdesk_tokens.dart';

enum StatusTone { neutral, success, warning, info }

class StatusChip extends StatelessWidget {
  const StatusChip(
      {super.key, required this.label, required this.tone, this.icon});

  final String label;
  final StatusTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final modes = MdModeColors.from(context);
    final accent = switch (tone) {
      StatusTone.neutral => theme.colorScheme.onSurfaceVariant,
      StatusTone.success => modes.success,
      StatusTone.warning => modes.warning,
      StatusTone.info => modes.desktop,
    };
    // Light success green falls below AA for small text on its own tint.
    final foreground =
        tone == StatusTone.success && theme.brightness == Brightness.light
            ? theme.colorScheme.onSurfaceVariant
            : accent;

    return Container(
      constraints: const BoxConstraints(minHeight: 24),
      padding: const EdgeInsets.symmetric(horizontal: MdSpace.sm),
      decoration: ShapeDecoration(
        color: accent.withOpacity(0.12),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon case final icon?)
            Icon(icon, size: 14, color: accent)
          else
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
            ),
          const SizedBox(width: MdSpace.xs),
          Flexible(
            child: Text(label,
                style: theme.textTheme.labelSmall?.copyWith(color: foreground)),
          ),
        ],
      ),
    );
  }
}
