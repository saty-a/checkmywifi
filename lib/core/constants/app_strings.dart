/// All user-facing strings for the SpotSafe app.
///
/// Nothing here may assert a security verdict. Every claim in this file is
/// either a label, a question, or a statement about what SpotSafe measures —
/// the verdicts themselves come from each check's own detail string, written by
/// the probe that took the measurement. Copy that claimed military-grade
/// encryption, a SpotSafe Gateway, packet inspection, a SpotSafe VPN or
/// "Secure Auth Enabled" has been deleted, because no code backs any of it.
///
/// Every constant below has at least one call site. A string table that
/// accumulates unreferenced copy is how the screens drifted into hardcoding
/// their own wording in the first place.
abstract final class AppStrings {
  // ── App ───────────────────────────────────────────────────────────────────
  static const String appName = 'SpotSafe';

  // ── Onboarding ────────────────────────────────────────────────────────────
  static const String onboardingSkip = 'Skip Onboarding';
  static const String onboardingNext = 'Next';
  static const String onboardingGetStarted = 'Get Started';

  static const String onboarding1Title = 'Your Safety Score';
  static const String onboarding1Body =
      'Each scan scores the network out of 100 — but only on the checks that '
      'could actually run here. Anything SpotSafe cannot measure is left out '
      'of the score and named, never counted as safe.';

  static const String onboarding2Title = 'Real Encryption, Read From the Air';
  static const String onboarding2Body =
      'On Android, SpotSafe reads the access point’s own advertised '
      'capabilities to report the real security type and cipher — WPA3-SAE, '
      'WPA2-PSK, WEP or open. Apple does not expose this on iPhone, so there '
      'it is reported as unavailable rather than guessed.';

  static const String onboarding3Title = 'What SpotSafe Checks';
  static const String onboarding3Body =
      'Seven checks per scan: link encryption, duplicate access points '
      'advertising your network, captive portals, DNS tampering, the TLS '
      'certificate of a live connection, round-trip latency, and whether a VPN '
      'tunnel is active. Each one reports exactly what it saw.';
  static const String onboarding3Checks = 'Encryption · Evil Twin · '
      'Captive Portal · DNS · Certificate · Latency · VPN';

  static const String onboarding4Title = 'One Permission Needed';
  static const String onboarding4Body =
      'Android only releases the network name and the access point’s '
      'security settings to apps with location access. SpotSafe uses it for '
      'nothing else — no location is stored, and nothing leaves your device.';
  static const String onboarding4Grant = 'Allow Location Access';
  static const String onboarding4Granted =
      'Location access granted — SpotSafe can read the network’s real '
      'security settings.';

  /// True of the app: the five network probes need no permission, so they run
  /// either way and only the two radio-derived checks report unavailable.
  static const String onboarding4Denied =
      'Location access denied. SpotSafe will still run its network checks, but '
      'the security type, the cipher and the evil-twin check will be reported '
      'as unavailable.';
  static const String onboarding4Permanently =
      'Location access is blocked for SpotSafe. Open system settings to allow '
      'it.';
  static const String onboarding4OpenSettings = 'Open Settings';
  static const String onboarding4Continue = 'Continue Without It';
  static const String onboarding4WhyTitle = 'Why location?';
  static const String onboarding4WhyBody =
      'It is Android’s gate on Wi-Fi scanning, not a request for where '
      'you are.';

  // ── Permissions (shared by every screen that can show the shortfall) ──────
  static const String permissionTitle = 'Location access needed';
  static const String permissionBody =
      'Android will not disclose the Wi-Fi network name or its security '
      'settings without location permission.';
  static const String permissionGrant = 'Grant Permission';
  static const String permissionOpenSettings = 'Open Settings';

  static const String permissionServiceOffTitle =
      'Location is switched off on this device';
  static const String permissionServiceOffBody =
      'Turn the location service on in the system settings, then try again. '
      'It is a device-wide switch, so SpotSafe cannot turn it on for you. '
      'Every check that does not need the radio still ran.';

  /// Permission display names, kept here rather than in the pages so the two
  /// screens that show them cannot word the same permission differently.
  static const String permissionNameLocation = 'Location';
  static const String permissionNameNearbyWifi = 'Nearby Wi-Fi devices';

