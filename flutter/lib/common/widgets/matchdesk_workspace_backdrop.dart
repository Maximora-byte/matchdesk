import 'package:flutter/material.dart';

import '../matchdesk_tokens.dart';

class MatchDeskWorkspaceBackdrop extends StatelessWidget {
  const MatchDeskWorkspaceBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final canvas = Theme.of(context).scaffoldBackgroundColor;
    final desktop = MdModeColors.from(context).desktop;
    return Material(
      type: MaterialType.transparency,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: const [0, 0.72],
            colors: [
              Color.alphaBlend(desktop.withOpacity(0.10), canvas),
              canvas,
            ],
          ),
        ),
        child: child,
      ),
    );
  }
}
