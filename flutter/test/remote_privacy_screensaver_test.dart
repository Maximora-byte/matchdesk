import 'package:flutter_hbb/common.dart' show SessionID;
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _VersionBinding extends Fake implements RustdeskImpl {
  @override
  int versionToNumber({required String v, dynamic hint}) =>
      {'1.2.0': 10200, '1.5.3': 10503}[v]!;
}

class _Session extends Fake implements FFI {
  @override
  final SessionID sessionId = const Uuid().v4obj();

  @override
  ConnType connType = ConnType.defaultConn;

  @override
  bool closed = false;
}

void main() {
  late _Session session;
  late FfiModel model;

  setUp(() {
    session = _Session();
    model = FfiModel(WeakReference(session));
    model.pi
      ..platform = kPeerPlatformWindows
      ..version = '1.5.3'
      ..platformAdditions = {'matchdesk_privacy_screensaver': true};
  });

  test('remote control requires a Windows peer that advertises screensaver',
      () {
    expect(model.canStartPrivacyScreensaver, isTrue);

    model.pi.platformAdditions.clear();
    expect(model.canStartPrivacyScreensaver, isFalse);
    model.pi.platformAdditions['matchdesk_privacy_screensaver'] = 'true';
    expect(model.canStartPrivacyScreensaver, isFalse);
    model.pi.platformAdditions['matchdesk_privacy_screensaver'] = true;

    model.pi.platform = kPeerPlatformLinux;
    expect(model.canStartPrivacyScreensaver, isFalse);
    model.pi.platform = kPeerPlatformWindows;
    session.connType = ConnType.viewCamera;
    expect(model.canStartPrivacyScreensaver, isFalse);

    session.connType = ConnType.defaultConn;
    session.closed = true;
    expect(model.canStartPrivacyScreensaver, isFalse);
  });

  test('screensaver action honors keyboard, privacy and view-only state', () {
    model.setPermissions({'keyboard': false});
    expect(model.canStartPrivacyScreensaver, isFalse);

    model.setPermissions({'privacy_mode': false});
    expect(model.canStartPrivacyScreensaver, isFalse);

    model.setPermissions({});
    platformFFI.setBindingForTesting(_VersionBinding());
    model.setViewOnly('test-peer', true);
    expect(model.canStartPrivacyScreensaver, isFalse);
  });
}
