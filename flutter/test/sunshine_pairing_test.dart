import 'dart:convert';
import 'dart:io';

import 'package:flutter_hbb/desktop/sunshine_pairing.dart';
import 'package:flutter_test/flutter_test.dart';

const _id = '0123456789abcdef0123456789abcdef';
const _auth = 'Basic YWRtaW46dGVzdC1wYXNzd29yZA==';

void main() {
  late Directory temp;
  late HttpServer server;
  late File pinFile;
  late SunshinePairingBackend backend;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('sunshine-pairing-test');
    pinFile = await File('${temp.path}/cert.pem').writeAsString(_certificate);
    final tls = SecurityContext()
      ..useCertificateChainBytes(utf8.encode(_certificate))
      ..usePrivateKeyBytes(utf8.encode(_testKey));
    server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, tls);
    backend = SunshinePairingBackend.loopback(
      certificate: pinFile,
      port: server.port,
    );
  });

  tearDown(() async {
    await server.close(force: true);
    await temp.delete(recursive: true);
  });

  test('creates a fresh account and approves the selected pairing request',
      () async {
    var initialized = false;
    var approved = false;
    final requestPaths = <String>[];
    server.listen((request) async {
      final response = request.response;
      response.headers.contentType = ContentType.json;
      final path = '${request.method} ${request.uri.path}';
      requestPaths.add(path);
      final auth = request.headers.value(HttpHeaders.authorizationHeader);
      switch (path) {
        case 'POST /api/password':
          expect(initialized, isFalse);
          expect(auth, isNull);
          expect(jsonDecode(await utf8.decoder.bind(request).join()), {
            'newUsername': 'admin',
            'newPassword': 'test-password',
            'confirmNewPassword': 'test-password',
          });
          initialized = true;
          response.write('{"status":true}');
        case 'GET /api/pin' when !initialized:
          response.statusCode = HttpStatus.temporaryRedirect;
          response.headers.set(HttpHeaders.locationHeader, '/welcome');
        case _ when auth != _auth:
          response.statusCode = HttpStatus.unauthorized;
        case 'GET /api/pin':
          response.write(
              '{"pairings":[{"id":"$_id","name":"iPad","address":"100.64.1.5"}]}');
        case 'GET /api/csrf-token':
          response.write('{"csrf_token":"example!%&()=-token"}');
        case 'POST /api/pin':
          expect(request.headers.value('X-CSRF-Token'), 'example!%&()=-token');
          expect(jsonDecode(await utf8.decoder.bind(request).join()), {
            'pairing_id': _id,
            'pin': '0123',
            'name': '客厅 iPad',
          });
          approved = true;
          response.write('{"status":true}');
        default:
          fail('Unexpected request method or path');
      }
      await response.close();
    });

    expect(await backend.accountState(), SunshineAccountState.unconfigured);
    await backend.createAccount(
      username: 'admin',
      password: 'test-password',
      confirmPassword: 'test-password',
    );
    expect(
        await backend.accountState(), SunshineAccountState.credentialsRequired);
    final pairings = await backend.pendingPairings(
      username: 'admin',
      password: 'test-password',
    );
    expect(pairings.single.id, _id);
    expect(pairings.single.name, 'iPad');
    expect(pairings.single.address, '100.64.1.5');
    expect(
      await backend.submitPin(
        username: 'admin',
        password: 'test-password',
        pairingId: pairings.single.id,
        pin: '0123',
        name: '客厅 iPad',
      ),
      isTrue,
    );
    expect(approved, isTrue);
    expect(requestPaths, [
      'GET /api/pin',
      'POST /api/password',
      'GET /api/pin',
      'GET /api/pin',
      'GET /api/csrf-token',
      'POST /api/pin',
    ]);
  });

  test('rejects an endpoint with a different certificate before authentication',
      () async {
    final badPin = _certificate.replaceFirst('MIIBZT', 'NIIBZT');
    await pinFile.writeAsString(badPin);
    server.listen((request) {
      fail('TLS pin mismatch must prevent all HTTP requests');
    });

    await expectLater(
      backend.pendingPairings(username: 'admin', password: 'test-password'),
      throwsA(isA<SunshinePairingException>().having(
        (exception) => exception.error,
        'error',
        SunshinePairingError.untrusted,
      )),
    );
  });
}

// Public synthetic certificate and key for the loopback test server only.
const _certificate = '''
-----BEGIN CERTIFICATE-----
MIIBZTCCAQugAwIBAgIUfgvNNGYymwpeFqFY5U4Va4adYwcwCgYIKoZIzj0EAwIw
IDEeMBwGA1UEAwwVU3Vuc2hpbmUgVGVzdCBGaXh0dXJlMCAXDTIwMDEwMTAwMDAw
MFoYDzIwOTkwMTAxMDAwMDAwWjAgMR4wHAYDVQQDDBVTdW5zaGluZSBUZXN0IEZp
eHR1cmUwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAASQvSEeSV8gamzRXHQUVD2a
tuNVrvvWzG95kqdKR9ZpUf78u5XyAL0hFiFo6fHNOxDaqoxXY/wnwq7vYAPIymlo
oyEwHzAdBgNVHQ4EFgQUecmWAP2IDf/xfmh1v9tS5VyyArQwCgYIKoZIzj0EAwID
SAAwRQIhAP+M4kLdMyC6nT0yDuz+f8NXLz9c2XTD4C4CwZyolb2vAiBKI2Cv8XiZ
9VMvmBzKkPfvkWOWDqqPuZGe8vzHb9Gd1w==
-----END CERTIFICATE-----
''';

const _testKey = '''
-----BEGIN EC PRIVATE KEY-----
MHcCAQEEIKUUlh0ucEbWw9zmOP2eEI8deaVszeQD9EEYfF4RGh8soAoGCCqGSM49
AwEHoUQDQgAEkL0hHklfIGps0Vx0FFQ9mrbjVa771sxveZKnSkfWaVH+/LuV8gC9
IRYhaOnxzTsQ2qqMV2P8J8Ku72ADyMppaA==
-----END EC PRIVATE KEY-----
''';
