import 'package:flutter/gestures.dart';

/// One iPad trackpad gesture. Screen touches never enter this path.
class IPadTrackpad {
  static const naturalKey = 'ipad-trackpad-natural';
  static const pinchKey = 'ipad-trackpad-pinch';

  bool natural = true;
  bool pinch = true;

  Offset _remaining = Offset.zero;
  double _scale = 1;
  bool _pinching = false;

  void reset() {
    _remaining = Offset.zero;
    _scale = 1;
    _pinching = false;
  }

  void update(
    PointerPanZoomUpdateEvent event, {
    required double speed,
    required void Function(int, int) scroll,
    required void Function(double, Offset) zoom,
  }) {
    final scale = event.scale;
    if (!scale.isFinite || scale <= 0) return;
    // A pinch can also carry centroid movement. Never scroll underneath it,
    // even if the user disabled local zoom or returned to scale 1.
    if (_pinching || scale != 1) {
      _pinching = true;
      if (pinch && scale != _scale) zoom(scale / _scale, event.position);
      _scale = scale;
      return;
    }
    final delta = event.panDelta;
    if (!delta.isFinite || delta == Offset.zero) return;
    final x = delta.dx.abs();
    final y = delta.dy.abs();
    // Ignore cross-axis jitter but preserve deliberate diagonal scrolling.
    final filtered = y >= 1.6 * x
        ? Offset(0, delta.dy)
        : x >= 1.6 * y
            ? Offset(delta.dx, 0)
            : delta;
    _remaining += filtered * (natural ? speed : -speed);
    final dx = _remaining.dx.truncate();
    final dy = _remaining.dy.truncate();
    _remaining -= Offset(dx.toDouble(), dy.toDouble());
    if (dx != 0 || dy != 0) scroll(dx, dy);
  }
}
