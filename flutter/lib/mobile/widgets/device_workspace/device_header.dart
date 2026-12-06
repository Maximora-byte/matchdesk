import 'package:flutter/material.dart';

import '../../../common/matchdesk_tokens.dart';

class DeviceHeader extends StatelessWidget {
  const DeviceHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.platformIcon,
    this.chips = const [],
    this.trailing = const [],
  });

  final String title;
  final String subtitle;
  final IconData platformIcon;
  final List<Widget> chips;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final desktop = MdModeColors.from(context).of(MdMode.desktop);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(MdRadius.md),
            border: Border.all(color: desktop.onContainer.withOpacity(0.16)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                desktop.container,
                Color.alphaBlend(
                  desktop.container.withOpacity(0.58),
                  theme.colorScheme.surface,
                ),
              ],
            ),
          ),
          child: Icon(platformIcon, size: 24, color: desktop.onContainer),
        ),
        const SizedBox(width: MdSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (chips.isNotEmpty) ...[
                const SizedBox(height: MdSpace.sm),
                Wrap(spacing: 6, runSpacing: 6, children: chips),
              ],
            ],
          ),
        ),
        ...trailing,
      ],
    );
  }
}
