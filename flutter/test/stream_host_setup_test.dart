import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/display4k_controls.dart';
import 'package:flutter_hbb/desktop/widgets/stream_host_setup.dart';
import 'package:flutter_test/flutter_test.dart';

HostSetupStatus status({
  bool installed = true,
  bool ready = true,
  String state = 'Running',
  String? address,
  String? id,
  bool installer = true,
  bool needsUpdate = false,
}) =>
    HostSetupStatus(
      installed: installed,
      installerAvailable: installer,
      sunshineReady: ready,
      tailnetState: state,
      address: address,
      pcId: id,
      needsUpdate: needsUpdate,
    );

void main() {
  test('sets up this PC before asking the user to connect a phone', () {
    expect(status(installed: false).step, HostSetupStep.install);
    expect(status(installed: false, installer: false).step,
        HostSetupStep.missingInstaller);
    expect(status(state: 'NeedsLogin').step, HostSetupStep.signIn);
    expect(status(state: 'NeedsMachineAuth').step, HostSetupStep.approval);
    expect(status(state: 'Starting').step, HostSetupStep.waiting);
    expect(status(state: 'Stopped').step, HostSetupStep.repair);
    expect(status(needsUpdate: true).step, HostSetupStep.update);
    expect(status(state: 'Unavailable').step, HostSetupStep.repair);
    expect(status(ready: false).step, HostSetupStep.repair);
  });

  testWidgets('an online PC offers its address and the pairing action',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StreamHostSetup(
          backend: HostSetupBackend(
            status: () async => status(address: '100.68.81.14', id: '123456'),
            install: () async {},
            signIn: () async {},
            pair: () async {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('100.68.81.14'), findsOneWidget);
    expect(find.text('123456'), findsOneWidget);
    expect(find.text('Enter pairing PIN'), findsOneWidget);
  });

  testWidgets('setup returns directly to account sign-in', (tester) async {
    var installed = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StreamHostSetup(
          backend: HostSetupBackend(
            status: () async =>
                status(installed: installed, state: 'NeedsLogin'),
            install: () async => installed = true,
            signIn: () async {},
            pair: () async {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set up streaming'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to Tailscale'), findsOneWidget);
  });

  testWidgets('virtual display starts as a timed test and needs confirmation',
      (tester) async {
    final commands = <DisplayAction>[];
    var trial = false;
    Future<DisplayState> act(DisplayAction a) async {
      commands.add(a);
      if (a == DisplayAction.trial) trial = true;
      if (a == DisplayAction.confirm) trial = false;
      return DisplayState(
          ready: true,
          trial: trial,
          active: trial || commands.contains(DisplayAction.confirm));
    }

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
      child: Display4KControls(run: act, translate: (key) => key),
    ))));
    await tester.tap(find.text('Virtual display and encoding'));
    await tester.pumpAndSettle();
    expect(commands, [DisplayAction.status]);
    await tester.ensureVisible(find.text('Test for 30 seconds'));
    await tester.tap(find.text('Test for 30 seconds'));
    await tester.pumpAndSettle();
    expect(commands.last, DisplayAction.trial);
    await tester.ensureVisible(find.text('Keep virtual display'));
    await tester.tap(find.text('Keep virtual display'));
    await tester.pumpAndSettle();
    expect(commands.last, DisplayAction.confirm);
    expect(find.text('Restore physical displays'), findsOneWidget);
    expect(find.text('Keep virtual display'), findsNothing);
  });

  testWidgets('a partial restore keeps retry available and protects the driver',
      (tester) async {
    final commands = <DisplayAction>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
      child: Display4KControls(
          run: (action) async {
            commands.add(action);
            return DisplayState(
                managed: true, pendingSnapshot: action != DisplayAction.on);
          },
          translate: (key) => key),
    ))));
    await tester.tap(find.text('Virtual display and encoding'));
    await tester.pumpAndSettle();
    expect(find.text('Remove managed virtual display'), findsNothing);
    expect(find.text('Use Intel Quick Sync'), findsNothing);
    await tester.tap(find.text('Restore physical displays'));
    await tester.pumpAndSettle();
    expect(commands.last, DisplayAction.on);
    expect(find.text('Remove managed virtual display'), findsOneWidget);
    expect(find.text('Install virtual display driver'), findsNothing);
  });

  test('iPad presets require both a current controller and validated modes',
      () {
    DisplayState read(String features) => DisplayState.fromReport(
        'mttController=True trial=False active=False managed=False\r\n'
        'physical\r\nsnapshot=False\r\n$features\r\n'
        '4K60 validated modes=1\r\niPad11 validated modes=1\r\n'
        'iPad43 unavailable: unsupported\r\n',
        pauseWallpaper: false);
    expect(read('').ipad11, isFalse);
    expect(read('').previousHost, isTrue);
    final previous = read('ipadProfiles=False installed=True foreign=False');
    expect(previous.previousController, isTrue);
    expect(previous.previousHost, isFalse);
    expect(previous.ipad11, isFalse);
    final current = read('ipadProfiles=True installed=True foreign=False');
    expect(current.ipad11, isTrue);
    expect(current.ipad43, isFalse);
    expect(current.ready, isTrue);
  });

  testWidgets('iPad uses a timed SDR test even after HDR was selected',
      (tester) async {
    final commands = <DisplayAction>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
      child: Display4KControls(
          run: (action) async {
            commands.add(action);
            return const DisplayState(ready: true, ipad11: true);
          },
          translate: (key) => key),
    ))));
    await tester.tap(find.text('Virtual display and encoding'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('HDR'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3840 × 2160 · 60 Hz'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('iPad 11').last);
    await tester.pumpAndSettle();
    expect(find.text('HDR'), findsNothing);
    await tester.ensureVisible(find.text('Test for 30 seconds'));
    await tester.tap(find.text('Test for 30 seconds'));
    await tester.pumpAndSettle();
    expect(commands.last, DisplayAction.trialipad);
  });

  testWidgets('an active foreign display blocks duplicate installation',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
      child: Display4KControls(
          run: (_) async => DisplayState.fromReport(
              'mttController=False trial=False active=False managed=False\n'
              'usbmmidd\nsnapshot=False\n'
              'ipadProfiles=True installed=False foreign=True\n',
              pauseWallpaper: false),
          translate: (key) => key),
    ))));
    await tester.tap(find.text('Virtual display and encoding'));
    await tester.pumpAndSettle();
    expect(find.text('Install virtual display driver'), findsNothing);
    expect(find.text('Test for 30 seconds'), findsNothing);
    expect(find.textContaining('Display preflight failed'), findsOneWidget);
  });
}
