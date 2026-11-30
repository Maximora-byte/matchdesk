import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

const matchAllDeskName = 'Match ALL Desk';

class MatchDeskMark extends StatelessWidget {
  const MatchDeskMark({super.key, this.label = matchAllDeskName});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: SvgPicture.asset(
            'assets/icon.svg',
            width: 28,
            height: 28,
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}
