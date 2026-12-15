import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/gestures.dart';
import 'package:flutter_hbb/common/widgets/remote_input.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

class _Input extends Fake implements InputModel {
  _Input(this.events);
  final List<Object> events;

  @override
  final isPhysicalMouse = true.obs;

  @override
  bool shouldIgnoreTouchTap(Offset position) => true;

  @override
  Future<void> tapDown(MouseButtons button) async =>
      events.add(('down', button));

  @override
  Future<void> tapUp(MouseButtons button) async => events.add(('up', button));
}

class _Cursor extends Fake implements CursorModel {
  _Cursor(this.events);
  final List<Object> events;

  @override
  bool isInRemoteRect(Offset point) => true;

  @override
  Future<bool> move(double x, double y) async {
    events.add(Offset(x, y));
    return true;
  }
}

class _Peer extends Fake implements FfiModel {
  @override
  bool get touchMode => false;

  @override
  bool get isPeerMobile => false;

  @override
  bool get isPeerAndroid => false;
}

class _Session extends Fake implements FFI {
  _Session(List<Object> events)
      : inputModel = _Input(events),
        cursorModel = _Cursor(events);

  @override
  final InputModel inputModel;
  @override
  final CursorModel cursorModel;
  @override
  final ffiModel = _Peer();
}

void main() {
  testWidgets('iPad PanZoom reaches only the pointer listener, not the canvas',
      (tester) async {
    final previousIsIPad = isIPad;
    isIPad = true;
    addTearDown(() => isIPad = previousIsIPad);

    final session = _Session([]);
    var updates = 0;
    await tester.pumpWidget(Listener(
      onPointerPanZoomUpdate: (_) => updates++,
      child: RawTouchGestureDetectorRegion(
        ffi: session,
        child: const ColoredBox(color: Color(0xff000000)),
      ),
    ));
    for (final physicalMouse in [true, false]) {
      session.inputModel.isPhysicalMouse.value = physicalMouse;
      await tester.pump();
      final detector =
          tester.widget<RawGestureDetector>(find.byType(RawGestureDetector));
      final factory = detector.gestures[CustomTouchGestureRecognizer]!;
      final recognizer = factory.constructor() as CustomTouchGestureRecognizer;
      factory.initializer(recognizer);
      expect(
          recognizer.isPointerPanZoomAllowed(const PointerPanZoomStartEvent()),
          isFalse);
      expect(recognizer.supportedDevices, contains(PointerDeviceKind.stylus));
      if (!physicalMouse) {
        expect(recognizer.supportedDevices, contains(PointerDeviceKind.touch));
      }
      recognizer.dispose();
      const point = Offset(80, 90);
      final pad = TestPointer(10, PointerDeviceKind.trackpad);
      await tester.sendEventToBinding(pad.panZoomStart(point));
      await tester.sendEventToBinding(
          pad.panZoomUpdate(point, pan: const Offset(0, 50)));
      await tester.sendEventToBinding(pad.panZoomEnd());
      await tester.pump();
    }
    expect(updates, 2);
  });

  testWidgets('excluding PanZoom retains touch-screen pinch and pan',
      (tester) async {
    final updates = <ScaleUpdateDetails>[];
    await tester.pumpWidget(RawGestureDetector(
      gestures: {
        CustomTouchGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<CustomTouchGestureRecognizer>(
          () => CustomTouchGestureRecognizer(),
          (gesture) => gesture
            ..excludeTrackpad = true
            ..supportedDevices = kTouchBasedDeviceKinds
            ..onTwoFingerScaleUpdate = updates.add,
        ),
      },
      child: const ColoredBox(color: Color(0xff000000)),
    ));
    final a = await tester.startGesture(const Offset(100, 100));
    final b = await tester.startGesture(const Offset(200, 100));
    await a.moveBy(const Offset(-50, 0));
    await b.moveBy(const Offset(50, 0));
    await a.moveBy(const Offset(0, 50));
    await b.moveBy(const Offset(0, 50));
    await b.up();
    await a.up();
    await tester.pump(const Duration(milliseconds: 250));
    expect(updates.any((event) => event.scale > 1), isTrue);
    expect(updates.any((event) => event.focalPointDelta.dy > 0), isTrue);
  });

  testWidgets('Pencil clicks at the tip after a physical mouse click',
      (tester) async {
    final previousIsIPad = isIPad;
    isIPad = true;
    addTearDown(() => isIPad = previousIsIPad);

    final events = <Object>[];
    await tester.pumpWidget(RawTouchGestureDetectorRegion(
      ffi: _Session(events),
      child: const ColoredBox(color: Color(0xff000000)),
    ));

    const point = Offset(100, 80);
    await tester.tapAt(point, kind: PointerDeviceKind.touch);
    await tester.pump(kDoubleTapTimeout);
    expect(events, isEmpty);

    await tester.tapAt(point, kind: PointerDeviceKind.stylus);
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(events, [
      point,
      ('down', MouseButtons.left),
      ('up', MouseButtons.left),
    ]);
  });
}
