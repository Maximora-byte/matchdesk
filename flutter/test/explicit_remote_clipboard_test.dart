import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _DesktopSession extends Fake implements FFI {
  @override
  final SessionID sessionId = const Uuid().v4obj();

  @override
  final ConnType connType = ConnType.defaultConn;

  late final FfiModel model = FfiModel(WeakReference(this));
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final writes = <String>[];

  setUp(() {
    writes.clear();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          writes.add(call.arguments['text'] as String);
        }
        return null;
      },
    );
  });

  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    );
  });

  test('remote clipboard is written locally only after an explicit copy',
      () async {
    final session = _DesktopSession();
    session.model.receiveRemoteClipboard('remote text');
    expect(writes, isEmpty);

    expect(await session.model.copyRemoteClipboard(), isTrue);
    expect(writes, ['remote text']);
  });

  test('clipboard data cannot survive a permission reset or another session',
      () async {
    final first = _DesktopSession();
    final second = _DesktopSession();
    first.model.receiveRemoteClipboard('first session');

    expect(await second.model.copyRemoteClipboard(), isFalse);
    first.model.clearPermissions();
    expect(await first.model.copyRemoteClipboard(), isFalse);
    expect(writes, isEmpty);
  });

  test('revoked clipboard permission discards buffered and incoming text',
      () async {
    final session = _DesktopSession();
    session.model.receiveRemoteClipboard('before revocation');
    session.model.setPermissions({'clipboard': false});
    session.model.receiveRemoteClipboard('after revocation');

    expect(await session.model.copyRemoteClipboard(), isFalse);
    session.model.setPermissions({'clipboard': true});
    expect(await session.model.copyRemoteClipboard(), isFalse);
    expect(writes, isEmpty);
  });
}