  /// e.g. "Location is blocked for SpotSafe. …".
  static String permissionBlockedBody(String names) =>
      '$names is blocked for SpotSafe. Only the system settings page can '
      'allow it again. Every check that does not need the radio still ran.';

  /// e.g. "Location was not granted. …".
  static String permissionDeniedBody(String names) =>
      '$names was not granted, so the security type, the cipher and the '
      'evil-twin check are reported as unavailable. Every other check ran.';

  // ── Dashboard ─────────────────────────────────────────────────────────────
  static const String dashboardScanAgain = 'Scan Again';
  static const String dashboardScanning = 'Scanning…';
  static const String dashboardViewNearby = 'View Nearby';
  static const String dashboardViewReport = 'View Report';
  static const String dashboardInsightsTitle = 'What Was Measured';
  static const String dashboardNoMeasurements =
      'Nothing could be measured on this network yet.';

  /// Honest fallbacks, decided by the UI — never values that flow into storage.
  static const String dashboardUnknownNetwork = 'Unknown network';
  static const String dashboardUnavailable = 'Unavailable';
  static const String dashboardNotMeasured = 'Not measured';

  /// Em dash shown in the score circle before any score exists.
  static const String dashboardScorePlaceholder = '—';
  static const String dashboardScoreOutOf = '/100';
  static const String dashboardScoreUnavailable = 'No score — nothing measurable';

  // Stat tile labels
  static const String dashboardSecurityLabel = 'Security';
  static const String dashboardCipherLabel = 'Cipher';
  static const String dashboardSignalLabel = 'Signal';
  static const String dashboardBandLabel = 'Band';
  static const String dashboardChannelLabel = 'Channel';
  static const String dashboardGatewayLabel = 'Gateway';
  static const String dashboardIpLabel = 'IP Address';
  static const String dashboardSubnetLabel = 'Subnet';
  static const String dashboardPmfLabel = 'PMF';
  static const String dashboardStandardLabel = 'Wi-Fi Standard';
  static const String dashboardBssidLabel = 'BSSID';

  // PMF wording — management-frame protection is what blocks the deauth step
  // of an evil-twin attack, so it is worth its own line.
  static const String pmfRequired = 'Required';
  static const String pmfCapable = 'Capable';
  static const String pmfAbsent = 'Absent';
  static const String pmfUnknown = 'Unknown';

  // VPN detection — detection only. SpotSafe has no VPN and does not claim one.
  static const String vpnSectionTitle = 'VPN Tunnel';
  static const String vpnActive = 'VPN active';
  static const String vpnInactive = 'No VPN tunnel';
  static const String vpnUnknown = 'VPN state unknown';

  /// Android can open the device's own VPN screen through a MethodChannel on
  /// Settings.ACTION_VPN_SETTINGS. iOS cannot: Apple permits an app to open
  /// only its own settings page, so the label there says exactly that.
  static const String vpnOpenVpnSettings = 'Open VPN Settings';
  static const String vpnOpenAppSettings = 'Open Settings';
  static const String vpnSettingsHintAndroid =
      'Opens the device’s own VPN screen. SpotSafe only detects a tunnel — an '
      'app cannot turn one on for you.';
  static const String vpnSettingsHintIos =
      'Apple only lets an app open its own settings page, so this opens '
      'SpotSafe’s. Turn a VPN on from Settings › General › VPN.';
  static const String vpnSettingsUnavailable =
      'The device’s VPN screen could not be opened from here.';

  static const String dashboardScanFailedTitle = 'Scan could not complete';

  // ── Reports ───────────────────────────────────────────────────────────────
  static const String reportTitle = 'Security Report';
  static const String reportRunNewScan = 'Run New Scan';
  static const String reportNetworkSection = 'Network';
  static const String reportChecksSection = 'Checks';
  static const String reportEmptyTitle = 'No scan yet';
  static const String reportEmptyBody =
      'Run a scan from the dashboard to see what SpotSafe measured.';
  static const String reportScanningBody =
      'Taking measurements on this network…';

