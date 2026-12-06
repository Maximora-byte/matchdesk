import 'package:flutter/material.dart';

import '../../common/matchdesk_tokens.dart';
import '../../common/widgets/matchdesk_workspace_backdrop.dart';

class ConnectionWorkspace extends StatefulWidget {
  const ConnectionWorkspace({
    super.key,
    required this.idField,
    required this.detail,
    required this.peers,
    this.selection,
  });

  final Widget idField;
  final Widget? detail;
  final Widget peers;
  final Listenable? selection;

  @override
  State<ConnectionWorkspace> createState() => _ConnectionWorkspaceState();
}

class _ConnectionWorkspaceState extends State<ConnectionWorkspace> {
  final _idFieldKey = GlobalKey();
  final _detailKey = GlobalKey();
  final _peersKey = GlobalKey();
  bool _wide = false;

  @override
  void initState() {
    super.initState();
    widget.selection?.addListener(_showSelectedDetail);
  }

  @override
  void didUpdateWidget(covariant ConnectionWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection != widget.selection) {
      oldWidget.selection?.removeListener(_showSelectedDetail);
      widget.selection?.addListener(_showSelectedDetail);
    }
  }

  @override
  void dispose() {
    widget.selection?.removeListener(_showSelectedDetail);
    super.dispose();
  }

  void _showSelectedDetail() {
    if (_wide) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final detailContext = _detailKey.currentContext;
      if (!mounted || _wide || detailContext == null) return;
      Scrollable.ensureVisible(
        detailContext,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final idField = KeyedSubtree(key: _idFieldKey, child: widget.idField);
    final detail = widget.detail == null
        ? null
        : KeyedSubtree(key: _detailKey, child: widget.detail!);
    final peers = KeyedSubtree(key: _peersKey, child: widget.peers);
    final layout = LayoutBuilder(builder: (context, constraints) {
      _wide = constraints.maxWidth >= 760;
      if (!_wide) {
        return Padding(
          padding:
              const EdgeInsets.fromLTRB(MdSpace.lg, MdSpace.sm, MdSpace.lg, 0),
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(child: idField),
            if (detail != null) ...[
              const SliverToBoxAdapter(child: SizedBox(height: MdSpace.sm)),
              SliverToBoxAdapter(child: detail),
            ],
            SliverFillRemaining(hasScrollBody: true, child: peers),
          ]),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: MdSpace.xl, vertical: MdSpace.lg),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            flex: 5,
            child: Column(children: [
              idField,
              const SizedBox(height: MdSpace.md),
              Expanded(
                child: Material(
                  color: Theme.of(context).colorScheme.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(MdRadius.lg),
                    side: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                      padding: const EdgeInsets.all(MdSpace.sm), child: peers),
                ),
              ),
            ]),
          ),
          if (detail != null) ...[
            const SizedBox(width: MdSpace.xl),
            Expanded(
              flex: 6,
              child: SingleChildScrollView(child: detail),
            ),
          ],
        ]),
      );
    });
    return MatchDeskWorkspaceBackdrop(child: layout);
  }
}
