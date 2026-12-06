import 'package:flutter/material.dart';

import '../../../common/matchdesk_tokens.dart';

class ModeAction {
  const ModeAction({
    required this.mode,
    required this.title,
    required this.subtitle,
    this.onPressed,
    this.disabledReason,
  });

  final MdMode mode;
  final String title;
  final String subtitle;
  final VoidCallback? onPressed;
  final String? disabledReason;
}

class ModeActionBar extends StatelessWidget {
  const ModeActionBar({
    super.key,
    required this.actions,
    required this.preferred,
  });

  final List<ModeAction> actions;
  final MdMode preferred;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();

    final textScaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = constraints.hasBoundedWidth &&
            constraints.maxWidth >= actions.length * textScaler.scale(128);
        final tiles = <Widget>[
          for (final (index, action) in actions.indexed) ...[
            if (index > 0)
              horizontal
                  ? const SizedBox(width: MdSpace.sm)
                  : const SizedBox(height: MdSpace.sm),
            if (horizontal)
              Expanded(child: _ModeTile(action, preferred, horizontal: true))
            else
              _ModeTile(action, preferred, horizontal: false),
          ],
        ];

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (horizontal)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: tiles,
                ),
              )
            else
              ...tiles,
            for (final action in actions)
              if (action.onPressed == null && action.disabledReason != null)
                _DisabledReason(action.disabledReason!),
          ],
        );
      },
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile(this.action, this.preferred, {required this.horizontal});

  final ModeAction action;
  final MdMode preferred;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MdModeColors.from(context).of(action.mode);
    final enabled = action.onPressed != null;
    final (background, foreground) =
        switch ((enabled, action.mode == preferred)) {
      (false, _) => (
          theme.colorScheme.surfaceContainerHighest,
          theme.colorScheme.onSurfaceVariant,
        ),
      (true, true) => (palette.fill, palette.onFill),
      (true, false) => (palette.container, palette.onContainer),
    };
    const radius = BorderRadius.all(Radius.circular(MdRadius.md));
    final icon = Icon(mdModeIcon(action.mode), size: 24, color: foreground);
    final copy = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(action.title,
            style: theme.textTheme.titleMedium?.copyWith(color: foreground)),
        Text(
          action.subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(color: foreground),
        ),
      ],
    );

    return Semantics(
      key: ValueKey('md-mode-${action.mode.name}'),
      container: true,
      button: true,
      enabled: enabled,
      label: '${action.title}, ${action.subtitle}',
      child: Material(
        color: background,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: action.onPressed,
          borderRadius: radius,
          focusColor: foreground.withOpacity(0.12),
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 76),
              child: Padding(
                padding: const EdgeInsets.all(MdSpace.md),
                child: horizontal
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          icon,
                          const SizedBox(height: MdSpace.sm),
                          copy
                        ],
                      )
                    : Row(
                        children: [
                          icon,
                          const SizedBox(width: MdSpace.md),
                          Expanded(child: copy),
                          const SizedBox(width: MdSpace.sm),
                          Icon(Icons.chevron_right, color: foreground),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DisabledReason extends StatelessWidget {
  const _DisabledReason(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(top: MdSpace.sm),
        child: Row(
          children: [
            Icon(Icons.info_outline, size: 16, color: foreground),
            const SizedBox(width: MdSpace.sm),
            Expanded(
              child: Text(text,
                  style:
                      theme.textTheme.bodySmall?.copyWith(color: foreground)),
            ),
          ],
        ),
      ),
    );
  }
}
