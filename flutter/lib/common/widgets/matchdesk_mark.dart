import 'package:flutter/material.dart';

const matchDeskName = 'MatchDesk';
const matchDeskBlue = Color(0xFF2355D8);

class MatchDeskIcon extends StatelessWidget {
  const MatchDeskIcon({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/matchdesk-mark.png',
        width: size,
        height: size,
        excludeFromSemantics: true,
      );
}

class MatchDeskMark extends StatelessWidget {
  const MatchDeskMark({super.key, this.label = matchDeskName});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const MatchDeskIcon(size: 28),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.25,
            ),
          ),
        ),
      ],
    );
  }
}
