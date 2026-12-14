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

  static const String onboarding1Title = 'Is This Wi-Fi Secure?';
  static const String onboarding1Body =
      'Each scan answers that first — secure, use with caution, not secure, '
      'or could not confirm — and says why. The score out of 100 leaves out '
      'checks this phone cannot run and checks that did not travel over this '
      'Wi-Fi. Checks the network blocks count as zero. Anything SpotSafe '
      'cannot measure is named, never counted as safe.';

  static const String onboarding2Title = 'Real Encryption, Read From the Air';
  static const String onboarding2Body =
      'SpotSafe asks your phone which security this connection actually uses '
      '— WPA3, WPA2, WEP or open — and checks it against what the access '
      'point advertises. iPhone says only open, WEP, personal or enterprise, '
      'so there the WPA version is named as not reported rather than guessed.';

  static const String onboarding3Title = 'What SpotSafe Checks';
  /// "Where your phone allows": iPhone gives no app a list of nearby access
  /// points, Android gives it only with precise location, and either may
  /// withhold the security type.
  static const String onboarding3Body =
      'Where your phone allows, each scan checks encryption, lookalike access '
      'points (Android only), captive portals, DNS tampering, the TLS '
      'certificate of a live connection and latency, and reports whether a '
      'VPN or a proxy is in use.';
  static const String onboarding3Checks = 'Encryption · Evil Twin · '
      'Captive Portal · DNS · Certificate · Latency · VPN · Proxy';

  static const String onboarding4Title = 'One Permission Needed';
  /// Precise on both platforms: Android 12+ offers "Approximate" too, and
  /// approximate location releases neither the network name nor scan results.
  static const String onboarding4Body =
      'Android and iPhone release the Wi-Fi network’s name and details only '
      'to apps with precise location access. SpotSafe uses it for nothing '
      'else: your location is never read or stored.';
  static const String onboarding4Grant = 'Allow Location Access';

  /// On Android "granted" already means precise, because the step reads the
  /// status back after the prompt. iPhone reports "granted" for approximate
  /// location as well, so the copy says what the phone needs there.
  static const String onboarding4Granted =
      'Location access granted. Your phone now shares the Wi-Fi network’s '
      'name and details with SpotSafe (on iPhone, only with Precise Location '
      'on).';

  /// True of the app: the network probes need no permission, so they run
  /// either way. Android 12+ still reports the security type without it;
  /// older Android and iPhone do not. "Precise" because choosing Approximate
  /// on Android lands here too. The evil-twin check is named as Android's:
  /// iPhone never runs it, so it is not something this choice takes away
  /// there.
  static const String onboarding4Denied =
      'Precise location was not granted. SpotSafe will still run its network '
      'checks, but the network name will be unavailable, and on iPhone and '
      'older Android the security type too. On Android, the evil-twin check '
      'will not run either.';
  static const String onboarding4Permanently =
      'Location access is blocked for SpotSafe. Open system settings to allow '
      'it, with Precise Location on.';

  /// The location service is a device-wide switch no app can flip, so the
  /// step says where it lives instead of offering a prompt that cannot help.
  static const String onboarding4ServiceOff =
      'Location is switched off on this device. Turn it on in the system '
      'settings, then come back here: SpotSafe cannot switch it on for you.';
  static const String onboarding4OpenSettings = 'Open Settings';
  static const String onboarding4Continue = 'Continue Without It';
  static const String onboarding4WhyTitle = 'Why location?';
  static const String onboarding4WhyBody =
      'It is how Android and iOS gate Wi-Fi details, not a request for '
      'where you are.';

  // ── Permissions (shared by every screen that can show the shortfall) ──────
  /// "Precise", not just "location": on Android 12+ a user who allowed
  /// Approximate is still refused the network name and scan results, and a
  /// title saying only "location" reads to them as already done.
  static const String permissionTitle = 'Precise location needed';
  static const String permissionBody =
      'Your phone releases the Wi-Fi network’s name and details only to apps '
      'with precise location access.';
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
  static const String permissionNameLocation = 'Precise location';

  /// What a missing location grant costs, per platform. iPhone never gives
  /// any app the cipher or the nearby access points, so its version names
  /// only what the permission unlocks there instead of promising the rest.
  static const String permissionImpactAndroid =
      'Without it, the network name, the cipher and the evil-twin check are '
      'unavailable, and on older Android the security type too.';
  static const String permissionImpactIos =
      'Without it, iPhone hides the network name and its security type.';

  /// Appended to the impact only beside a scan result. Under a failed or
  /// unstarted scan it would claim checks that never ran.
  static const String permissionChecksStillRan =
      'The network checks still ran.';

  /// e.g. "Precise location is blocked for SpotSafe. …". [count] picks the
  /// verb, so a list of names never reads "… and … is blocked".
  static String permissionBlockedBody(String names, int count, String impact) =>
      '$names ${count == 1 ? 'is' : 'are'} blocked for SpotSafe. Only the '
      'system settings page can allow ${count == 1 ? 'it' : 'them'} again. '
      '$impact';

  /// e.g. "Precise location was not granted. …".
  static String permissionDeniedBody(String names, int count, String impact) =>
      '$names ${count == 1 ? 'was' : 'were'} not granted. $impact';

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

  /// Where the security type came from. The access point's advertisement is
  /// what it offers, not necessarily what this device negotiated with it, so
  /// the two are never presented as the same thing.
  static const String securitySourceLabel = 'Security source';
  static const String securitySourceNegotiated = 'Reported by the system';
  static const String securitySourceAdvertised =
      'Advertised by the access point';

  /// A password-protected link whose WPA version and cipher the system did
  /// not report (iPhone; Android without a matching scan result). It is known
  /// to be encrypted, so it is not shown as "Unavailable".
  static const String cipherEncryptedVersionUnreported =
      'Encrypted — version not reported';

  /// Android's Private DNS (DNS-over-TLS). Off is worded "not in use"
  /// because Android cannot tell "off" from "automatic, no server found".
  static const String privateDnsLabel = 'Private DNS';
  static const String privateDnsAutomatic = 'On (automatic)';
  static const String privateDnsNotInUse = 'Not in use';

  /// e.g. "On — dns.example.com", for a server the user named.
  static String privateDnsOn(String server) => 'On — $server';

  /// A scan only shows that the access point advertises WPS, not whether its
  /// brute-forceable PIN mode is enabled, so the value says no more than that.
  static const String wpsLabel = 'WPS';
  static const String wpsAdvertised = 'Advertised';
  static const String wpsNotAdvertised = 'Not advertised';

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
      'SpotSafe’s. Turn a VPN on from Settings › General › VPN & Device '
      'Management.';
  static const String vpnSettingsUnavailable =
      'The device’s VPN screen could not be opened from here.';

  static const String dashboardScanFailedTitle = 'Scan could not complete';

  /// The system answered neither the permission prompt nor the permission
  /// read, so no scan ran and there is no permission state to show.
  static const String scanPermissionUnreadable =
      'The system would not say whether SpotSafe may use location, so the '
      'scan did not start and nothing was measured. Try again.';

  /// The scan stopped on an error nothing anticipated, before it produced a
  /// result.
  static const String scanInterrupted =
      'The scan stopped on an unexpected error before it produced a result, '
      'so nothing was measured. Try again.';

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
  static const String reportCheckProxy = 'Proxy';
  static const String reportCheckHttpsDowngrade = 'HTTPS Downgrade';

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

  /// For a probe that went through a VPN or over another network. This
  /// Wi-Fi neither passed nor blocked it, and this device did not stop it.
  static const String checkNotOverWifiHint =
      'This probe did not travel over this Wi-Fi, so it says nothing about '
      'this network. It is left out of the score.';
  /// Names the scheme the network uses and nothing more: the app cannot know
  /// what the router supports, so it never says the network could do better.
  static const String checkPartialCreditHint =
      'WPA3 earns the full weight; the scheme this network uses earns a share '
      'of it.';

  /// e.g. "WPA3 earns the full weight; this network uses WPA2."
  static String checkPartialCreditHintFor(String scheme) =>
      'WPA3 earns the full weight; this network uses $scheme.';

  /// Short scheme names for [checkPartialCreditHintFor].
  static const String schemeWpa2 = 'WPA2';
  static const String schemeWpa2Wpa3 = 'WPA2/WPA3 transition mode';
  static const String schemeWapi = 'WAPI';
  static const String schemeEnhancedOpen = 'Enhanced Open';

  /// Per-check guidance, keyed off the check kind rather than its label.
  static const String reportFixEncryption =
      'Prefer a WPA3 or WPA2 network. On an open or WEP network, treat '
      'everything you send as readable by anyone in range.';
  /// For a critical evil-twin finding: an open access point carrying the
  /// name of an encrypted network, the lookalike trap.
  static const String reportFixEvilTwin =
      'An open access point is advertising this network name next to an '
      'encrypted one, which is what a lookalike network looks like. '
      'Disconnect, and rejoin only a network you can confirm with its owner.';

  /// For a warning: access points that differ in hardware or protection.
  /// Mesh systems and extenders do that too, so it is no proof of an attack.
  static const String reportFixEvilTwinSuspicious =
      'Access points sharing this name differ in hardware or protection '
      'settings. Mesh systems, extenders and multi-band routers can do this '
      'too, so it is not proof of an attack; if this is not your network, be '
      'wary of what you sign in to on it.';
  static const String reportFixCaptivePortal =
      'Something is intercepting plain HTTP on this network. Finish the '
      'portal sign-in before trusting the connection, and avoid signing in to '
      'anything else until you do.';
  static const String reportFixDns =
      'This network’s resolver is answering for names that do not exist, '
      'or answering a real name with the wrong address. Use a trusted DNS '
      'server or leave the network.';
  static const String reportFixTls =
      'The certificate for a known host was rejected. That is what a traffic '
      'interception proxy looks like. Do not sign in to anything here.';
  static const String reportFixLatency =
      'The connection is slow or unreachable. That is a quality problem, not '
      'necessarily a security one.';
  static const String reportFixHttpsDowngrade =
      'Something on this network answered plain web requests in place of the '
      'real sites. Before you sign in anywhere, check that the address starts '
      'with https://, or use a VPN.';
  static const String reportFixProxy =
      'Traffic on this network goes through a proxy. If you did not set it '
      'up and it is not your workplace\'s, remove it in this Wi-Fi network\'s '
      'settings: whoever runs it can see the sites you visit.';
  static const String reportFixVpn =
      'No VPN tunnel is carrying traffic. That is not a fault in this network '
      'and is not scored — but on a network you do not control, a VPN keeps '
      'what you send private from everyone else on it.';

  static const String reportVpnActive = 'VPN active';
  static const String reportVpnInactive = 'No VPN';
  static const String reportVpnUnknown = 'VPN state unknown';

  static const String reportScoreMethod =
      'The score is the share of the checks that ran here that came back '
      'sound. Checks this device could not run, and checks that did not '
      'travel over this Wi-Fi, are named and excluded; checks this network '
      'blocked are counted as zero.';

  static const String scoreNotScored = 'Information only — not scored';
  static const String scoreExcluded = 'Excluded from the score';

  /// A probe that went another way is neither counted as zero nor called a
  /// limit of this device: it simply did not test this Wi-Fi.
  static const String scoreNotOverWifi =
      'Not scored — it did not test this Wi-Fi';
  static const String scoreUngraded =
      'Not graded — the WPA version was not reported';
  static const String checkEncryptedUngraded = 'Encrypted';

  /// Ungraded encryption, one line per kind of link. None may say "WPA2 or
  /// WPA3": with no version reported, legacy WPA is not ruled out, and an
  /// Android PSK link cannot be WPA3 at all. This one is the fallback for a
  /// card built without the network's tier, so it names neither a password
  /// nor an 802.1X sign-in.
  static const String checkUngradedHint =
      'The link is encrypted, but the system does not say which WPA version '
      'it uses, so it is not graded. Older WPA is not ruled out.';
  static const String checkUngradedPersonalHint =
      'The link is password-protected, but the system does not say which WPA '
      'version it uses, so it is not graded. Older, weaker WPA is not ruled '
      'out. The router\'s settings show the version.';

  /// An 802.1X link has no Wi-Fi password and usually no router of the
  /// user's own, so it points to the network's administrator instead.
  static const String checkUngradedEnterpriseHint =
      'The link uses an 802.1X sign-in, but the system does not say which WPA '
      'version it uses, so it is not graded. Older WPA is not ruled out. The '
      'network\'s administrator can tell you.';

  /// For a check this device stopped, of a kind with no line of its own
  /// below.
  static const String checkDeviceHint =
      'This device, not the network, stopped the check. It is excluded from '
      'the score until it is fixed.';

  /// The certificate check with a device cause. Its dates come from the
  /// network, so the line names both explanations instead of blaming the
  /// phone. "Dates", not "certificate dates": the time this network reports
  /// can disagree with the clock too.
  static const String checkClockHint =
      'The dates this network sent do not match this phone\'s clock. Either '
      'the clock is wrong or the network presents fake certificates. Set the '
      'date and time to automatic, then scan again. If they were already '
      'right, do not trust this network.';

  /// The DNS check with a device cause: strict Private DNS sent the lookups
  /// to the user's own provider. Only Android reports Private DNS, so this
  /// line is only ever shown there.
  static const String checkPrivateDnsHint =
      'Private DNS on this phone sent the lookups to the provider you chose, '
      'so this network\'s DNS was not tested. To test it, turn Private DNS '
      'off and scan again.';

  /// For a TLS or DNS failure measured while a sign-in page was in the way.
  /// The verdict sets it aside, so the card must not tell the user to avoid
  /// the sign-in the verdict asks for.
  static const String checkBehindPortalHint =
      'Measured while this network’s sign-in page was in the way, so it may '
      'describe the portal rather than the network. Sign in, then scan again.';
  static const String checkProxyInUse = 'Proxy in use';
  static const String checkProxyNone = 'No proxy';

  // ── Verdict: the answer to "is this Wi-Fi secure?" ────────────────────────
  static const String verdictSecureTitle = 'This Wi-Fi looks secure';
  static const String verdictCautionTitle = 'Use this Wi-Fi with caution';
  static const String verdictNotSecureTitle = 'This Wi-Fi is not secure';
  static const String verdictInconclusiveTitle = 'Could not confirm it is secure';

  static const String verdictSecureChip = 'Secure';
  static const String verdictCautionChip = 'Caution';
  static const String verdictNotSecureChip = 'Not secure';
  static const String verdictInconclusiveChip = 'Unconfirmed';

  static const String verdictSecureBody =
      'Encryption, certificates and DNS all checked out on this network.';
  static const String verdictCautionBody =
      'Nothing here exposes your traffic outright, but something is worth '
      'fixing or keeping in mind.';
  static const String verdictNotSecureBody =
      'Someone else could read or redirect what you send on this network.';

  /// Inconclusive with nothing found against the network. "Gave no clear
  /// result" holds for every check that leaves the answer open: one that was
  /// blocked or could not be read, and one that ran but tested another path,
  /// the user's own DNS provider, or certificates whose dates did not fit
  /// the clock. "Could not run" would be untrue for the ones that ran.
  static const String verdictInconclusiveBody =
      'Nothing alarming was found, but a check the answer depends on gave no '
      'clear result for this Wi-Fi.';

  /// Inconclusive because a sign-in page stands in front of the internet.
  /// The portal check ran and found it, so this does not say a check failed
  /// to run.
  static const String verdictInconclusivePortalBody =
      'A sign-in page stands between this Wi-Fi and the internet, so the '
      'checks tested the portal rather than the network behind it.';

  /// Inconclusive because the path checks went through a VPN or over another
  /// network. They ran, so this does not say a check could not run; they
  /// just could not test this Wi-Fi.
  static const String verdictInconclusiveOffWifiBody =
      'The network checks did not travel over this Wi-Fi, so they could not '
      'test it.';

  /// Inconclusive because a VPN was on while the route the checks took went
  /// unread. They may have gone through the VPN or over this Wi-Fi, so
  /// neither "did not travel over this Wi-Fi" nor "could not run" is known
  /// to be true.
  static const String verdictInconclusiveMayUseVpnBody =
      'A VPN is on, and the network checks may have gone through it instead '
      'of this Wi-Fi.';

  /// Inconclusive because the certificate dates did not fit this phone's
  /// clock. The check ran, and the dates come from the network, so this
  /// neither says "nothing alarming" nor blames the phone alone.
  static const String verdictInconclusiveClockBody =
      'Certificate dates did not fit this phone\'s clock, so this network '
      'cannot be trusted yet.';

  /// Inconclusive only because strict Private DNS sent the DNS check to the
  /// user's own provider. The check ran, so this names what went untested
  /// instead of saying it could not run.
  static const String verdictInconclusivePrivateDnsBody =
      'Nothing alarming was found, but this network\'s DNS was not tested.';

  /// Inconclusive with warnings: something was found, and a check that could
  /// have found worse gave no clear result, so "nothing alarming" would be
  /// untrue. Like [verdictInconclusiveBody], it does not say a check could
  /// not run: under strict Private DNS, for one, the check ran.
  static const String verdictInconclusiveWarningsBody =
      'Something here is worth a closer look, and a check the answer depends '
      'on gave no clear result for this Wi-Fi, so nothing worse can be ruled '
      'out either.';

  /// One line per verdict level, for the onboarding key.
  static const String verdictSecureMeaning =
      'Every check the answer depends on ran and found no problem.';
  static const String verdictCautionMeaning =
      'Nothing exposes your traffic outright, but something is worth fixing.';
  static const String verdictNotSecureMeaning =
      'Someone else could read or redirect your traffic.';

  /// True of every way to reach this level: a blocked check, an unreadable
  /// security type, checks that tested another path or may have, strict
  /// Private DNS, certificate dates that did not fit the clock, or a sign-in
  /// page that the checks met instead of the network.
  static const String verdictInconclusiveMeaning =
      'A check the answer depends on gave no clear result for this Wi-Fi, so '
      'SpotSafe does not guess.';

  /// Under the onboarding example score, which is a drawing, not a reading.
  static const String scoreExampleCaption =
      'Example score: detail behind the answer, never the answer itself. '
      'Nothing has been measured yet.';
  /// Conditional on purpose: an ad blocker or firewall app that uses the VPN
  /// slot filters traffic on the phone and sends it out over the Wi-Fi
  /// unencrypted, and the system reports it as a VPN all the same.
  static const String verdictVpnMitigation =
      'A VPN is on. If it sends your traffic to a remote VPN server, this '
      'network sees only encrypted data. Ad blockers and firewalls that use '
      'the VPN slot do not protect you this way.';
  static const String verdictReasonsTitle = 'Why';
  static const String scoreSecondaryLabel = 'Security score';

  // Reason titles and what to do, one pair per VerdictReasonCode.
  static const String reasonOpenNetwork = 'Open network — no encryption';
  static const String reasonOpenNetworkFix =
      'Anyone nearby can read unencrypted traffic. Use a VPN or mobile data '
      'for anything private.';
  static const String reasonWep = 'WEP encryption — broken';
  static const String reasonWepFix =
      'WEP can be cracked in minutes. Switch the router to WPA2 or WPA3.';
  static const String reasonTlsIntercepted = 'A certificate was rejected';
  static const String reasonTlsInterceptedFix =
      'Something on this network presented a certificate this device does '
      'not trust — what interception looks like. Do not sign in to anything.';
  static const String reasonDnsRedirected = 'DNS answers point elsewhere';
  static const String reasonDnsRedirectedFix =
      'This network answered a lookup with a different server than the real '
      'one. Leave it, or use encrypted DNS (Private DNS) or a VPN.';
  static const String reasonEvilTwin = 'Possible evil twin';
  static const String reasonEvilTwinFix =
      'An open copy of this network name is on the air next to an encrypted '
      'one. Make sure you joined the real network.';
  static const String reasonWpaTkip = 'Legacy WPA encryption';
  static const String reasonWpaTkipFix =
      'WPA/TKIP is deprecated. Switch the router to WPA2 or WPA3.';
  static const String reasonEnhancedOpen = 'Enhanced Open — no password';
  static const String reasonEnhancedOpenFix =
      'Traffic is encrypted, but anyone can join, so a lookalike network is '
      'easy to set up. Treat it like public Wi-Fi.';
  static const String reasonDnsTampering = 'This network alters some DNS answers';
  /// Names a filter and an attacker both: an answer that points to a device
  /// on the local network lands here too. Platform-neutral, because iPhones
  /// see this line and Private DNS is an Android setting.
  static const String reasonDnsTamperingFix =
      'This network blocks or rewrites some lookups. Filters on ISP, school '
      'and work networks do this, and so can someone attacking the network. '
      'To avoid it, use encrypted DNS from a provider you choose (Private DNS '
      'on Android), or a VPN.';
  static const String reasonEvilTwinSuspicious =
      'Unusual access points share this name';
  static const String reasonEvilTwinSuspiciousFix =
      'Their hardware or protection settings differ. Mesh systems can do this '
      'too; if this is not your network, be careful what you sign in to.';
  static const String reasonProxyInUse = 'Traffic goes through a proxy';
  static const String reasonProxyInUseFix =
      'Whoever runs the proxy sees which sites you visit. Remove it in the '
      'Wi-Fi settings unless you set it up or your workplace requires it.';
  static const String reasonHttpsDowngrade =
      'The network answers in place of websites';
  static const String reasonHttpsDowngradeFix =
      'Sites that always send visitors on to HTTPS did not get to: something '
      'here answered for them. A downgrade attack keeps you on an unencrypted '
      'page this way, and a content filter does it too. Check for https:// '
      'before you sign in, or use a VPN.';
  static const String reasonCaptivePortal = 'Sign-in page in the way';
  static const String reasonCaptivePortalFix =
      'This network wants you to sign in first. Sign in, then scan again — '
      'until then it intercepts traffic on purpose.';
  static const String reasonEncryptionNeedsPermission =
      'Encryption could not be read';
  static const String reasonEncryptionNeedsPermissionFix =
      'Allow precise location access. This phone releases the Wi-Fi security '
      'type only with it; approximate location is not enough. Location is '
      'never stored.';
  static const String reasonEncryptionUnreadable =
      'Encryption could not be read';
  static const String reasonEncryptionUnreadableFix =
      'This device did not report the security type of the connection, so it '
      'cannot be confirmed here.';
  static const String reasonChecksBlocked = 'Some checks could not finish';
  static const String reasonChecksBlockedFix =
      'This network blocked or timed out a probe the answer depends on. Scan '
      'again; if it keeps happening, the network is filtering traffic.';
  /// The certificate dates come from the network, so the line names both
  /// explanations instead of blaming the phone.
  static const String reasonDeviceClockWrong = 'Certificates looked out of date';
  static const String reasonDeviceClockWrongFix =
      'Either this phone\'s clock is wrong or this network presents fake '
      'certificates. Set date and time to automatic, then scan again. If they '
      'were already right, do not trust this network.';
  static const String reasonVpnActive = 'VPN active';
  static const String reasonVpnActiveFix =
      'If your VPN sends traffic to a remote server, this network carries it '
      'without being able to read it.';
  static const String reasonChecksThroughVpn = 'Checks ran through the VPN';

  /// Names no check: on Android the sign-in page result can come from the
  /// Wi-Fi's own flags instead of a probe through the VPN. Never shown beside
  /// a critical finding, where turning the VPN off would only remove
  /// protection.
  static const String reasonChecksThroughVpnFix =
      'Checks that went through your VPN tested its path, not this Wi-Fi. '
      'Turn the VPN off and scan again to test the Wi-Fi itself.';

  /// The route went unread while a VPN was on, so this says "may have".
  /// Never shown beside a critical finding, like the line above.
  static const String reasonChecksMayUseVpn =
      'Checks may have gone through the VPN';
  static const String reasonChecksMayUseVpnFix =
      'A VPN is on, and SpotSafe could not tell which way the network checks '
      'went. They may have tested the VPN\'s path, not this Wi-Fi. Turn the '
      'VPN off and scan again to test the Wi-Fi itself.';
  static const String reasonChecksOffWifi = 'Checks did not use this Wi-Fi';
  static const String reasonChecksOffWifiFix =
      'Your phone is sending traffic over another network, such as mobile '
      'data, so the network checks could not test this Wi-Fi. It may have no '
      'working internet or need a sign-in. Open the Wi-Fi settings, then scan '
      'again.';

  /// Strict Private DNS: the DNS probe reached the user's own provider.
  /// Never shown beside a critical finding, where turning Private DNS off
  /// would only remove protection.
  static const String reasonDnsThroughPrivateDns =
      'This network\'s DNS was not tested';
  static const String reasonDnsThroughPrivateDnsFix =
      'Private DNS sends your lookups encrypted to the provider you chose, so '
      'this network cannot read or change them. Its own DNS server was not '
      'used. To test this network\'s DNS, turn Private DNS off and scan again.';

  /// Automatic mode only. The lookups still go to this network's DNS server,
  /// and automatic mode does not check that server's certificate, so the
  /// line promises nothing against someone who intercepts actively.
  static const String reasonPrivateDns = 'Private DNS is on';
  static const String reasonPrivateDnsFix =
      'Lookups to this network\'s DNS server are encrypted, so others on the '
      'Wi-Fi cannot read them just by listening. The server itself still can.';

  /// Shared by the personal and the 802.1X lines. Neither may say "WPA2 or
  /// WPA3": with no version reported, legacy WPA is not ruled out.
  static const String reasonVersionUndisclosed = 'WPA version not reported';
  static const String reasonPersonalVersionUndisclosedFix =
      'The link is password-protected, but the system does not say which WPA '
      'version it uses. Older, weaker WPA is not ruled out. The router\'s '
      'settings show the version.';
  static const String reasonEnterpriseVersionUndisclosedFix =
      'The link uses an 802.1X sign-in, but the system does not say which WPA '
      'version it uses. Older WPA is not ruled out. The network\'s '
      'administrator can tell you.';
  static const String reasonWps = 'WPS is switched on';
  static const String reasonWpsFix =
      'If this is your router, turn WPS off: its PIN mode can be brute-forced '
      'to reveal the Wi-Fi password.';

  // ── History ───────────────────────────────────────────────────────────────
  static const String historyTitle = 'Your Security Footprint';
  static const String historyAllConnections = 'All Connections';
  static const String historyNoDataTitle = 'No scans yet';
  static const String historyNoDataBody =
      'Scans you run appear here, with the score and the network they were '
      'taken on.';
  static const String historyIntegrityRating = 'Integrity Rating';
  static const String historyFeaturedLabel = 'Best Connection';
  static const String historyDetails = 'Details';
  static const String historyRecordedLabel = 'Recorded';
  static const String historyScoreUnavailable = 'No score recorded';
  static const String historySecurityUnavailable = 'Security type unavailable';
  static const String historyVerdictLabel = 'Verdict';

  /// Entries saved before the verdict existed recorded only a number.
  static const String historyNoVerdict = 'Score only';
  static const String historyNoVerdictDetail = 'Not recorded (older scan)';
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

  /// A scan from the last minute, or one stamped later than the device clock
  /// now reads because the clock was moved back: never "-3m ago".
  static const String historyJustNow = 'Just now';

  // ── Nearby ────────────────────────────────────────────────────────────────
  static const String nearbyTitle = 'Nearby Networks';
  static const String nearbyRefresh = 'Rescan';
  static const String nearbyScanning = 'Scanning for networks…';
  static const String nearbyEmpty = 'No access points found in range.';

  // One message per reason the list cannot be shown, because each one needs a
  // different fix. A single "needs location services" line used to blame the
  // location switch for an iPhone, a refusal and a failed scan alike.
  static const String nearbyNotOnIphone =
      'Apple does not let iPhone apps list nearby Wi-Fi networks, so this list '
      'is available on Android only.';
  static const String nearbyNotSupported =
      'This device does not support Wi-Fi scanning.';
  static const String nearbyServiceOff =
      'Location is switched off on this device, and Android lists nearby '
      'networks only while it is on. Turn it on in the system settings.';
  static const String nearbyPermissionDenied =
      'Listing nearby networks needs precise location access. Your location '
      'itself is never read or stored.';
  static const String nearbyPermissionBlocked =
      'Location access is blocked for SpotSafe. Allow it in the system '
      'settings, with precise location on, to list nearby networks.';
  static const String nearbyPreciseRequired =
      'SpotSafe has approximate location only, and Android lists nearby '
      'networks only with precise location. Turn it on in the system settings.';
  static const String nearbyStartFailed =
      'Wi-Fi scanning could not start on this device.';
  static const String nearbyScanFailed =
      'The scan could not start. Try again in a moment.';

  /// startScan() answers false without saying why. Throttling is the usual
  /// cause, so it is named as likely rather than certain.
  static const String nearbyScanThrottled =
      'Android did not start a new scan. It allows an app 4 scans every 2 '
      'minutes, so the limit may have been reached. Showing the last results '
      'the system had; try again in a moment.';
  static const String nearbySecurityUnknown = 'Unknown';
  static const String nearbyHiddenNetwork = '(Hidden network)';

  // ── Common ────────────────────────────────────────────────────────────────
  static const String retry = 'Retry';
  static const String cancel = 'Cancel';
  static const String close = 'Close';

  // ── Composed copy ─────────────────────────────────────────────────────────
  // Templates live here so the wording stays in one file even where it needs a
  // measured number in it.

  /// e.g. "5 of 6 checks passed". The denominator counts measured checks
  /// only, passes and failures: a check that could not run is neither, and an
  /// informational readout is not something that can pass.
  static String checksPassed(int passed, int total) =>
      '$passed of $total ${total == 1 ? 'check' : 'checks'} passed';

  /// Shown instead of "0 of 0 checks passed" when nothing returned a verdict.
  static const String checksNoneMeasured = 'No check returned a result';

  /// e.g. "2 checks could not be measured". Says nothing about why, because
  /// the count it is given can mix this device's limits with checks the
  /// network blocked; where the causes are known apart, use
  /// [checksNotMeasuredHere], [checksNotConfirmed], [checksNotOverWifi] and
  /// [checksBlockedByNetwork].
  static String checksUnavailableCount(int count) =>
      '$count ${count == 1 ? 'check' : 'checks'} could not be measured';

  /// e.g. "2 checks could not be measured on this device" — the platform,
  /// a permission or a setting on this phone stopped them, not the network.
  static String checksNotMeasuredHere(int count) =>
      '$count ${count == 1 ? 'check' : 'checks'} could not be measured on '
      'this device';

  /// e.g. "1 check could not be confirmed" — certificate dates that did not
  /// fit this phone's clock. The clock or the network may be at fault, so
  /// the line blames neither.
  static String checksNotConfirmed(int count) =>
      '$count ${count == 1 ? 'check' : 'checks'} could not be confirmed';

  /// e.g. "4 checks did not travel over this Wi-Fi" — they went through a
  /// VPN or over another network, so this Wi-Fi neither passed nor blocked
  /// them.
  static String checksNotOverWifi(int count) =>
      '$count ${count == 1 ? 'check' : 'checks'} did not travel over this '
      'Wi-Fi';

  /// e.g. "This network blocked 2 checks".
  static String checksBlockedByNetwork(int count) =>
      'This network blocked $count ${count == 1 ? 'check' : 'checks'}';

  /// Score coverage, e.g. "Scored on 55 of 100 points of checks".
  static String scoreCoverage(int measuredWeight, int totalWeight) =>
      'Scored on $measuredWeight of $totalWeight points of checks';

  /// e.g. "Partial — Encryption and Evil Twin could not be measured".
  static String partialScore(String unmeasuredNames) =>
      'Partial — $unmeasuredNames could not be measured';

  /// e.g. "Encryption verified but not graded: the WPA version was not
  /// reported".
  static String ungradedScore(String names) =>
      '$names verified but not graded: the WPA version was not reported';

  /// e.g. "Counted as zero — this network blocked DNS Integrity and TLS
  /// Certificate". Says what happened to the score without a band word: the
  /// verdict, not the score, says whether the network is secure.
  static String blockedScore(String blockedNames) =>
      'Counted as zero — this network blocked $blockedNames';

  /// e.g. "Not scored — did not use this Wi-Fi: DNS Integrity, TLS
  /// Certificate". These probes went through a VPN or over another network,
  /// so they are neither counted as zero nor listed as unmeasurable here.
  static String notOverWifiScore(String names) =>
      'Not scored — did not use this Wi-Fi: $names';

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

  /// e.g. "Measured Dec 11, 2026 at 2:03 PM", from the result's own
  /// timestamp. The date is part of it because a result can outlive its day.
  static String measuredAt(String when) => 'Measured $when';

  /// e.g. "12 networks found".
  static String nearbyFoundCount(int count) =>
      '$count ${count == 1 ? 'network' : 'networks'} found';

  /// e.g. "Updated 14:03:27".
  static String nearbyUpdatedAt(String time) => 'Updated $time';

  /// e.g. "The scan did not report back within 10 seconds. …". The number
  /// comes from the page's own timeout, so the copy cannot drift from it.
  static String nearbyScanTimedOut(int seconds) =>
      'The scan did not report back within $seconds seconds. Showing the last '
      'results the system had; try again in a moment.';

  /// Trend wording in score points, which is what was actually measured — not
  /// a percentage of anything.
  static String historyTrendUp(int points) =>
      '+$points pts vs earlier scans';

  static String historyTrendDown(int points) =>
      '-$points pts vs earlier scans';

  /// e.g. "Average of 3 scored scans". Counts only the scans the average was
  /// taken over: the list below also shows scans that recorded no score.
  static String historyAverageOfScored(int count) =>
      'Average of $count scored ${count == 1 ? 'scan' : 'scans'}';

  /// e.g. "5m ago", for a scan from the last hour.
  static String historyMinutesAgo(int minutes) => '${minutes}m ago';

  /// e.g. "3h ago", for a scan from the last day.
  static String historyHoursAgo(int hours) => '${hours}h ago';

  /// e.g. "Dec 11, 2026 at 2:03 PM"; both parts arrive already formatted for
  /// the device's locale.
  static String historyRecordedAt(String date, String time) => '$date at $time';

  /// Non-fatal warning shown after a successful scan whose entry would not save.
  static String historySaveFailed(String reason) =>
      'This scan could not be added to history: $reason';
}
