/// Sources for the labels consumed by embedded Moonlight.
const Map<String, String> kMatchDeskNativeLabelSources = {
  'back': 'Back',
  'scaleStretch': 'Stretch',
  'scaleFill': 'Fill and crop',
  'scaleFit': 'Scale adaptive',
  'videoScale': 'Display mode',
  'performanceOverlay': 'Performance overlay',
  'keyboardShortcuts': 'Keyboard shortcuts',
  'mouseMode': 'Mouse mode',
  'touchLayout': 'Touch layout',
  'cancel': 'Cancel',
  'reset': 'Reset',
  'save': 'Save',
  'ok': 'OK',
  'touchControlsHidden': 'Touch controls are hidden',
  'privacyConfirmed': 'Host privacy confirmed',
  'streamControls': 'Stream controls',
  'keyboard': 'Keyboard',
  'pairingFailed': 'Pairing failed',
  'pairingXmlMissing': 'Missing XML element',
  'pairingWhileStreaming':
      'You cannot pair while a previous session is still running on the host PC. Quit any running games or reboot the host PC, then try pairing again.',
  'pairingDeclined': 'Pairing was declined by the target.',
  'pairingInProgress': 'Another pairing attempt is already in progress.',
  'pairingCertificateInvalid': 'Server certificate invalid',
  'connectionFailed': 'Connection Failed',
  'hostUnreachable': 'Host is unreachable',
  'pairingStage2Failed': 'Pairing stage #2 failed',
  'pairingStage3Failed': 'Pairing stage #3 failed',
  'pairingStage4Failed': 'Pairing stage #4 failed',
  'pairingStage5Failed': 'Pairing stage #5 failed',
  'pairingCancelled': 'Pairing was cancelled.',
  'pairing': 'Pairing',
  'pairingPin': 'Enter the following PIN on the host machine: %@',
  'pairingSunshineHint':
      'If your host PC is running Sunshine, navigate to the Sunshine web UI to enter the PIN. If this device appears more than once, choose its newest request.',
  'incorrectPin': 'Incorrect PIN',
  'couldNotPairWithSunshine': 'Could not pair with Sunshine.',
  'couldNotVerifySunshinePairing':
      'Could not verify the existing pairing with Sunshine.',
  'couldNotResume': 'Could Not Resume Stream',
  'resumeHostUnverified':
      'The original paired Sunshine host could not be verified.',
  'couldNotReachSunshine': 'Could Not Reach Sunshine',
  'checkSunshineReachable':
      'Check that Sunshine is running and this iPad can reach the entered address.',
  'selectNewHost': 'Select New Host',
  'sunshineOverTailnet': 'Sunshine over Tailnet',
  'lookingFor': 'Looking for %@…',
  'previousStream': 'Previous stream',
  'hostInfoUpdated': 'Host information updated',
  'tailnetNeedsSunshine': 'The Tailnet route requires a Sunshine server.',
  'dragToMove': 'Drag to move this control.',
  'applyLayoutHint': 'Apply this layout to the next stream for this game.',
  'chooseBasicOrFull':
      'Choose Basic or Full and reconnect to edit visible controls.',
  'layoutGlobal': 'Use global layout',
  'layoutOff': 'Off',
  'layoutAuto': 'Automatic',
  'layoutBasic': 'Basic',
  'layoutFull': 'Full',
  'mirrorControls': 'Put movement controls on right',
  'swapFaceButtons': 'Swap A/B and X/Y',
  'moveControls': 'Move controls…',
  'resetGameControls': "Reset this game's controls",
  'collectingStats': 'Collecting streaming statistics…',
  'privacyNotConfirmed':
      'This PC did not confirm a strict host privacy policy over its paired connection.',
  'previousAppGone':
      'The previous app is no longer running on the original paired host.',
  'invalidPrivacyStream':
      'The host did not return a valid privacy-confirmed stream.',
  'tailnetRtspPort':
      "The Tailnet route requires Sunshine's default RTSP port (48010).",
  'resumeRefused': 'The original paired host did not resume the stream.',
  'pairedHttpsRequired':
      'A paired HTTPS connection is required for host privacy.',
  'tailnetClosed': 'The Tailnet route was closed.',
  'tailnetHostChanged': 'The Sunshine host on this Tailnet route changed.',
};

