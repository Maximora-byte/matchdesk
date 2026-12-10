import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:path/path.dart' as p;

import 'windows_host_paths.dart';

enum SunshineAccountState { unconfigured, credentialsRequired }

enum SunshinePairingError {
  unsupported,
  unavailable,
  untrusted,
  credentialsRejected,
  invalidInput,
  unexpectedResponse,
  timeout,
}

class SunshinePairingException implements Exception {
  const SunshinePairingException(this.error);

  final SunshinePairingError error;
}

class SunshinePendingPairing {
  const SunshinePendingPairing({
    required this.id,
    required this.name,
    required this.address,
  });

  final String id;
  final String name;
  final String address;
}

abstract interface class SunshinePairingBackend {
  factory SunshinePairingBackend.windows() => _LocalSunshinePairingBackend(
      certificate: _managedCertificate(), port: 47990);

  @visibleForTesting
  factory SunshinePairingBackend.loopback({
    required File certificate,
    required int port,
  }) =>
      _LocalSunshinePairingBackend(certificate: certificate, port: port);

  Future<SunshineAccountState> accountState();

  Future<void> createAccount({
    required String username,
    required String password,
    required String confirmPassword,
  });

  Future<List<SunshinePendingPairing>> pendingPairings({
    required String username,
    required String password,
  });

  Future<bool> submitPin({
    required String username,
    required String password,
    required String pairingId,
    required String pin,
    required String name,
  });
}

File? _managedCertificate() {
  final directory = windowsHostDirectory();
  return directory == null
      ? null
      : File(p.join(directory, 'sunshine-local-cert.pem'));
}

class _LocalSunshinePairingBackend implements SunshinePairingBackend {
  const _LocalSunshinePairingBackend({
    required File? certificate,
    required int port,
  })  : _certificate = certificate,
        _port = port;

  static const _pinPath = '/api/pin';
  static const _maximumResponseBytes = 256 * 1024;
  static const _maximumCertificateBytes = 16 * 1024;
  static const _requestTimeout = Duration(seconds: 5);
  static const _completionTimeout = Duration(seconds: 20);
  static final _idPattern = RegExp(r'^[0-9a-fA-F]{32}$');
  static final _pinPattern = RegExp(r'^[0-9]{4}$');
  static final _csrfPattern = RegExp(r'^[a-zA-Z0-9!%&()=\-]+$');
  static final _pemPattern = RegExp(
      r'^\s*-----BEGIN CERTIFICATE-----\s+([A-Za-z0-9+/=\s]+?)\s+-----END CERTIFICATE-----\s*$');

  final File? _certificate;
  final int _port;

  @override
  Future<SunshineAccountState> accountState() async {
    final response = await _request('GET', _pinPath);
    if (response.code == HttpStatus.temporaryRedirect &&
        response.location == '/welcome') {
      return SunshineAccountState.unconfigured;
    }
    if (response.code == HttpStatus.unauthorized) {
      return SunshineAccountState.credentialsRequired;
    }
    if (response.code == HttpStatus.notFound ||
        response.code == HttpStatus.methodNotAllowed) {
      throw const SunshinePairingException(SunshinePairingError.unsupported);
    }
    throw const SunshinePairingException(
        SunshinePairingError.unexpectedResponse);
  }

  @override
  Future<void> createAccount({
    required String username,
    required String password,
    required String confirmPassword,
  }) async {
    _validateCredentials(username, password);
    if (password != confirmPassword) {
      throw const SunshinePairingException(SunshinePairingError.invalidInput);
    }
    final response = await _request('POST', '/api/password', body: {
      'newUsername': username,
      'newPassword': password,
      'confirmNewPassword': confirmPassword,
    });
    if (_json(response)['status'] != true) {
      throw const SunshinePairingException(
          SunshinePairingError.unexpectedResponse);
    }
  }

  @override
  Future<List<SunshinePendingPairing>> pendingPairings({
    required String username,
    required String password,
  }) async {
    final authorization = _basicAuth(username, password);
    final response =
        await _request('GET', _pinPath, authorization: authorization);
    final pairings = _json(response)['pairings'];
    if (pairings is! List) {
      throw const SunshinePairingException(
          SunshinePairingError.unexpectedResponse);
    }
    return pairings.map((entry) {
      if (entry
          case {
            'id': final String id,
            'name': final String name,
            'address': final String address,
          } when id.length == 32 && _idPattern.hasMatch(id)) {
        return SunshinePendingPairing(id: id, name: name, address: address);
      }
      throw const SunshinePairingException(
          SunshinePairingError.unexpectedResponse);
    }).toList(growable: false);
  }

