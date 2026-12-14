import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import 'windows_host_paths.dart';

enum DisplayAction {
  status,
  install,
  enableQsv,
  undoQsv,
  remove,
  trial,
  trial120,
  trialhdr,
  trial120hdr,
  confirm,
  on,
  start,
  quit,
  pauseWallpaper,
  leaveWallpaper,
}

class DisplayState {
  const DisplayState(
      {this.ready = false,
      this.active = false,
      this.pendingSnapshot = false,
      this.managed = false,
      this.trial = false,
      this.running = false,
      this.pauseWallpaper = false,
      this.wide = false});
  final bool ready, active, trial, running, pauseWallpaper, wide;
  final bool pendingSnapshot, managed;
  bool get needsRestore => active || trial || pendingSnapshot;
}

enum HostSetupStep {
  install,
  missingInstaller,
  repair,
  update,
  missingRepair,
  signIn,
  approval,
  waiting,
  ready,
}

class HostSetupStatus {
  const HostSetupStatus({
    required this.installed,
    required this.installerAvailable,
    required this.sunshineReady,
    required this.tailnetState,
    this.address,
    this.pcId,
    this.needsUpdate = false,
    this.displayTools = false,
  });

  final bool installed;
  final bool installerAvailable;
  final bool sunshineReady;
  final String tailnetState;
  final String? address;
  final String? pcId;
  final bool needsUpdate;
  final bool displayTools;

  HostSetupStep get step {
    if (!installed) {
      return installerAvailable
          ? HostSetupStep.install
          : HostSetupStep.missingInstaller;
    }
    if (needsUpdate) return HostSetupStep.update;
    if (!sunshineReady ||
        tailnetState == 'Unavailable' ||
        tailnetState == 'Error' ||
        tailnetState == 'Stopped') {
      return installerAvailable
          ? HostSetupStep.repair
          : HostSetupStep.missingRepair;
    }
    return switch (tailnetState) {
      'NeedsLogin' => HostSetupStep.signIn,
      'NeedsMachineAuth' => HostSetupStep.approval,
      'Running' when address != null => HostSetupStep.ready,
      _ => HostSetupStep.waiting,
    };
  }
}

class HostSetupBackend {
  const HostSetupBackend({
    required this.status,
    required this.install,
    required this.signIn,
    required this.pair,
    this.display,
  });

  factory HostSetupBackend.windows(
          {required Future<String> Function() readId}) =>
      HostSetupBackend(
        status: () => _readStatus(readId),
        install: _install,
        signIn: _signIn,
        pair: _openPairing,
        display: _displayAction,
      );

  final Future<HostSetupStatus> Function() status;
  final Future<void> Function() install;
  final Future<void> Function() signIn;
  final Future<void> Function() pair;
  final Future<DisplayState> Function(DisplayAction action)? display;
}

String get _installer => p.join(p.dirname(Platform.resolvedExecutable),
    'matchdesk-host', 'MatchDesk-Host-x64-Setup.exe');

String? get _launcher {
  final hostDirectory = windowsHostDirectory();
  return hostDirectory == null ? null : p.join(hostDirectory, 'Open-Host.ps1');
}

String _quotePowerShell(String text) => "'${text.replaceAll("'", "''")}'";

Future<ProcessResult> _run(List<String> arguments) =>
    Process.run(windowsPowerShell(), [
      '-NoProfile',
      '-NonInteractive',
      '-WindowStyle',
      'Hidden',
      ...arguments,
    ]);

Future<ProcessResult> _runCommand(String command) {
  final bytes = [
    for (final unit in command.codeUnits) ...[unit & 0xff, unit >> 8],
  ];
  return _run(['-EncodedCommand', base64Encode(bytes)]);
}

Future<HostSetupStatus> _readStatus(Future<String> Function() readId) async {
  final installerAvailable = await File(_installer).exists();
  final script = _launcher;
  final installed = script != null && await File(script).exists();
  if (!installed) {
    return HostSetupStatus(
      installed: false,
      installerAvailable: installerAvailable,
      sunshineReady: false,
      tailnetState: 'Unavailable',
    );
  }

  final root = p.dirname(script);
  final displayTools =
      await File(p.join(root, 'Display4K', 'MatchDisplay.exe')).exists() &&
          await File(p.join(root, 'Enable-4KDisplay.ps1')).exists();
  final reply = await _run([
    '-ExecutionPolicy',
    'RemoteSigned',
    '-File',
    script,
    '-Diagnostics',
  ]).timeout(const Duration(seconds: 10));
  if (reply.exitCode != 0) throw StateError('Host diagnostics failed');
  final fields = jsonDecode(reply.stdout as String);
  if (fields is! Map<String, dynamic> || fields['schemaVersion'] != 1) {
    throw const FormatException('Invalid host diagnostics');
  }
  final tailnet = fields['tailnet'];
  final sunshine = fields['sunshine'];
  final address = tailnet is Map ? tailnet['ipv4'] : null;
  final pcId = address is String ? (await readId()).trim() : '';
  return HostSetupStatus(
    installed: true,
    installerAvailable: installerAvailable,
    sunshineReady:
        sunshine is Map && sunshine['localGameStreamResponds'] == true,
    tailnetState: tailnet is Map && tailnet['state'] is String
        ? tailnet['state'] as String
        : 'Unavailable',
    address: address is String && address.isNotEmpty ? address : null,
    pcId: pcId.isEmpty ? null : pcId,
    displayTools: displayTools,
    needsUpdate: installerAvailable &&
        (!displayTools ||
            (sunshine is Map &&
                !sunshine.containsKey('nativePairingSupported'))),
  );
}

