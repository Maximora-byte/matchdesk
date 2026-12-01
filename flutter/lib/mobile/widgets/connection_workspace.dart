import 'package:flutter/material.dart';

class ConnectionWorkspace extends StatefulWidget {
  const ConnectionWorkspace({
    super.key,
    required this.connection,
    required this.peers,
  });

  final Widget connection;
  final Widget peers;

  @override
  State<ConnectionWorkspace> createState() => _ConnectionWorkspaceState();
}

class _ConnectionWorkspaceState extends State<ConnectionWorkspace> {
  final _connectionKey = GlobalKey();
  final _peersKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final connection =
        KeyedSubtree(key: _connectionKey, child: widget.connection);
    final peers = KeyedSubtree(key: _peersKey, child: widget.peers);
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 760;
      if (!wide) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(child: connection),
            SliverFillRemaining(hasScrollBody: true, child: peers),
          ]),
        );
      }
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            flex: 5,
            child: SingleChildScrollView(child: connection),
          ),
          const SizedBox(width: 24),
          Expanded(
            flex: 6,
            child: Material(
              color: Theme.of(context).colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(padding: const EdgeInsets.all(8), child: peers),
            ),
          ),
        ]),
      );
    });
  }
}
