import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/peer_model.dart';
import 'formatter/id_formatter.dart';
import 'matchdesk_tokens.dart';

typedef MatchDeskPeerSummary = ({
  String id,
  String title,
  String platform,
  bool online,
});

typedef MatchDeskModeIntent = ({String id, MdMode mode});

abstract final class MatchDeskDeviceSelection {
  static final _selected = _PeerSelectionNotifier();
  static final intent = ValueNotifier<MatchDeskModeIntent?>(null);
  static int _mounted = 0;

  static ValueNotifier<MatchDeskPeerSummary?> get selected => _selected;

  static bool get workspaceMounted => _mounted > 0;

  static void attach() => _mounted++;

  static void detach() {
    assert(_mounted > 0);
    _mounted--;
    if (_mounted == 0) {
      // A workspace can detach during widget disposal while the tree is locked.
      scheduleMicrotask(() {
        if (!workspaceMounted) selected.value = null;
      });
    }
  }

  static void select(Peer peer) => _selected.select(summarize(peer));

  static MatchDeskPeerSummary summarize(Peer peer) {
    final title = peer.alias.isNotEmpty ? peer.alias : peer.hostname;
    return (
      id: peer.id,
      title: title.isNotEmpty ? title : formatID(peer.id),
      platform: peer.platform,
      online: peer.online,
    );
  }
}

class _PeerSelectionNotifier extends ValueNotifier<MatchDeskPeerSummary?> {
  _PeerSelectionNotifier() : super(null);

  void select(MatchDeskPeerSummary summary) {
    if (value == summary) {
      notifyListeners();
    } else {
      value = summary;
    }
  }
}