  /// Display names — these must match the names the data source emits.
  static const String reportCheckEncryption = 'Encryption';
  static const String reportCheckEvilTwin = 'Evil Twin';
  static const String reportCheckCaptivePortal = 'Captive Portal';
  static const String reportCheckDns = 'DNS Integrity';
  static const String reportCheckTls = 'TLS Certificate';
  static const String reportCheckLatency = 'Latency';
  static const String reportCheckVpn = 'VPN Tunnel';

  /// Badges. Four states, because a check that could not run is neither a pass
  /// nor a failure, a readout is neither, and a pass that earned part of its
  /// weight is not the same as one that earned all of it.
  static const String checkPassed = 'Passed';
  static const String checkFailed = 'Action needed';
  static const String checkUnavailable = 'Could not be measured';
  static const String checkPartialCredit = 'Partial credit';
  static const String checkInUse = 'In use';
  static const String checkNotInUse = 'Not in use';
  static const String checkStateUnknown = 'State unknown';

  static const String checkUnavailableHint =
      'Excluded from the score — it is not counted as safe.';
  static const String checkBlockedHint =
      'This network stopped the probe from completing, so it is counted as '
      'zero rather than excluded. A network that blocks checks cannot score '
      'better for blocking them.';
  static const String checkPartialCreditHint =
      'This network is encrypted, but not with the strongest scheme it could '
      'use. WPA3-SAE earns the full weight; weaker schemes earn a share of it.';

  /// Per-check guidance, keyed off the check kind rather than its label.
  static const String reportFixEncryption =
      'Prefer a WPA3 or WPA2 network. On an open or WEP network, treat '
      'everything you send as readable by anyone in range.';
  static const String reportFixEvilTwin =
      'Two access points are advertising this network name and they are not '
      'one router. Disconnect, and rejoin only a network you can confirm with '
      'its owner.';
  static const String reportFixCaptivePortal =
      'Something is intercepting plain HTTP on this network. Finish the '
      'portal sign-in before trusting the connection, and avoid signing in to '
      'anything else until you do.';
  static const String reportFixDns =
      'This network’s resolver is answering for names that do not exist, '
      'or disagreeing with an independent resolver. Use a trusted DNS server '
      'or leave the network.';
  static const String reportFixTls =
      'The certificate for a known host was rejected. That is what a traffic '
      'interception proxy looks like. Do not sign in to anything here.';
  static const String reportFixLatency =
      'The connection is slow or unreachable. That is a quality problem, not '
      'necessarily a security one.';
  static const String reportFixVpn =
      'No VPN tunnel is carrying traffic. That is not a fault in this network '
      'and is not scored — but on a network you do not control, a VPN keeps '
      'what you send private from everyone else on it.';

  static const String reportVpnActive = 'VPN active';
  static const String reportVpnInactive = 'No VPN';
  static const String reportVpnUnknown = 'VPN state unknown';

  static const String reportScoreMethod =
      'The score is the share of the checks that ran here that came back '
      'sound. Checks this device could not run are named and excluded; checks '
      'this network blocked are counted as zero.';

  /// Shown instead of a Safe/Risky/Dangerous band when the network itself
  /// stopped probes from completing: the number is then a floor, not a verdict.
  static const String scoreInconclusive = 'Inconclusive';

  static const String scoreNotScored = 'Information only — not scored';
  static const String scoreExcluded = 'Excluded from the score';

  // ── History ───────────────────────────────────────────────────────────────
  static const String historyTitle = 'Your Security Footprint';
  static const String historyAllConnections = 'All Connections';
  static const String historyNoDataTitle = 'No scans yet';
  static const String historyNoDataBody =
      'Scans you run appear here, with the score and the network they were '
      'taken on.';
  static const String historyAverageScore = 'Average score';
  static const String historyIntegrityRating = 'Integrity Rating';
  static const String historyFeaturedLabel = 'Best Connection';
  static const String historyDetails = 'Details';
  static const String historyRecordedLabel = 'Recorded';
  static const String historyScoreUnavailable = 'No score recorded';
  static const String historySecurityUnavailable = 'Security type unavailable';
  static const String historyTrendFlat = 'No change in average score';
  static const String historyTrendUnavailable =
      'Not enough scans yet to show a trend';
  static const String historyClear = 'Clear history';
  static const String historyClearConfirmTitle = 'Delete scan history?';
  static const String historyClearConfirmBody =
      'This permanently deletes every stored scan from this device, including '
      'the network names, BSSIDs, IP addresses and timestamps.';
  static const String historyClearConfirm = 'Delete';
  static const String historyCleared = 'Scan history deleted.';

