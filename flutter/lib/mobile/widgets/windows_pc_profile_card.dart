import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common/formatter/id_formatter.dart';
import '../../common/matchdesk_device.dart';
import '../../common/matchdesk_device_selection.dart';
import '../../common/matchdesk_stream_profile.dart';
import '../../common/matchdesk_native_labels.dart';
import '../../common/matchdesk_streaming.dart';
import '../../common/matchdesk_tokens.dart';
import 'device_workspace/device_header.dart';
import 'device_workspace/mode_action_bar.dart';
import 'device_workspace/status_chip.dart';
import 'device_workspace/stream_preset_bar.dart';
import 'matchdesk_stream_profile_dialog.dart';

const _moonlightChannel = MethodChannel('rustdesk/moonlight');
final _peerIdPattern = RegExp(r'^[A-Za-z0-9_-]+(?:[/\\]r)?$');
final _sunshineAddressPattern = RegExp(r'^[A-Za-z0-9.:\[\]-]+$');
final _ipv4Pattern =
    RegExp(r'^100\.(0|[1-9]\d{0,2})\.(0|[1-9]\d{0,2})\.(0|[1-9]\d{0,2})$');

// Hostnames need an explicit RustDesk direct-access port.
final _bracketedEndpointPattern = RegExp(r'^\[([^\]]+)\](?::(\d{1,5}))?$');
final _ipv4OrDomainEndpointPattern = RegExp(r'^([^:]+)(?::(\d{1,5}))?$');
final _domainPattern = RegExp(
    r'^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z-]{0,61}[a-z]$',
    caseSensitive: false);

bool _isSunshineAddress(String address) {
  if (address.length > 255 ||
      address.startsWith('-') ||
      !_sunshineAddressPattern.hasMatch(address)) {
    return false;
  }
  if (!MatchDeskStreaming.supportsEmbeddedTailnet) return true;

  // Embedded Moonlight accepts IPs, single-label names and .local names.
  final bracketed = _bracketedEndpointPattern.firstMatch(address);
  final hostAndPort = _ipv4OrDomainEndpointPattern.firstMatch(address);
  final host = bracketed?[1] ?? hostAndPort?[1] ?? address;
  final port = bracketed?[2] ?? hostAndPort?[2];
  if (port != null) {
    final value = int.parse(port);
    if (value == 0 || value > 65535) return false;
  }
  if (bracketed != null || hostAndPort == null) {
    return InternetAddress.tryParse(host)?.type == InternetAddressType.IPv6;
  }
  final name = host.endsWith('.') ? host.substring(0, host.length - 1) : host;
  if (InternetAddress.tryParse(name)?.type == InternetAddressType.IPv4) {
    return true;
  }
  if (name.contains('.') && !name.toLowerCase().endsWith('.local')) {
    return false;
  }
  return name.split('.').every((label) =>
      label.isNotEmpty &&
      label.length <= 63 &&
      !label.startsWith('-') &&
      !label.endsWith('-') &&
      !label.contains('[') &&
      !label.contains(']'));
}

bool _isDirectAccessEndpoint(String endpoint) {
  final bracketed = _bracketedEndpointPattern.firstMatch(endpoint);
  final hostAndPort = _ipv4OrDomainEndpointPattern.firstMatch(endpoint);
  final port = bracketed?[2] ?? hostAndPort?[2];
  if (port != null) {
    final value = int.parse(port);
    if (value == 0 || value > 65535) return false;
  }

  final host = bracketed?[1] ?? hostAndPort?[1] ?? endpoint;
  final ip = InternetAddress.tryParse(host);
  if (ip?.type == InternetAddressType.IPv6) {
    return !host.contains('%');
  }
  if (bracketed != null) return false;
  return ip?.type == InternetAddressType.IPv4 ||
      (port != null && _domainPattern.hasMatch(host));
}

bool _isTailnetAddress(String address) {
  final match = _ipv4Pattern.firstMatch(address);
  if (match == null) return false;
  final secondOctet = int.parse(match[1]!);
  return secondOctet >= 64 &&
      secondOctet <= 127 &&
      int.parse(match[2]!) <= 255 &&
      int.parse(match[3]!) <= 255;
}

enum _DeviceMenuAction { add, edit, pair, terminal, remove }

class WindowsPcProfileCard extends StatefulWidget {
  const WindowsPcProfileCard({
    super.key,
    required this.initialProfile,
    required this.saveProfile,
    required this.connectDesktop,
    this.connectFiles,
    this.readRustDeskIdentity,
    this.connectTerminal,
    this.buildWakeAction,
    this.streamingAvailable = true,
    this.framed = true,
    this.peerSummary,
    this.registerForSelection = false,
    required this.translate,
  });

