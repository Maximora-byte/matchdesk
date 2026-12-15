import 'package:flutter/gestures.dart';
import 'package:flutter_hbb/models/ipad_trackpad.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late IPadTrackpad pad;
  late List<(int, int)> scrolls;
  late List<double> zooms;

  setUp(() {
    pad = IPadTrackpad();
    scrolls = [];
    zooms = [];
  });

  void update(double x, double y, {double scale = 1, double speed = 1}) {
    pad.update(
      PointerPanZoomUpdateEvent(
          panDelta: Offset(x, y), scale: scale, position: const Offset(55, 87)),
      speed: speed,
      scroll: (x, y) => scrolls.add((x, y)),
      zoom: (factor, position) {
        expect(position, const Offset(55, 87));
        zooms.add(factor);
      },
    );
  }

  test('trackpad suppresses cross-axis noise but keeps diagonals', () {
    update(1, 30);
    update(-20, 2);
    update(3, 4);
    expect(scrolls, [(0, 30), (-20, 0), (3, 4)]);
    expect(zooms, isEmpty);
  });

  test('fractional scroll, speed, direction and gesture isolation', () {
    update(0, .25, speed: 2);
    update(0, .25, speed: 2);
    update(.75, 0);
    pad.reset();
    update(.5, 0);
    expect(scrolls, [(0, 1)]);
    pad.reset();
    pad.natural = false;
    update(10, 0, speed: .5);
    update(0, 15, speed: 2);
    expect(scrolls, [(0, 1), (-5, 0), (0, -30)]);
  });

  test('pinching never sends centroid motion or a trailing scroll', () {
    update(0, 5, scale: 1.25);
    update(4, 0, scale: 1.25);
    update(0, -6);
    expect(zooms, [1.25, .8]);
    expect(scrolls, isEmpty);
    pad.reset();
    pad.pinch = false;
    update(0, -5, scale: 1.5);
    update(0, 7);
    expect(zooms, [1.25, .8]);
    expect(scrolls, isEmpty);
    pad.reset();
    update(6, 0);
    expect(scrolls, [(6, 0)]);
  });
}
