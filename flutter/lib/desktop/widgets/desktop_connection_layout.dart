import 'dart:math';

import 'package:flutter/material.dart';

import '../../common/widgets/matchdesk_workspace_backdrop.dart';

class DesktopConnectionLayout extends StatelessWidget {
  const DesktopConnectionLayout({
    super.key,
    required this.connectionForm,
    required this.peers,
    this.workspace,
    this.footer,
  });

  final Widget connectionForm;
  final Widget peers;
  final Widget? workspace;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(builder: (context, constraints) {
            // Leave room for the peer toolbar and a device row when the
            // connection form grows under large text or a short window.
            final peerSpace = min(constraints.maxHeight / 2,
                72.0 + MediaQuery.textScalerOf(context).scale(24));
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(
                              maxHeight: constraints.maxHeight - peerSpace),
                          child: SingleChildScrollView(
                            primary: false,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 720),
                                child: connectionForm,
                              ),
                            ),
                          ),
                        ),
                        Expanded(child: peers),
                      ],
                    ),
                  ),
                  if (workspace case final child?) ...[
                    const SizedBox(width: 16),
                    SizedBox(
                      width: 400,
                      child: MatchDeskWorkspaceBackdrop(
                        child: SingleChildScrollView(
                          primary: false,
                          padding: const EdgeInsets.only(top: 16),
                          child: child,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
        ),
        if (footer case final child?) ...[
          const Divider(height: 1),
          child,
        ],
      ],
    );
  }
}