  final String initialProfile;
  final Future<void> Function(String) saveProfile;
  final ValueChanged<String> connectDesktop;
  final ValueChanged<String>? connectFiles;
  final Future<String> Function(String peerId)? readRustDeskIdentity;
  final ValueChanged<String>? connectTerminal;
  final Widget Function(String peerId, bool useEmbeddedTailnet)?
      buildWakeAction;
  final String Function(String) translate;
  final bool streamingAvailable;
  final bool framed;
  final MatchDeskPeerSummary? peerSummary;
  final bool registerForSelection;

  static const profileOptionKey = 'matchdesk-device-workspace';
  static const legacyProfileOptionKey = 'ipad-windows-pc-profile';

  static Future<bool> isAvailable() => MatchDeskStreaming.isAvailable();

  @override
  State<WindowsPcProfileCard> createState() => _WindowsPcProfileCardState();
}

class _WindowsPcProfileCardState extends State<WindowsPcProfileCard> {
  late MatchDeskWorkspace _workspace;
  MatchDeskDevice? _transient;
  MatchDeskDevice? get _profile => _transient ?? _workspace.selected;
  MatchDeskPeerSummary? _selectedPeer;
  Future<void> _saveQueue = Future<void>.value();
  ({String route, MatchDeskFileHandoff handoff})? _pendingResume;

  String _streamRoute(MatchDeskDevice profile) => jsonEncode([
        profile.peerId,
        profile.useTailnet,
        profile.streamHost,
        profile.streamProfile.toJson(),
      ]);
  bool _busy = false;
  bool _embeddedAndroidPlayer = false;
  String? _actionError;
  bool? _tailnetAvailable;
  bool _tailnetBusy = false;
  String? _tailnetState;
  String? _tailnetError;

  bool get _androidHandoff =>
      MatchDeskStreaming.isAndroid && !_embeddedAndroidPlayer;

  @override
  void initState() {
    super.initState();
    _workspace = MatchDeskWorkspace.decode(widget.initialProfile);
    if (widget.registerForSelection) _attachSelection();
    if (widget.streamingAvailable &&
        MatchDeskStreaming.supportsEmbeddedTailnet) {
      _checkTailnetAvailability();
    }
    if (widget.streamingAvailable && MatchDeskStreaming.isAndroid) {
      _checkAndroidPlayer();
    }
  }