  @override
  Future<bool> submitPin({
    required String username,
    required String password,
    required String pairingId,
    required String pin,
    required String name,
  }) async {
    final authorization = _basicAuth(username, password);
    if (pairingId.length != 32 ||
        !_idPattern.hasMatch(pairingId) ||
        pin.length != 4 ||
        !_pinPattern.hasMatch(pin) ||
        name.trim().isEmpty ||
        utf8.encode(name).length > 128) {
      throw const SunshinePairingException(SunshinePairingError.invalidInput);
    }
    final tokenResponse =
        await _request('GET', '/api/csrf-token', authorization: authorization);
    final token = _json(tokenResponse)['csrf_token'];
    if (token is! String || !_csrfPattern.hasMatch(token)) {
      throw const SunshinePairingException(
          SunshinePairingError.unexpectedResponse);
    }
    final response = await _request(
      'POST',
      _pinPath,
      authorization: authorization,
      token: token,
      body: {'pairing_id': pairingId, 'pin': pin, 'name': name},
      timeout: _completionTimeout,
    );
    final status = _json(response)['status'];
    if (status is! bool) {
      throw const SunshinePairingException(
          SunshinePairingError.unexpectedResponse);
    }
    return status;
  }

  static void _validateCredentials(String username, String password) {
    if (username.trim().isEmpty || username.contains(':') || password.isEmpty) {
      throw const SunshinePairingException(SunshinePairingError.invalidInput);
    }
  }

  static String _basicAuth(String username, String password) {
    _validateCredentials(username, password);
    return 'Basic ${base64.encode(utf8.encode('$username:$password'))}';
  }

  Future<Uint8List> _readPin() async {
    final file = _certificate;
    if (file == null) {
      throw const SunshinePairingException(SunshinePairingError.unsupported);
    }
    try {
      final type = await FileSystemEntity.type(file.path, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        throw const SunshinePairingException(SunshinePairingError.unsupported);
      }
      if (type == FileSystemEntityType.file &&
          await file.length() <= _maximumCertificateBytes) {
        final pem = _pemPattern.firstMatch(await file.readAsString());
        if (pem != null) {
          return base64.decode(pem[1]!.replaceAll(RegExp(r'\s'), ''));
        }
      }
    } on FileSystemException {
      throw const SunshinePairingException(SunshinePairingError.untrusted);
    } on FormatException {
      throw const SunshinePairingException(SunshinePairingError.untrusted);
    }
    throw const SunshinePairingException(SunshinePairingError.untrusted);
  }

  Future<({int code, String? location, Uint8List body})> _request(
    String method,
    String path, {
    String? authorization,
    String? token,
    Map<String, String>? body,
    Duration timeout = _requestTimeout,
  }) async {
    final pin = await _readPin();
    // Sunshine's self-signed leaf has a GameStream name. Trust only the exact
    // valid certificate installed by the managed host setup.
    final client = HttpClient(context: SecurityContext(withTrustedRoots: false))
      ..connectionTimeout = _requestTimeout
      ..findProxy = ((_) => 'DIRECT')
      ..badCertificateCallback = (certificate, host, port) {
        final now = DateTime.now();
        return host == '127.0.0.1' &&
            port == _port &&
            !now.isBefore(certificate.startValidity) &&
            !now.isAfter(certificate.endValidity) &&
            listEquals(certificate.der, pin);
      };
    try {
      return await (() async {
        final request = await client.openUrl(
          method,
          Uri(scheme: 'https', host: '127.0.0.1', port: _port, path: path),
        );
        request.followRedirects = false;
        if (authorization != null) {
          // Sunshine's debug log redacts the canonical header name.
          request.headers
              .set('Authorization', authorization, preserveHeaderCase: true);
        }
        if (token != null) request.headers.set('X-CSRF-Token', token);
        if (body != null) {
          final jsonBody = utf8.encode(jsonEncode(body));
          request.headers.contentType = ContentType.json;
          request.contentLength = jsonBody.length;
          request.add(jsonBody);
        }
        final response = await request.close();
        final bytes = BytesBuilder(copy: false);
        if (response.statusCode == HttpStatus.ok) {
          await for (final chunk in response) {
            bytes.add(chunk);
            if (bytes.length > _maximumResponseBytes) {
              throw const SunshinePairingException(
                  SunshinePairingError.unexpectedResponse);
            }
          }
        }
        return (
          code: response.statusCode,
          location: response.headers.value(HttpHeaders.locationHeader),
          body: bytes.takeBytes(),
        );
      })()
          .timeout(timeout);
    } on TimeoutException {
      throw const SunshinePairingException(SunshinePairingError.timeout);
    } on TlsException {
      throw const SunshinePairingException(SunshinePairingError.untrusted);
    } on IOException {
      throw const SunshinePairingException(SunshinePairingError.unavailable);
    } finally {
      client.close(force: true);
    }
  }

  static Map<String, dynamic> _json(
    ({int code, String? location, Uint8List body}) response,
  ) {
    switch (response.code) {
      case HttpStatus.unauthorized:
        throw const SunshinePairingException(
            SunshinePairingError.credentialsRejected);
      case HttpStatus.badRequest:
        throw const SunshinePairingException(SunshinePairingError.invalidInput);
      case HttpStatus.notFound:
      case HttpStatus.methodNotAllowed:
        throw const SunshinePairingException(SunshinePairingError.unsupported);
      case HttpStatus.ok:
        try {
          final decoded = jsonDecode(utf8.decode(response.body));
          if (decoded is Map<String, dynamic>) return decoded;
        } on FormatException {
          throw const SunshinePairingException(
              SunshinePairingError.unexpectedResponse);
        }
    }
    throw const SunshinePairingException(
        SunshinePairingError.unexpectedResponse);
  }
}
