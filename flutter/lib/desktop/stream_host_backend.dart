import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import 'windows_host_paths.dart';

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
  });

  final bool installed;
  final bool installerAvailable;
  final bool sunshineReady;
  final String tailnetState;
  final String? address;
  final String? pcId;
  final bool needsUpdate;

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
  });

  factory HostSetupBackend.windows(
          {required Future<String> Function() readId}) =>
      HostSetupBackend(
        status: () => _readStatus(readId),
        install: _install,
        signIn: _signIn,
        pair: _openPairing,
      );

  final Future<HostSetupStatus> Function() status;
  final Future<void> Function() install;
  final Future<void> Function() signIn;
  final Future<void> Function() pair;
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
    needsUpdate: installerAvailable &&
        sunshine is Map &&
        !sunshine.containsKey('nativePairingSupported'),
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