  @override
  void didUpdateWidget(covariant WindowsPcProfileCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.registerForSelection == oldWidget.registerForSelection) return;
    if (widget.registerForSelection) {
      _attachSelection();
    } else {
      _detachSelection();
      _selectedPeer = null;
      _transient = null;
    }
  }

  @override
  void dispose() {
    if (widget.registerForSelection) _detachSelection();
    super.dispose();
  }

  void _attachSelection() {
    MatchDeskDeviceSelection.attach(canStream: _canStream);
    MatchDeskDeviceSelection.selected.addListener(_onPeerSelected);
    MatchDeskDeviceSelection.intent.addListener(_onModeIntent);
    _onPeerSelected();
    _onModeIntent();
  }

  void _detachSelection() {
    MatchDeskDeviceSelection.selected.removeListener(_onPeerSelected);
    MatchDeskDeviceSelection.intent.removeListener(_onModeIntent);
    MatchDeskDeviceSelection.detach(canStream: _canStream);
  }

  bool _canStream(String id) {
    final device = _workspace.devices[id];
    return widget.streamingAvailable &&
        !_busy &&
        device != null &&
        _streamDisabledReason(device) == null;
  }

  void _onModeIntent() {
    final intent = MatchDeskDeviceSelection.intent.value;
    if (intent == null) return;
    final canStream = intent.mode == MdMode.stream && _canStream(intent.id);
    if (!canStream &&
        intent.mode == MdMode.stream &&
        MatchDeskDeviceSelection.canStream(intent.id)) {
      return;
    }
    MatchDeskDeviceSelection.intent.value = null;
    if (!canStream) return;

    final binding = WidgetsBinding.instance;
    binding
        .addPostFrameCallback((_) => unawaited(_launchStreamIntent(intent.id)));
    binding.ensureVisualUpdate();
  }

  Future<void> _launchStreamIntent(String id) async {
    if (!mounted || !widget.registerForSelection || !_canStream(id)) return;
    await _selectDevice(id);
    if (!mounted || !widget.registerForSelection || !_canStream(id)) return;
    final device = _workspace.devices[id];
    if (device != null) {
      await _runMode(device, MdMode.stream);
    }
  }

  Future<void> _onPeerSelected() async {
    final peer = MatchDeskDeviceSelection.selected.value;
    if (peer == null) {
      if (_selectedPeer != null) {
        setState(() {
          _selectedPeer = null;
          _transient = null;
        });
      }
      return;
    }
    final existing = _workspace.devices.containsKey(peer.id);
    setState(() {
      _selectedPeer = peer;
      _transient = existing
          ? null
          : MatchDeskDevice(peer.id, '',
              alias: peer.title, platform: peer.platform);
    });
    if (!existing) return;

    await _save((workspace) =>
        widget.registerForSelection && workspace.selectedId != peer.id
            ? workspace.select(peer.id)
            : workspace);
    if (!mounted ||
        !widget.registerForSelection ||
        MatchDeskDeviceSelection.selected.value != peer ||
        _profile?.peerId != peer.id) {
      return;
    }
    if (_profile?.useTailnet == true && _tailnetAvailable == true) {
      await _updateTailnet();
    }
  }

  Future<void> _checkAndroidPlayer() async {
    try {
      if (await MatchDeskStreaming.hasEmbeddedAndroidPlayer() && mounted) {
        setState(() => _embeddedAndroidPlayer = true);
      }
    } on PlatformException catch (error) {
      _showStreamingError(error);
    }
  }

  Future<void> _save(MatchDeskWorkspace Function(MatchDeskWorkspace) update,
      {MatchDeskDevice? transient}) {
    _saveQueue = _saveQueue.then((_) async {
      if (!mounted) return;
      final next = update(_workspace);
      if (identical(next, _workspace)) return;
      setState(() {
        _actionError = null;
        _busy = true;
      });
      try {
        await widget.saveProfile(next.encode());
        if (mounted) {
          setState(() {
            _workspace = next;
            // A save can finish after the user has picked another peer.
            if (transient != null && _transient?.peerId == transient.peerId) {
              _transient = null;
            }
          });
        }
      } catch (_) {
        if (mounted) {
          _showError(widget
              .translate('Could not save the remote computer. Try again.'));
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    });
    return _saveQueue;
  }

  Future<void> _selectDevice(String id) async {
    if (_transient != null) setState(() => _transient = null);
    if (id == _workspace.selectedId) return;
    await _save((workspace) => workspace.select(id));
    if (mounted && _profile?.useTailnet == true && _tailnetAvailable == true) {
      await _updateTailnet();
    }
  }

  Future<void> _removeDevice(MatchDeskDevice device) async {
    final tr = widget.translate;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Remove')),
        content: Text(formatID(device.peerId)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Remove')),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _save((workspace) => workspace.remove(device.peerId));
    if (mounted && _profile?.useTailnet == true && _tailnetAvailable == true) {
      await _updateTailnet();
    }
  }

  Future<void> _checkTailnetAvailability() async {
    bool available;
    try {
      available =
          await _moonlightChannel.invokeMethod<bool>('tailnetAvailable') ==
              true;
    } on MissingPluginException {
      available = false;
    } on PlatformException {
      available = false;
    }
    if (!mounted) return;
    setState(() => _tailnetAvailable = available);
    if (available && _profile?.useTailnet == true) await _updateTailnet();
  }

  Future<void> _updateTailnet({bool login = false}) async {
    if (_tailnetBusy) return;
    setState(() {
      _tailnetBusy = true;
      _tailnetError = null;
    });
    try {
      final status = await _moonlightChannel.invokeMapMethod<String, String>(
          login ? 'tailnetLogin' : 'tailnetStatus');
      if (!mounted) return;
      setState(() {
        _tailnetState = status?['state'];
        _tailnetError = status?['error'];
      });
    } on MissingPluginException {
      if (mounted) setState(() => _tailnetAvailable = false);
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _tailnetError = error.message ??
          widget.translate('Could not check Tailscale. Try again.'));
    } finally {
      if (mounted) setState(() => _tailnetBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Set<String>>(
        valueListenable: MatchDeskDeviceSelection.ipDesktops,
        builder: (context, _, __) => _buildWorkspace(context),
      );

  Widget _buildWorkspace(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final profile = _profile;
    final content = Padding(
      padding: const EdgeInsets.all(MdSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (profile == null) _emptyState() else ..._deviceContent(profile),
          if (_actionError case final error?)
            Padding(
              padding: const EdgeInsets.only(top: MdSpace.sm),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style:
                      theme.textTheme.bodySmall?.copyWith(color: colors.error),
                ),
              ),
            ),
        ],
      ),
    );
    if (!widget.framed) return content;
    return Card(
      margin: const EdgeInsets.only(bottom: MdSpace.lg),
      elevation: 0,
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MdRadius.lg),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: content,
    );
  }

  Widget _emptyState() {
    final theme = Theme.of(context);
    final tr = widget.translate;
    return Column(
      children: [
        Icon(Icons.devices_other,
            size: 40, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(height: MdSpace.sm),
        Text(tr('No devices yet'),
            textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
        if (widget.registerForSelection)
          Text(tr('Pick a device from the list'),
              textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
        const SizedBox(height: MdSpace.md),
        FilledButton.icon(
          onPressed: _busy ? null : () => _editProfile(),
          icon: const Icon(Icons.add),
          label: Text(tr('Add device')),
        ),
      ],
    );
  }

  List<Widget> _deviceContent(MatchDeskDevice profile) {
    final tr = widget.translate;
    final theme = Theme.of(context);
    final selectedPeer = widget.registerForSelection ? _selectedPeer : null;
    final peer = selectedPeer ?? widget.peerSummary;
    final summary = peer?.id == profile.peerId ? peer : null;
    final direct = MatchDeskDeviceSelection.directStatus(profile.peerId);
    final offline = direct == null && summary?.online == false;
    final platform =
        profile.platform.isEmpty ? summary?.platform ?? '' : profile.platform;
    final useEmbeddedTailnet =
        profile.useTailnet && MatchDeskStreaming.supportsEmbeddedTailnet;
    final tailnetBlocked = useEmbeddedTailnet && !_isEmbeddedTailnetReady;
    final streamMissing = profile.streamHost.isEmpty;
    final streamDisabledReason = _streamDisabledReason(profile);
    final preferred = profile.preferredMode(
        streamingAvailable:
            widget.streamingAvailable && streamDisabledReason == null);
    final wake =
        widget.buildWakeAction?.call(profile.peerId, useEmbeddedTailnet);
    final pendingResume = _pendingResume;
    return [
      if (widget.streamingAvailable &&
          pendingResume?.route == _streamRoute(profile)) ...[
        _resumeBanner(profile, pendingResume!.handoff, streamDisabledReason),
        const SizedBox(height: MdSpace.md),
      ],
      DeviceHeader(
        title: profile.title(formatID),
        subtitle: [
          platform,
          if (profile.alias.isNotEmpty) formatID(profile.peerId),
        ].where((value) => value.isNotEmpty).join(' · '),
        platformIcon: mdPlatformIcon(platform),
        chips: [
          if (direct != null)
            StatusChip(
              label: tr(direct),
              tone: direct == 'Connected' ? StatusTone.success : StatusTone.info,
            )
          else if (summary case final peer?)
            StatusChip(
              label: tr(peer.online ? 'Online' : 'Offline'),
              tone: peer.online ? StatusTone.success : StatusTone.neutral,
            ),
          if (widget.streamingAvailable && streamMissing)
            StatusChip(
                label: tr('Stream not set up'), tone: StatusTone.warning),
          if (profile.streamProfile.requirePrivacy)
            StatusChip(
              label: tr('Privacy required'),
              tone: StatusTone.info,
              icon: Icons.lock_outline,
            ),
        ],
        trailing: [
          if (widget.streamingAvailable &&
              MatchDeskStreaming.supportsStreamProfileEditor)
            IconButton(
              tooltip: tr('Streaming settings'),
              icon: const Icon(Icons.tune),
              onPressed: _busy ? null : () => _editStreaming(profile),
            ),
          _moreActions(profile),
        ],
      ),
      if (!widget.registerForSelection && _workspace.devices.length > 1)
        DropdownButton<String>(
          key: const Key('matchdesk-selected-device'),
          value: profile.peerId,
          isExpanded: true,
          items: [
            for (final device in _workspace.devices.values)
              DropdownMenuItem(
                key: ValueKey('matchdesk-device-${device.peerId}'),
                value: device.peerId,
                child: Text(device.title(formatID),
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: _busy
              ? null
              : (id) {
                  if (id != null) _selectDevice(id);
                },
        ),
      const SizedBox(height: MdSpace.lg),
      ModeActionBar(
        preferred: preferred == MdMode.files && widget.connectFiles == null
            ? MdMode.desktop
            : preferred,
        actions: [
          ModeAction(
            mode: MdMode.desktop,
            title: tr('Remote desktop'),
            subtitle: tr('Full control and clipboard'),
            onPressed: _busy ? null : () => _runMode(profile, MdMode.desktop),
          ),
          if (widget.streamingAvailable)
            ModeAction(
              mode: MdMode.stream,
              title: tr('Stream'),
              subtitle: _streamSubtitle(profile.streamProfile),
              disabledReason: streamDisabledReason,
              onPressed: _busy || streamDisabledReason != null
                  ? null
                  : () => _runMode(profile, MdMode.stream),
            ),
          if (widget.connectFiles != null)
            ModeAction(
              mode: MdMode.files,
              title: tr('Files'),
              subtitle: tr('Send and receive'),
              onPressed: _busy ? null : () => _runMode(profile, MdMode.files),
            ),
        ],
      ),
      if (widget.streamingAvailable && !streamMissing) ...[
        const SizedBox(height: MdSpace.sm),
        StreamPresetBar(
          preset: profile.streamProfile.preset,
          onSelected: (preset) => _applyStreamPreset(profile.peerId, preset),
          translate: tr,
          enabled: !_busy,
        ),
      ],
      if (widget.streamingAvailable && streamMissing)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: _busy ? null : () => _editProfile(profile),
            icon: const Icon(Icons.add_link),
            label: Text(tr('Set up streaming')),
          ),
        ),
      if (offline && wake != null)
        Padding(
          padding: const EdgeInsets.only(top: MdSpace.sm),
          child: Wrap(
            spacing: MdSpace.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusChip(
                  label: tr('Device is offline'), tone: StatusTone.neutral),
              wake,
            ],
          ),
        ),
      if (widget.streamingAvailable && useEmbeddedTailnet) ...[
        const SizedBox(height: MdSpace.sm),
        ..._tailnetControls(showStatus: !tailnetBlocked || streamMissing),
      ],
      if (widget.streamingAvailable && _androidHandoff && !streamMissing)
        Padding(
          padding: const EdgeInsets.only(top: MdSpace.sm),
          child: Text(
            tr('Paste the copied host address in Moonlight.'),
            style: theme.textTheme.bodySmall,
          ),
        ),
      const SizedBox(height: MdSpace.sm),
      KeyedSubtree(
        key: ValueKey(profile.peerId),
        child: ExpansionTile(
          key: const Key('md-device-details'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: MdSpace.sm),
          title: Text(tr('Device details')),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _deviceEndpoints(profile),
            if (!offline && wake != null) wake,
          ],
        ),
      ),
    ];
  }

  Widget _moreActions(MatchDeskDevice profile) {
    final tr = widget.translate;
    return PopupMenuButton<Object>(
      enabled: !_busy,
      tooltip: tr('More actions'),
      icon: const Icon(Icons.more_horiz),
      onSelected: (action) {
        if (action is MatchDeskDevice) {
          MatchDeskDeviceSelection.selected.value = null;
          _selectDevice(action.peerId);
          return;
        }
        switch (action as _DeviceMenuAction) {
          case _DeviceMenuAction.add:
            _editProfile();
          case _DeviceMenuAction.edit:
            _editProfile(profile);
          case _DeviceMenuAction.pair:
            _pairGame(profile);
          case _DeviceMenuAction.terminal:
            widget.connectTerminal?.call(profile.peerId);
          case _DeviceMenuAction.remove:
            _removeDevice(profile);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
            value: _DeviceMenuAction.add, child: Text(tr('Add device'))),
        PopupMenuItem(
            value: _DeviceMenuAction.edit, child: Text(tr('Edit device'))),
        if (widget.streamingAvailable &&
            MatchDeskStreaming.canPairHost &&
            profile.streamHost.isNotEmpty)
          PopupMenuItem(
            value: _DeviceMenuAction.pair,
            child: Text(tr('Pair streaming')),
          ),
        if (widget.connectTerminal != null)
          PopupMenuItem(
            value: _DeviceMenuAction.terminal,
            child: Text("${tr('Terminal')} (beta)"),
          ),
        if (widget.registerForSelection &&
            _workspace.devices.values
                .any((device) => device.peerId != profile.peerId)) ...[
          const PopupMenuDivider(),
          for (final device in _workspace.devices.values)
            if (device.peerId != profile.peerId)
              PopupMenuItem(
                value: device,
                child: Text(device.title(formatID)),
              ),
        ],
        if (_workspace.devices.containsKey(profile.peerId)) ...[
          const PopupMenuDivider(),
          PopupMenuItem(
            value: _DeviceMenuAction.remove,
            child: Text(
              tr('Remove device'),
              style: TextStyle(color: MdModeColors.from(context).danger),
            ),
          ),
        ],
      ],
    );
  }

  Widget _resumeBanner(MatchDeskDevice profile, MatchDeskFileHandoff handoff,
      String? disabledReason) {
    final label = widget.translate('Resume stream');
    final modes = MdModeColors.from(context);
    return DecoratedBox(
      key: const Key('md-resume-banner'),
      decoration: BoxDecoration(
        color: modes.streamContainer,
        borderRadius: BorderRadius.circular(MdRadius.md),
      ),
      child: Padding(
        padding: const EdgeInsets.all(MdSpace.sm),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: MdSpace.sm,
          runSpacing: MdSpace.xs,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.play_circle_outline, color: modes.onStreamContainer),
                const SizedBox(width: MdSpace.sm),
                Flexible(
                  child: ExcludeSemantics(
                    child: Text(label,
                        style: TextStyle(color: modes.onStreamContainer)),
                  ),
                ),
              ],
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: modes.stream,
                foregroundColor: modes.onStream,
              ),
              onPressed: _busy || disabledReason != null
                  ? null
                  : () => _runMode(profile, MdMode.stream, resume: handoff),
              child: Text(label),
            ),
          ],
        ),
      ),
    );
  }

  Widget _deviceEndpoints(MatchDeskDevice profile) {
    final tr = widget.translate;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(MdRadius.md),
      ),
      child: Padding(
        padding: const EdgeInsets.all(MdSpace.lg),
        child: LayoutBuilder(builder: (context, constraints) {
          final remote = _endpoint(
            tr(_isDirectAccessEndpoint(profile.peerId)
                ? 'Direct IP Access'
                : 'Remote ID'),
            formatID(profile.peerId),
          );
          if (profile.streamHost.isEmpty) return remote;
          final streaming = _endpoint(
            tr(profile.useTailnet
                ? 'Tailscale IPv4 address'
                : 'Stream address'),
            profile.streamHost,
          );
          if (constraints.maxWidth >=
              27 * MediaQuery.textScalerOf(context).scale(16)) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: remote),
                const SizedBox(width: MdSpace.lg),
                Expanded(child: streaming),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [remote, const SizedBox(height: MdSpace.sm), streaming],
          );
        }),
      ),
    );
  }

  // Native stream launch can start a stopped Tailnet node.
  bool get _isEmbeddedTailnetReady =>
      _tailnetAvailable == true &&
      !_tailnetBusy &&
      _tailnetState != 'Unavailable' &&
      _tailnetState != 'NeedsLogin' &&
      _tailnetState != 'NeedsMachineAuth';

  String? _streamDisabledReason(MatchDeskDevice profile) {
    final host = profile.streamHost.trim();
    final tr = widget.translate;
    if (host.isEmpty) return tr('Stream not set up');
    if (profile.useTailnet && MatchDeskStreaming.supportsEmbeddedTailnet) {
      if (!_isEmbeddedTailnetReady) return _tailnetStatusMessage();
      if (!_isTailnetAddress(host)) {
        return tr('Enter the Tailscale IPv4 address.');
      }
    } else if (!_isSunshineAddress(host)) {
      return tr('Enter a Sunshine IP address or hostname.');
    }
    return null;
  }

  String _streamSubtitle(MatchDeskStreamProfile profile) {
    final tr = widget.translate;
    final summary = profile.summary(
      translate: tr,
      embedded: MatchDeskStreaming.supportsEmbeddedTailnet,
      externalQt: MatchDeskStreaming.canPairHost &&
          !MatchDeskStreaming.hasBundledWindowsPlayer,
    );
    return switch (profile.preset) {
      MatchDeskStreamPreset.office => "${tr('Office preset')} · $summary",
      MatchDeskStreamPreset.game => "${tr('Game preset')} · $summary",
      MatchDeskStreamPreset.ultra ||
      MatchDeskStreamPreset.wide ||
      MatchDeskStreamPreset.custom =>
        summary.isEmpty ? tr('Low latency and gamepad') : summary,
    };
  }

  Future<void> _applyStreamPreset(String id, MatchDeskStreamPreset preset) {
    final settings = switch (preset) {
      MatchDeskStreamPreset.office => MatchDeskStreamProfile.office,
      MatchDeskStreamPreset.game => MatchDeskStreamProfile.game,
      MatchDeskStreamPreset.ultra => MatchDeskStreamProfile.ultra,
      MatchDeskStreamPreset.wide => MatchDeskStreamProfile.wide,
      MatchDeskStreamPreset.custom => null,
    };
    if (settings == null) return Future<void>.value();
    return _saveDeviceChange(
      id,
      (current) => current.copyWith(
        streamProfile: current.streamProfile.withPreset(settings),
      ),
    );
  }

  Future<void> _saveDeviceChange(
    String id,
    MatchDeskDevice Function(MatchDeskDevice) update, {
    MatchDeskDevice? transient,
  }) {
    return _save((workspace) {
      final stored = workspace.devices[id];
      final current = stored ?? transient;
      return current == null
          ? workspace
          : workspace.upsert(update(current), select: stored == null);
    }, transient: transient);
  }

  Future<void> _runMode(MatchDeskDevice profile, MdMode mode,
      {MatchDeskFileHandoff? resume}) async {
    if (_busy) return;
    await _saveDeviceChange(
      profile.peerId,
      (current) => current.copyWith(lastMode: mode),
      transient: identical(_transient, profile) ? profile : null,
    );
    if (!mounted) return;
    switch (mode) {
      case MdMode.desktop:
        widget.connectDesktop(profile.peerId);
      case MdMode.stream:
        await _openGame(_workspace.devices[profile.peerId] ?? profile,
            resume: resume);
      case MdMode.files:
        widget.connectFiles?.call(profile.peerId);
    }
  }

  Widget _endpoint(String label, String value) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            )),
        const SizedBox(height: 4),
        Text(value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            )),
      ],
    );
  }

  String _tailnetStatusMessage() {
    final tr = widget.translate;
    if (_tailnetAvailable == false) {
      return tr(
          'Tailscale is unavailable in this build. Edit the Windows PC to use its LAN address.');
    }
    if (_tailnetBusy || _tailnetAvailable == null) {
      return tr('Checking Tailscale…');
    }
    return _tailnetError ??
        switch (_tailnetState) {
          'Running' => tr('Tailscale is connected.'),
          'Starting' => tr('Tailscale is starting.'),
          'NeedsMachineAuth' =>
            tr('Approve this iPad in the Tailscale admin console.'),
          'NeedsLogin' => tr('Sign in to connect this iPad to Tailscale.'),
          _ => tr('Tailscale is disconnected.'),
        };
  }

  List<Widget> _tailnetControls({required bool showStatus}) {
    final tr = widget.translate;
    return [
      if (showStatus)
        Semantics(liveRegion: true, child: Text(_tailnetStatusMessage())),
      if (_tailnetAvailable == true)
        Wrap(
          spacing: 8,
          children: [
            if (_tailnetState != 'Running' &&
                _tailnetState != 'NeedsMachineAuth')
              TextButton(
                onPressed: _busy || _tailnetBusy
                    ? null
                    : () => _updateTailnet(login: true),
                child: Text(tr('Sign in to Tailscale')),
              ),
            TextButton(
              onPressed: _busy || _tailnetBusy ? null : _updateTailnet,
              child: Text(tr('Refresh')),
            ),
          ],
        ),
    ];
  }

  Future<void> _editProfile([MatchDeskDevice? current]) async {
    final transient = _transient;
    if (_actionError != null) setState(() => _actionError = null);
    final tr = widget.translate;
    final formKey = GlobalKey<FormState>();
    var alias = current?.alias ?? '';
    var peerId = current?.peerId ?? '';
    var host = current?.host ?? '';
    var tailnetHost = current?.tailnetHost ?? '';
    var tailnetDraft = tailnetHost;
    var useTailnet = current?.useTailnet ?? false;
    final showTailnetSwitch =
        _tailnetAvailable == true || _embeddedAndroidPlayer || useTailnet;
    final profile = await showDialog<MatchDeskDevice>(
      context: context,
      builder: (dialogContext) {
        void save() {
          final form = formKey.currentState;
          if (form == null || !form.validate()) return;
          form.save();
          Navigator.of(dialogContext).pop(MatchDeskDevice(
            peerId,
            host,
            alias: alias,
            platform: current?.platform ?? '',
            tailnetHost: tailnetHost,
            useTailnet: useTailnet,
            streamProfile: peerId == current?.peerId
                ? current?.streamProfile ?? const MatchDeskStreamProfile()
                : MatchDeskStreamProfile(
                    requirePrivacy:
                        current?.streamProfile.requirePrivacy ?? false,
                  ),
            fileTargetConfirmation: current != null &&
                    peerId == current.peerId &&
                    host == current.host &&
                    tailnetHost == current.tailnetHost &&
                    useTailnet == current.useTailnet
                ? current.fileTargetConfirmation
                : null,
            lastMode: current?.lastMode,
          ));
        }

        return AlertDialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(tr(current == null ? 'Add device' : 'Edit device')),
          scrollable: true,
          content: StatefulBuilder(
            builder: (context, setDialogState) => Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    initialValue: alias,
                    decoration: InputDecoration(labelText: tr('Device name')),
                    maxLength: 40,
                    textInputAction: TextInputAction.next,
                    onSaved: (value) => alias = value?.trim() ?? '',
                  ),
                  const SizedBox(height: MdSpace.sm),
                  TextFormField(
                    initialValue: formatID(peerId),
                    decoration: InputDecoration(
                      labelText: tr('Remote ID or direct address'),
                      hintText: '192.168.1.20:21118',
                    ),
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      final id = trimID(value ?? '');
                      if (!_peerIdPattern.hasMatch(id) &&
                          !_isDirectAccessEndpoint(id)) {
                        return tr('Enter a RustDesk ID or a direct address.');
                      }
                      return id != current?.peerId &&
                              _workspace.devices.containsKey(id)
                          ? tr('ID already exists')
                          : null;
                    },
                    onSaved: (value) => peerId = trimID(value ?? ''),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    initialValue: host,
                    decoration: InputDecoration(
                      labelText: tr(useTailnet
                          ? 'Sunshine LAN address (optional)'
                          : 'Stream address'),
                      hintText: '192.168.1.20',
                    ),
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    textInputAction: useTailnet
                        ? TextInputAction.next
                        : TextInputAction.done,
                    validator: (value) {
                      final address = value?.trim() ?? '';
                      if (address.isEmpty) return null;
                      return _isSunshineAddress(address)
                          ? null
                          : tr('Enter a Sunshine IP address or hostname.');
                    },
                    onSaved: (value) => host = value?.trim() ?? '',
                    onFieldSubmitted: useTailnet ? null : (_) => save(),
                  ),
                  if (showTailnetSwitch)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr('Use Tailscale for game streaming')),
                      value: useTailnet,
                      onChanged: (value) =>
                          setDialogState(() => useTailnet = value),
                    ),
                  if (useTailnet)
                    TextFormField(
                      initialValue: tailnetDraft,
                      decoration: InputDecoration(
                        labelText: tr('Tailscale IPv4 address'),
                        hintText: '100.64.0.1',
                      ),
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.done,
                      validator: (value) =>
                          _isTailnetAddress(value?.trim() ?? '')
                              ? null
                              : tr('Enter the Tailscale IPv4 address.'),
                      onChanged: (value) => tailnetDraft = value.trim(),
                      onSaved: (value) => tailnetHost = value?.trim() ?? '',
                      onFieldSubmitted: (_) => save(),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(tr('Cancel')),
            ),
            FilledButton(onPressed: save, child: Text(tr('Save'))),
          ],
        );
      },
    );
    if (!mounted || profile == null) return;
    await _save((workspace) {
      final updated = current != null && current.peerId != profile.peerId
          ? workspace.remove(current.peerId)
          : workspace;
      return updated.upsert(profile);
    }, transient: transient);
    if (mounted && _profile?.useTailnet == true && _tailnetAvailable == true) {
      await _updateTailnet();
    }
  }

  Future<void> _editStreaming(MatchDeskDevice profile) async {
    final transient = identical(_transient, profile) ? profile : null;
    final settings = await showDialog<MatchDeskStreamProfile>(
      context: context,
      builder: (context) => MatchDeskStreamProfileDialog(
        profile: profile.streamProfile,
        androidHandoff: _androidHandoff,
        embedded: MatchDeskStreaming.supportsEmbeddedTailnet,
        embeddedAndroid: _embeddedAndroidPlayer,
        bundledWindows: MatchDeskStreaming.hasBundledWindowsPlayer,
        translate: widget.translate,
      ),
    );
    if (!mounted || settings == null) return;
    await _saveDeviceChange(
      profile.peerId,
      (current) => current.copyWith(streamProfile: settings),
      transient: transient,
    );
  }

  Future<void> _openGame(MatchDeskDevice profile,
      {MatchDeskFileHandoff? resume}) async {
    if (!_canStream(profile.peerId)) return;
    final tr = widget.translate;
    setState(() {
      _actionError = null;
      _busy = true;
      if (resume == null) _pendingResume = null;
    });
    try {
      final handoff = await MatchDeskStreaming.open(
        host: profile.streamHost,
        useTailnet: profile.useTailnet,
        profile: profile.streamProfile,
        resume: resume,
        labels: matchDeskNativeLabels(tr),
        openFilesTitle: widget.connectFiles == null
            ? null
            : widget.translate('Leave stream and transfer files'),
      );
      if (mounted && handoff != null) {
        await _openFilesFromStream(profile, handoff);
      }
    } on MissingPluginException {
      _showError(widget.translate(
          'Install the iPad build with Moonlight to use game streaming.'));
    } on PlatformException catch (error) {
      _showStreamingError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted &&
        profile.useTailnet &&
        MatchDeskStreaming.supportsEmbeddedTailnet) {
      await _updateTailnet();
    }
  }

  Future<void> _openFilesFromStream(
      MatchDeskDevice profile, MatchDeskFileHandoff handoff) async {
    final connectFiles = widget.connectFiles;
    if (connectFiles == null) return;
    final rustDeskIdentity =
        await widget.readRustDeskIdentity?.call(profile.peerId);
    if (!mounted) return;
    final streamHost = profile.streamHost;
    final confirmation = jsonEncode([
      profile.peerId,
      rustDeskIdentity,
      profile.useTailnet,
      streamHost,
      handoff.certificateDigest,
    ]);
    if (profile.fileTargetConfirmation != confirmation) {
      final tr = widget.translate;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Confirm file transfer target')),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr(
                  'Confirm that both addresses belong to the same computer.')),
              const SizedBox(height: 12),
              _endpoint(tr('Remote ID'), formatID(profile.peerId)),
              const SizedBox(height: 8),
              _endpoint(
                  tr(profile.useTailnet
                      ? 'Tailscale IPv4 address'
                      : 'Stream address'),
                  streamHost),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Continue')),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await _save((workspace) {
        final current = workspace.devices[profile.peerId];
        return current == null || _streamRoute(current) != _streamRoute(profile)
            ? workspace
            : workspace.upsert(
                current.copyWith(fileTargetConfirmation: confirmation),
                select: false);
      });
    }
    if (mounted) {
      if (handoff.appId != null) {
        setState(() =>
            _pendingResume = (route: _streamRoute(profile), handoff: handoff));
      }
      connectFiles(profile.peerId);
    }
  }

  Future<void> _pairGame(MatchDeskDevice profile) async {
    setState(() {
      _actionError = null;
      _busy = true;
    });
    try {
      await MatchDeskStreaming.pairHost(
        host: profile.streamHost,
      );
    } on PlatformException catch (error) {
      _showStreamingError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showStreamingError(PlatformException error) {
    final message = error.message;
    if (message != null && message.isNotEmpty) {
      _showError(message);
      return;
    }
    final label = switch (error.code) {
      'moonlight_not_installed' => 'Install Moonlight before connecting.',
      'invalid_host' => 'Enter a Sunshine IP address or hostname.',
      _ => 'Could not open Moonlight. Close any open session and try again.',
    };
    _showError(widget.translate(label));
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _actionError = message);
  }
}