Map<String, String> matchDeskNativeLabels(String Function(String) tr) {
  const lookingForSource = 'Looking for %@…';
  final lookingFor = tr('Looking for %@…');
  final remainder = lookingFor.replaceAll('%@', '');
  final validFormat =
      lookingFor.length - remainder.length == 2 && !remainder.contains('%');
  return {
    'back': tr('Back'),
    'scaleStretch': tr('Stretch'),
    'scaleFill': tr('Fill and crop'),
    'scaleFit': tr('Scale adaptive'),
    'videoScale': tr('Display mode'),
    'performanceOverlay': tr('Performance overlay'),
    'keyboardShortcuts': tr('Keyboard shortcuts'),
    'mouseMode': tr('Mouse mode'),
    'touchLayout': tr('Touch layout'),
    'cancel': tr('Cancel'),
    'reset': tr('Reset'),
    'save': tr('Save'),
    'ok': tr('OK'),
    'touchControlsHidden': tr('Touch controls are hidden'),
    'privacyConfirmed': tr('Host privacy confirmed'),
    'streamControls': tr('Stream controls'),
    'keyboard': tr('Keyboard'),
    'pairingFailed': tr('Pairing failed'),
    'pairingXmlMissing': tr('Missing XML element'),
    'pairingWhileStreaming': tr(
        'You cannot pair while a previous session is still running on the host PC. Quit any running games or reboot the host PC, then try pairing again.'),
    'pairingDeclined': tr('Pairing was declined by the target.'),
    'pairingInProgress': tr('Another pairing attempt is already in progress.'),
    'pairingCertificateInvalid': tr('Server certificate invalid'),
    'connectionFailed': tr('Connection Failed'),
    'hostUnreachable': tr('Host is unreachable'),
    'pairingStage2Failed': tr('Pairing stage #2 failed'),
    'pairingStage3Failed': tr('Pairing stage #3 failed'),
    'pairingStage4Failed': tr('Pairing stage #4 failed'),
    'pairingStage5Failed': tr('Pairing stage #5 failed'),
    'pairingCancelled': tr('Pairing was cancelled.'),
    'pairing': tr('Pairing'),
    'pairingPin': tr('Enter the following PIN on the host machine: %@'),
    'pairingSunshineHint': tr(
        'If your host PC is running Sunshine, navigate to the Sunshine web UI to enter the PIN. If this device appears more than once, choose its newest request.'),
    'incorrectPin': tr('Incorrect PIN'),
    'couldNotPairWithSunshine': tr('Could not pair with Sunshine.'),
    'couldNotVerifySunshinePairing':
        tr('Could not verify the existing pairing with Sunshine.'),
    'couldNotResume': tr('Could Not Resume Stream'),
    'resumeHostUnverified':
        tr('The original paired Sunshine host could not be verified.'),
    'couldNotReachSunshine': tr('Could Not Reach Sunshine'),
    'checkSunshineReachable': tr(
        'Check that Sunshine is running and this iPad can reach the entered address.'),
    'selectNewHost': tr('Select New Host'),
    'sunshineOverTailnet': tr('Sunshine over Tailnet'),
    'lookingFor': validFormat ? lookingFor : lookingForSource,
    'previousStream': tr('Previous stream'),
    'hostInfoUpdated': tr('Host information updated'),
    'tailnetNeedsSunshine': tr('The Tailnet route requires a Sunshine server.'),
    'dragToMove': tr('Drag to move this control.'),
    'applyLayoutHint':
        tr('Apply this layout to the next stream for this game.'),
    'chooseBasicOrFull':
        tr('Choose Basic or Full and reconnect to edit visible controls.'),
    'layoutGlobal': tr('Use global layout'),
    'layoutOff': tr('Off'),
    'layoutAuto': tr('Automatic'),
    'layoutBasic': tr('Basic'),
    'layoutFull': tr('Full'),
    'mirrorControls': tr('Put movement controls on right'),
    'swapFaceButtons': tr('Swap A/B and X/Y'),
    'moveControls': tr('Move controls…'),
    'resetGameControls': tr("Reset this game's controls"),
    'collectingStats': tr('Collecting streaming statistics…'),
    'privacyNotConfirmed': tr(
        'This PC did not confirm a strict host privacy policy over its paired connection.'),
    'previousAppGone': tr(
        'The previous app is no longer running on the original paired host.'),
    'invalidPrivacyStream':
        tr('The host did not return a valid privacy-confirmed stream.'),
    'tailnetRtspPort':
        tr("The Tailnet route requires Sunshine's default RTSP port (48010)."),
    'resumeRefused': tr('The original paired host did not resume the stream.'),
    'pairedHttpsRequired':
        tr('A paired HTTPS connection is required for host privacy.'),
    'tailnetClosed': tr('The Tailnet route was closed.'),
    'tailnetHostChanged':
        tr('The Sunshine host on this Tailnet route changed.'),
  };
}