  // ── Nearby ────────────────────────────────────────────────────────────────
  static const String nearbyTitle = 'Nearby Networks';
  static const String nearbyRefresh = 'Rescan';
  static const String nearbyScanning = 'Scanning for networks…';
  static const String nearbyEmpty = 'No access points found in range.';
  static const String nearbyUnsupported =
      'Wi-Fi scanning is unavailable here: Apple does not allow it on iPhone, '
      'and on Android it needs location services switched on.';
  static const String nearbyPermissionDenied =
      'Location access is needed to list nearby networks.';
  static const String nearbySecurityUnknown = 'Unknown';
  static const String nearbyHiddenNetwork = '(Hidden network)';

  // ── Common ────────────────────────────────────────────────────────────────
  static const String retry = 'Retry';
  static const String cancel = 'Cancel';
  static const String close = 'Close';

  // ── Composed copy ─────────────────────────────────────────────────────────
  // Templates live here so the wording stays in one file even where it needs a
  // measured number in it.

  /// e.g. "5 of 6 checks passed". The denominator counts graded checks only —
  /// an informational readout is not something that can pass.
  static String checksPassed(int passed, int total) =>
      '$passed of $total ${total == 1 ? 'check' : 'checks'} passed';

  /// e.g. "2 checks could not be measured on this device".
  static String checksUnavailableCount(int count) =>
      '$count ${count == 1 ? 'check' : 'checks'} could not be measured on '
      'this device';

  /// Score coverage, e.g. "Scored on 55 of 100 points of checks".
  static String scoreCoverage(int measuredWeight, int totalWeight) =>
      'Scored on $measuredWeight of $totalWeight points of checks';

  /// e.g. "Partial — Encryption and Evil Twin could not be measured".
  static String partialScore(String unmeasuredNames) =>
      'Partial — $unmeasuredNames could not be measured';

  /// e.g. "Inconclusive — this network blocked 3 of 7 checks".
  static String inconclusiveScore(int blocked, int total) =>
      'Inconclusive — this network blocked $blocked of $total '
      '${total == 1 ? 'check' : 'checks'}';

  /// e.g. "Earned 26 of 30 score points".
  static String scoreEarned(int earned, int weight) =>
      'Earned $earned of $weight score points';

  /// e.g. "Counted as 0 of 15 score points".
  static String scoreBlocked(int weight) =>
      'Counted as 0 of $weight score points';

  /// e.g. "42 ms".
  static String latencyMs(int ms) => '$ms ms';

  /// e.g. "min 38 ms · jitter 4 ms".
  static String latencyDetail(int minMs, int jitterMs) =>
      'min $minMs ms · jitter $jitterMs ms';

  /// e.g. "-54 dBm (Very good)".
  static String signalWithQuality(int dbm, String quality) =>
      '$dbm dBm ($quality)';

  /// e.g. "Channel 36 · 5 GHz".
  static String channelOnBand(int channel, String band) =>
      'Channel $channel · $band';

  /// e.g. "Measured at 14:03:27", from the result's own timestamp.
  static String measuredAt(String time) => 'Measured at $time';

  /// e.g. "12 networks found".
  static String nearbyFoundCount(int count) =>
      '$count ${count == 1 ? 'network' : 'networks'} found';

  /// e.g. "Updated 14:03:27".
  static String nearbyUpdatedAt(String time) => 'Updated $time';

  /// Trend wording in score points, which is what was actually measured — not
  /// a percentage of anything.
  static String historyTrendUp(int points) =>
      '+$points pts vs earlier scans';

  static String historyTrendDown(int points) =>
      '-$points pts vs earlier scans';

  /// e.g. "12 scans recorded".
  static String historyEntryCount(int count) =>
      '$count ${count == 1 ? 'scan' : 'scans'} recorded';

  /// Non-fatal warning shown after a successful scan whose entry would not save.
  static String historySaveFailed(String reason) =>
      'This scan could not be added to history: $reason';
}
