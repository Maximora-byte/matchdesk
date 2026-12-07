import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/sunshine_pairing.dart';
import 'package:flutter_hbb/desktop/widgets/sunshine_pairing_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

class _Sunshine implements SunshinePairingBackend {
  bool configured = false;
  bool clientReady = false;
  SunshinePairingError? accountError;
  final submissions = <(String, String)>[];

  @override
  Future<SunshineAccountState> accountState() async {
    if (accountError case final error?) throw SunshinePairingException(error);
    return configured
        ? SunshineAccountState.credentialsRequired
        : SunshineAccountState.unconfigured;
  }

  @override
  Future<void> createAccount({
    required String username,
    required String password,
    required String confirmPassword,
  }) async {
    if (username != 'local-admin' || password != confirmPassword) {
      throw StateError('Unexpected account details');
    }
    configured = true;
  }

  @override
  Future<List<SunshinePendingPairing>> pendingPairings({
    required String username,
    required String password,
  }) async =>
      clientReady
          ? const [
              SunshinePendingPairing(
                  id: 'first', name: 'Kitchen iPad', address: '100.64.0.2'),
              SunshinePendingPairing(
                  id: 'second', name: 'Office iPad', address: '100.64.0.3'),
            ]
          : const [];

  @override
  Future<bool> submitPin({
    required String username,
    required String password,
    required String pairingId,
    required String pin,
    required String name,
  }) async {
    submissions.add((pairingId, pin));
    if (pin == '9999') throw TimeoutException('timeout');
    return pin == '1234';
  }
}

Future<void> _startDialog(WidgetTester tester, _Sunshine backend,
    {Future<void> Function()? browser}) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => showSunshinePairingDialog(context,
              backend: backend,
              translate: (text) => text,
              openInBrowser: browser ?? () async {}),
          child: const Text('Open pairing'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('Open pairing'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('creates the local account and confirms only a successful PIN',
      (tester) async {
    final backend = _Sunshine();
    await _startDialog(tester, backend);
    expect(find.text('Create a local streaming account'), findsOneWidget);
    final credentials = find.byType(TextFormField);
    await tester.enterText(credentials.at(0), 'local-admin');
    await tester.enterText(credentials.at(1), 'test-only-password');
    await tester.enterText(credentials.at(2), 'test-only-password');
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    expect(find.text('No device is waiting to pair.'), findsOneWidget);

    backend.clientReady = true;
    await tester.tap(find.text('Refresh devices'));
    await tester.pumpAndSettle();
    expect(find.text('Office iPad'), findsOneWidget);
    await tester.tap(find.text('Office iPad'));
    await tester.pumpAndSettle();
    final pin = find.byType(TextFormField);

    await tester.enterText(pin, '9999');
    await tester.tap(find.text('Pair device'));
    await tester.pumpAndSettle();
    expect(
        find.text('Pairing timed out. Refresh and try again.'), findsOneWidget);
    expect(find.text('Device paired'), findsNothing);

    await tester.enterText(pin, '1111');
    await tester.tap(find.text('Pair device'));
    await tester.pumpAndSettle();
    expect(find.text('The PIN was rejected. Check the code on your device.'),
        findsOneWidget);
    expect(find.text('Device paired'), findsNothing);

    await tester.enterText(pin, '1234');
    await tester.tap(find.text('Pair device'));
    await tester.pumpAndSettle();
    expect(find.text('Device paired'), findsOneWidget);
    expect(backend.submissions,
        [('second', '9999'), ('second', '1111'), ('second', '1234')]);
  });

  testWidgets('offers the browser only when the native setup is unsupported',
      (tester) async {
    final backend = _Sunshine()..accountError = SunshinePairingError.untrusted;
    var browserOpened = false;
    await _startDialog(tester, backend,
        browser: () async => browserOpened = true);
    expect(find.text('Could not verify the local streaming service.'),
        findsOneWidget);
    expect(find.text('Open local pairing page'), findsNothing);

    backend.accountError = SunshinePairingError.unsupported;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open local pairing page'));
    await tester.pumpAndSettle();
    expect(browserOpened, isTrue);
  });
}