Future<void> _install() async {
  final installer = _installer;
  if (!await File(installer).exists()) {
    throw StateError('Host setup is missing');
  }
  final result = await _runCommand(
    '\$ErrorActionPreference = "Stop"; '
    'exit (Start-Process -FilePath ${_quotePowerShell(installer)} '
    "-ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/RESTARTEXITCODE=3010','/StreamingOnly=1' "
    '-WindowStyle Hidden '
    '-Verb RunAs -Wait -PassThru).ExitCode',
  );
  if (result.exitCode != 0 && result.exitCode != 3010) {
    throw StateError('Host setup failed');
  }
}

Future<void> _signIn() async {
  final script = _launcher;
  if (script == null || !await File(script).exists()) {
    throw StateError('Host launcher is missing');
  }
  final result = await _runCommand(
    '\$ErrorActionPreference = "Stop"; '
    'Start-Process -FilePath ${_quotePowerShell(windowsPowerShell())} -Verb RunAs '
    '-WindowStyle Hidden '
    '-ArgumentList ${_quotePowerShell('-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "$script" -TailnetLogin')}',
  );
  if (result.exitCode != 0) throw StateError('Could not open host sign-in');
}

Future<void> _openPairing() async {
  if (!await launchUrl(Uri.https('localhost:47990', '/pin'),
      mode: LaunchMode.externalApplication)) {
    throw StateError('Could not open Sunshine pairing');
  }
}

Future<DisplayState> _displayAction(DisplayAction action) async {
  final root = windowsHostDirectory();
  if (root == null) throw StateError('Windows host is unavailable');
  final exe = p.join(root, 'Display4K', 'MatchDisplay.exe');
  final config = p.join(root, 'Enable-4KDisplay.ps1');
  final local = Platform.environment['LOCALAPPDATA'];
  if (local == null || !p.windows.isAbsolute(local)) {
    throw StateError('No user profile');
  }
  final flag = File(p.join(local, 'MatchDisplay', 'pause-wallpaper.flag'));
  Future<ProcessResult> execute(String cmd) =>
      Process.run(exe, [cmd], workingDirectory: root, stdoutEncoding: utf8)
          .timeout(const Duration(seconds: 20));
  Future<DisplayState> read({bool probe = false}) async {
    final report = await execute(probe ? 'check' : 'status');
    if (report.exitCode != 0 && probe) return read();
    final text = report.stdout as String;
    if (report.exitCode != 0 || !text.startsWith('mttController=')) {
      throw StateError('Could not read the current display layout');
    }
    return DisplayState(
      ready: text.contains('4K60 validated'),
      wide: text.contains('1600p120 validated'),
      active: text.contains('active=True'),
      pendingSnapshot: text.contains('snapshot=True'),
      managed: text.contains('managed=True'),
      running: text.contains('mttController=True'),
      trial: text.contains('trial=True'),
      pauseWallpaper: await flag.exists(),
    );
  }

  final args = switch (action) {
    DisplayAction.install => '-InstallDisplay -QuickSync Skip',
    DisplayAction.enableQsv => '-QuickSync Enable',
    DisplayAction.undoQsv => '-UndoQuickSync',
    DisplayAction.remove => '-RemoveDisplay',
    _ => null,
  };
  if (args != null) {
    final prior = await read();
    if (prior.needsRestore) throw StateError('Restore displays first');
    if (action == DisplayAction.remove && (prior.running || !prior.managed)) {
      throw StateError('Stop the managed controller first');
    }
    final result = await _runCommand(
      '\$ErrorActionPreference = "Stop"; '
      'exit (Start-Process -FilePath ${_quotePowerShell(windowsPowerShell())} '
      '-ArgumentList ${_quotePowerShell('-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "$config" $args')} '
      '-Verb RunAs -WindowStyle Hidden -Wait -PassThru).ExitCode',
    );
    if (result.exitCode != 0) throw StateError('Host configuration failed');
  } else if (action == DisplayAction.pauseWallpaper) {
    await flag.create(recursive: true);
  } else if (action == DisplayAction.leaveWallpaper) {
    if (await flag.exists()) await flag.delete();
  } else if (action != DisplayAction.status) {
    if (action == DisplayAction.start) {
      await Process.start(exe, ['start'],
          workingDirectory: root, mode: ProcessStartMode.detached);
    } else if ((await execute(action.name)).exitCode != 0) {
      throw StateError('Controller rejected display command');
    }
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final state = await read();
      if (switch (action) {
        DisplayAction.confirm => state.active && !state.trial,
        DisplayAction.on => !state.needsRestore,
        DisplayAction.quit => !state.running && !state.needsRestore,
        DisplayAction.start => state.running,
        _ => state.trial && state.active && state.pendingSnapshot,
      }) return read(probe: true);
    }
    throw StateError('Display change was not confirmed');
  }
  return read(probe: true);
}
