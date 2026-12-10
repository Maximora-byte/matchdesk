import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/common.dart';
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
