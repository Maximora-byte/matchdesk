import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

final _sessionId = UuidValue('00000000-0000-0000-0000-000000000000');

class _FakeFFI implements FFI {
  @override
  UuidValue get sessionId => _sessionId;

  @override
  late final FfiModel ffiModel = FfiModel(WeakReference(this));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('video payload and host samples update independently', () {
    final ffi = _FakeFFI();
    final model = QualityMonitorModel(WeakReference(ffi));
    model.updateQualityStatus({
      'speed': '2560kB/s',
      'video_kbps': '20000',
      'queued_frames': '2',
      'decode_us': '3750',
      'fps': '{"0":59}',
      'delay': '',
    });
    expect(model.data.videoRate, '20.00 Mbps');
    expect(model.data.decodeTime, '3.75 ms');
    expect(model.data.queuedFrames, 2);
    expect(model.data.fps, '59');
    model.updateQualityStatus({
      'speed': '',
      'delay': '85',
      'target_bitrate': '50000',
      'encoder_backend': '2',
      'bitrate_reduced': 'true',
      'encoder_fallback': 'false',
    });
    expect(model.data.encoder, 'Intel QSV');
    expect(model.data.bitrateReduced, isTrue);
    expect(model.data.encoderFallback, isFalse);
    expect(model.data.targetRate, '50.00 Mbps');
    expect(model.data.videoRate, '20.00 Mbps');
    model.updateQualityStatus({
      'speed': '0.50kB/s',
      'video_kbps': '0',
      'decode_us': '',
      'fps': '{"0":0}',
    });
    expect(model.data.decodeTime, isNull);
    expect(model.data.videoRate, '0 kbps');
    expect(model.data.delay, '85');
    expect(model.data.encoder, 'Intel QSV');
    model.resetSamples();
    expect(model.data.encoder, isNull);
    expect(model.data.videoRate, isNull);
    expect(model.data.bitrateReduced, isFalse);
  });

  test('missing or unknown telemetry does not infer a backend or rate', () {
    final data = QualityMonitorData();
    data.updatePerformance({'delay': '10', 'encoder_backend': '99'});
    expect(data.encoder, isNull);
    data.updatePerformance({'speed': '123kB/s', 'video_kbps': '-1'});
    expect(data.videoRate, isNull);
    expect(data.decodeTime, isNull);
    data.updatePerformance({
      'delay': '10',
      'encoder_backend': '1',
      'encoder_fallback': 'true',
    });
    expect(data.encoder, 'Software');
    expect(data.encoderFallback, isTrue);
    data.updatePerformance({'delay': '10'});
    expect(data.encoder, isNull);
    expect(data.encoderFallback, isFalse);
  });

  test('monitor shows the active display and reports the negotiated route', () {
    final ffi = _FakeFFI();
    final model = QualityMonitorModel(WeakReference(ffi));
    expect(model.direct, isNull);
    expect(model.transport, isNull);
    expect(model.resolution, isNull);
    ffi.ffiModel.pi.displays.add(Display()
      ..width = 3840
      ..height = 2160);
    ffi.ffiModel.setConnectionType('peer', true, false, 'TCP');
    expect(model.resolution, '3840 × 2160');
    expect(model.direct, isFalse);
    expect(model.transport, 'TCP');
    ffi.ffiModel.pi.currentDisplay = -1;
    expect(model.resolution, isNull);
  });

  test('native WebRTC transport has no web-specific TURN suffix', () {
    final ffi = _FakeFFI();
    ffi.ffiModel.cachedPeerData.streamType = 'WebRTC';
    final model = QualityMonitorModel(WeakReference(ffi));
    expect(isWeb, isFalse);
    expect(model.webrtcTransport, isNull);
    expect(model.transport, 'WebRTC');
  });
}
