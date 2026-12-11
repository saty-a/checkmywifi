# SpotSafe (CheckMyWifi) presentation audit

Date: 10 December 2026. This was a read-only review: no source file was edited and nothing was built or run. The only file written is this one.

Scope: `lib/features/security_report/**`, `lib/features/wifi_scan/presentation/**`, `lib/features/history/**`, `lib/features/onboarding/**`, `lib/core/common/widgets/**`, `lib/core/constants/app_strings.dart`, `lib/core/constants/app_colors.dart`, `lib/core/config/router/app_router.dart` and `lib/main.dart`. Data-layer, native and plist files were read only where a presentation problem starts there.

## About the line numbers

Another agent was editing the working tree during this audit. It was adding the verdict, the proxy check, ungraded encryption and the new `WifiInfo` fields. Line numbers therefore come from two sources:

- Files that agent was editing cite the working tree as it stood at about 23:50 on 10 December 2026. These are `dashboard_page.dart`, `security_report_page.dart`, `security_insight_card.dart`, `check_display_info.dart`, `check_bento_card.dart`, `score_circle_widget.dart`, `security_tier_palette.dart`, `app_strings.dart`, `wifi_scan_service.dart`, `wifi_scan_repository_impl.dart` and the new verdict files. They will shift as that work continues.
- All other files had no uncommitted changes, so for them the working tree and HEAD (`4ddab13`) are the same.

## Already known (not repeated here)

- The `CupertinoPageTransitionsBuilder` import (already fixed in the working tree).
- `Runner.entitlements` is not referenced by `CODE_SIGN_ENTITLEMENTS`.
- The `AppColors.scoreLabel` bands (above 70 reads "Safe"), which let WEP (73) or a rejected TLS certificate (85) read "Safe".

## Summary

There is one blocker (F01), 12 major findings (F02–F13), 10 minor findings (F14–F23) and 15 copy problems (C01–C15), plus a change map for the four planned features. Fix these first:

1. **F01.** On Android 12 and older, the permission gate requires "Nearby Wi-Fi devices". That permission does not exist before Android 13, so it is always denied and no dialog ever appears.
2. **F02, F03.** The app re-prompts for permission straight after onboarding, and onboarding erases a fresh denial. Both push Android users into a permanent denial.
3. **F06, F07, F09.** The dashboard hero now shows the verdict, but the insight card, the report header badge and the whole History tab still colour and label results by score band. The same scan can read "Not secure" on one screen and "Safe" on the next.
4. **F12.** Neither native half of the new `com.sun2.checkmywifi/connection` channel exists. In the current build the proxy check, Private DNS, the negotiated security type (including the iOS 15+ plan) and OS VPN detection all fall back to "unknown".

## Blocker

### F01. "Grant Permission" does nothing on Android 12 and older

- **Where:** `lib/features/wifi_scan/data/datasources/permission_handler_scan_gate.dart:22-25`. The same mistake is in `lib/features/wifi_scan/presentation/pages/nearby_page.dart:39-60` and `lib/features/onboarding/presentation/widgets/onboarding_step_permission.dart:52-55`.
- **Problem:** `_required` adds `ScanPermissionKind.nearbyWifiDevices` on every Android version, although the class comment says Android 13+. In permission_handler_android 12.1.0, `Permission.nearbyWifiDevices` on SDK below 33 has no manifest names. `status` therefore returns `denied`, and `request()` returns `denied` without showing a dialog. As a result, `read()` and `request()` never report granted on Android 12 and older.
- **What the user sees (Android 11 phone):**
  - The user allows location in onboarding, and onboarding says "Location access granted".
  - The dashboard shows the permission notice anyway. Tapping "Grant Permission" shows no dialog and nothing changes.
  - `WifiScanService._readRadio` (working tree, lines 135-157) skips the radio scan. The verdict reads "Could not confirm it is secure", with the reason "Encryption could not be read — Allow location access", which the user already did.
  - The evil-twin check never runs.
  - The Nearby page always says "Location access is needed to list nearby networks".
  - On Android 12, only the negotiated security type (once F12 is fixed) can rescue the encryption check.
- **Fix:** Require `nearbyWifiDevices` only when `SDK_INT >= 33`, in the gate, the Nearby page and onboarding. Alternatively drop it, because the gate's own comment says `wifi_scan` gates on location only. Add a gate test for each SDK level.

## Major

### F02. The dashboard prompts for permission again right after onboarding

- **Where:** `lib/features/wifi_scan/presentation/pages/dashboard_page.dart:44-46`.
- **Problem:** `initState` dispatches `WifiScanPermissionRequested` whenever the bloc is still `WifiScanInitial`. That is every cold start, including the one straight after onboarding step 4 has already asked. It also happens after the user chose "Continue Without It"; the comment in `onboarding_bloc.dart:66-70` says the dashboard asks for itself.
- **What the user sees:** The user denies in onboarding, and the system dialog appears again the moment the dashboard opens. On Android 11 and later, a second denial is permanent, so from then on only the Settings app can fix it.
- **Fix:** Dispatch `WifiScanStarted` (read-only) in `initState`. Keep `request()` behind the permission notice's button only.

### F03. Onboarding erases a fresh denial and invites a second, permanent one

- **Where:** `lib/features/onboarding/presentation/widgets/onboarding_step_permission.dart:71-93`.
- **Problem:** When the app resumes, the page calls `_readStatus()`, and `_readStatus()` maps `PermissionStatus.denied` to "not requested". On Android the permission dialog pauses and resumes the activity, so this runs right after the user taps "Don't allow". It wipes the "Location access denied" message, and the grant button comes back.
- **What the user sees:** The user denies, and the screen silently offers "Allow Location Access" again. A second tap followed by a denial makes the denial permanent.
- **Fix:** Remember that the app asked during this session. On resume, only move to a more informative state (to granted or permanently denied); never move a fresh denial back to "not requested". `shouldShowRequestRationale` can tell the two apart.

### F04. Approximate location reports "granted" while the radio checks are skipped

- **Where:** `lib/features/wifi_scan/presentation/bloc/wifi_scan_bloc.dart:62-66`, with `lib/features/wifi_scan/data/datasources/permission_handler_scan_gate.dart:59-72` and `87-88`.
- **Problem:** permission_handler_android requests COARSE and then FINE location, and `request()` returns the first (COARSE) result. When the user picks "Approximate", `request()` says granted while `status` says denied. The bloc stores the "granted" from `request()` in the state. `WifiScanService` then calls `read()` again (working tree, line 135), gets denied, and skips the radio. `ScanPermission` has no state for reduced accuracy.
- **What the user sees (Android 12 or later, "Approximate" chosen):** No permission notice appears, yet the encryption and evil-twin checks are unavailable. The verdict tells the user to "Allow location access", which they believe they did, and nothing explains that Precise location is needed. iOS 15+ will hit the same wall: `NEHotspotNetwork` needs precise location.
- **Fix:** After `request()`, call `read()` and use that result. Add a `ScanPermissionProblem.approximate` state (FINE denied while COARSE is granted, or iOS `accuracyAuthorization == reduced`), with copy that says "Turn on Precise location".

### F05. A throttled scan leaves the Nearby spinner running forever

- **Where:** `lib/features/wifi_scan/presentation/pages/nearby_page.dart:99-103` and `62-92`.
- **Problem:**
  - `_refresh` sets `_isRefreshing = true` and ignores the result of `startScan()`. Android allows four foreground scans every two minutes. A throttled or failed scan never sends a stream event, because the plugin emits only when `EXTRA_RESULTS_UPDATED` is true. So nothing ever resets the flag.
  - `_startRealtime` has no try/catch.
- **What the user sees:** The fifth "Rescan" tap within two minutes spins forever, and the button stays disabled until the page is closed. A platform exception in `_startRealtime` leaves a spinner with no retry.
- **Fix:** If `startScan()` returns false, reset the flag and explain the limit. Add a timeout of about 10 seconds that resets the flag. Wrap `_startRealtime` in try/catch and show an error state with a Retry button.

### F06. The insight card contradicts the verdict hero

- **Where:** `lib/features/wifi_scan/presentation/widgets/security_insight_card.dart:32-36` (also `80-89` and `137-146`).
- **Problem:** The hero ring now takes the verdict's colour. The "What Was Measured" card directly below it still takes its border, shield icon, badge and "View Report" link colour from `AppColors.scoreColor(score)`. A partial score (encryption not measured) is not treated as uncertain here either.
- **What the user sees:**
  - A network with a rejected TLS certificate scores 85. The ring is red and the card says "This Wi-Fi is not secure", but the card underneath is green with a green "5 of 6 checks passed".
  - An iPhone on an open café hotspot scores 100 with encryption unmeasured, and gets a green card.
- **Fix:** Take the accent from `VerdictCopy.color(scanResult.verdict.level)`, and use neutral when there is no score.

### F07. History labels every scan from the score band and cannot show the verdict

- **Where:**
  - `lib/features/history/presentation/widgets/history_list_item.dart:23-27` and `79-98`
  - `lib/features/history/presentation/pages/history_page.dart:177-209`, `286`, `347` and `373-376`
  - `lib/features/history/presentation/widgets/trend_gauge_widget.dart:64-67`
  - `lib/features/wifi_scan/presentation/bloc/wifi_scan_bloc.dart:117-131`
- **Problem:** `ScanHistoryEntry` stores no verdict and no inconclusive, partial or ungraded flag. Every row, the featured card, the detail sheet and the average gauge therefore colour and label the scan "Safe", "Risky" or "Dangerous" from its score. "Best Connection" is simply the highest score.
- **What the user sees:**
  - The dashboard says "Not secure" (TLS intercepted, 85). History shows "85 Safe" in green, and that scan can become the starred "Best Connection".
  - An iPhone scan with encryption unmeasured shows "100 Safe".
  - A scan the dashboard called inconclusive shows "Safe".
  - A scan taken on mobile data, which slips past the off-Wi-Fi check while F12 is open, shows "Unknown network · 100 Safe".
- **Fix:** Persist the verdict level and reason codes, and show a `VerdictChip`. Show legacy entries that have no verdict as neutral "Not recorded". Pick "Best Connection" among secure verdicts only. Leave partial, inconclusive and legacy entries out of the average and the trend, or label them.

### F08. Legacy history rows keep scores built from fabricated data

- **Where:** `lib/features/history/data/models/scan_history_model.dart:53` (compare lines 49-52).
- **Problem:** Rows written by the old build with a fabricated SSID and the security type "WPA2/WPA3" are recognised, and those two fields are set to null. Their score, computed from fabricated passes, is kept.
- **What the user sees:** After upgrading, old rows show green "Safe 9x" scores. They also feed the average, the trend and "Best Connection", although nothing was ever measured.
- **Fix:** When the fabricated markers are detected, also set the score to null and the check counts to zero.

### F09. The report header badge is green whenever nothing failed outright

- **Where:** `lib/features/security_report/presentation/pages/security_report_page.dart:387-392`.
- **Problem:** "n of m checks passed" is green whenever `failedCount == 0`, however many checks were blocked or unavailable. It also turns red for a latency failure, which the verdict ignores as a quality issue.
- **What the user sees:**
  - A network that blocks the DNS, TLS and portal probes, with unreadable encryption, shows a green "0 of 6 checks passed" right under "Could not confirm it is secure".
  - A secure network with a slow connection shows a red badge.
- **Fix:** Colour the badge from the verdict. Alternatively use red when a check failed, neutral when one was unavailable, and green only when everything passed, leaving latency out.

### F10. A false "VPN active" puts green "your traffic is protected" copy on an unsafe network

- **Where:**
  - `lib/features/wifi_scan/presentation/widgets/verdict_card.dart:61-78`
  - `lib/core/constants/app_strings.dart:283-285` and `351-354`
  - Root cause: `lib/features/wifi_scan/data/datasources/network_probe_service.dart:62` and `lib/features/wifi_scan/data/datasources/wifi_scan_service.dart:741-745` (working tree)
- **Problem:** "VPN active" is decided by interface-name prefixes (`tun`, `utun`, `ppp`, `ipsec`, `tap`, `wg`) on an interface with a routable address. `mergeVpnEvidence` keeps `present: true` even when the OS explicitly reports no VPN. Two common cases match:
  - Android Wi-Fi Calling (IWLAN), which runs over `ipsec` tunnel interfaces.
  - Local VPN-API filters (NetGuard, Blokada, AdGuard in local mode). These are `tun` VPNs whose traffic still leaves over the Wi-Fi.

  The verdict card then says in green: "Your VPN is on, so your traffic travels through its encrypted tunnel instead of over this network in the clear". The reason line adds "The network checks measured that tunnel rather than the bare Wi-Fi".
- **What the user sees:** Open café Wi-Fi, Wi-Fi Calling on, no VPN. The card reads "This Wi-Fi is not secure" followed by a green line saying the traffic is protected. The report badge (`security_report_page.dart:412-413`) and the dashboard VPN button (`action_buttons_row.dart:87-89`) are green too.
- **Fix:** Whenever the OS reports VPN state, trust it. Drop `ipsec` from the Android prefixes. Show the mitigation line only when the OS confirms a VPN on the default network, and word it conditionally, for example "If your VPN sends all traffic through a remote server…".

### F11. A warning can hide unmeasured encryption, and the copy then claims nothing exposes the traffic

- **Where:** `lib/features/wifi_scan/domain/usecases/evaluate_security_verdict.dart:211-216` and `lib/core/constants/app_strings.dart:275-277`.
- **Problem:** Warnings outrank unknowns. A scan where encryption could not be read but any warning exists (a proxy, DNS filtering, or an odd access point) gets "caution". The caution body says "Nothing here exposes your traffic outright", which is unsupported when encryption was never measured. Likewise, a captive portal plus a warning gives "inconclusive", whose body says "Nothing alarming was found".
- **What the user sees:** An Android 11 phone (F01) on an open network with a workplace PAC proxy shows "Use this Wi-Fi with caution — Nothing here exposes your traffic outright", while every byte goes over the air in the clear.
- **Fix:** If a required check is unknown, make the level inconclusive and keep the warnings as reasons. Alternatively, use a caution body that does not claim exposure was ruled out.

### F12. The native connection reader is missing on both platforms

- **Where:** `lib/features/wifi_scan/data/datasources/connection_reader.dart:24-25` and `49-51`, `ios/Runner/AppDelegate.swift:13-15`, and `android/app/src/main/kotlin/com/sun2/checkmywifi/MainActivity.kt:23-29`.
- **Problem:** `ConnectionReader` calls `MethodChannel('com.sun2.checkmywifi/connection')`. Its comment says the native halves live in `ConnectionReader.kt` and `AppDelegate.swift`, but neither exists. `ConnectionReader.kt` is absent, `MainActivity` registers only `system_settings`, and `AppDelegate` registers only the generated plugins. Every read therefore ends in `MissingPluginException` and an empty snapshot.
- **What the user sees (any device on this build):**
  - The proxy check always says "could not be read on this device".
  - Private DNS is never reported.
  - `securitySource` is never "negotiated". iOS still cannot read the security type, so every iPhone verdict is "Could not confirm it is secure".
  - The OS VPN signal is missing, which makes F10 worse.
  - `onWifi` is null, so the off-Wi-Fi check falls back to the IP address. On Android 12 and later that IP belongs to the mobile network, so a phone on mobile data is scanned as if it were on Wi-Fi.
- **Fix:**
  - **Android:** read `LinkProperties.getHttpProxy()`, `isPrivateDnsActive()` and `getPrivateDnsServerName()`, `WifiInfo.getCurrentSecurityType()` (API 31+), `TRANSPORT_VPN`, `TRANSPORT_WIFI` and `NET_CAPABILITY_CAPTIVE_PORTAL`.
  - **iOS:** register the channel in `didInitializeImplicitFlutterEngine`, then read `NEHotspotNetwork.fetchCurrent` (`securityType` on iOS 15+; needs the Wi-Fi-info entitlement and precise location), `CFNetworkCopySystemProxySettings` and `NWPathMonitor`.

### F13. False privacy claim in onboarding

- **Where:** `lib/core/constants/app_strings.dart:44-48` (`onboarding4Body`).
- **Problem:** The text says "nothing leaves your device", but the checks contact `connectivitycheck.gstatic.com`, `clients3.google.com`, `captive.apple.com` and `cp.cloudflare.com` (see the ATS exceptions at `ios/Runner/Info.plist:33-52`), `one.one.one.one` and other test hosts. The body also begins "Android only releases…" and is shown on iPhone too.
- **What the user sees:** Every user reads a privacy promise the app does not keep. That is a store-policy risk.
- **Fix:** Use platform-specific copy, and say that location and network names never leave the device while the checks do contact public test servers.

## Minor

### F14. Exceptions in the scan bloc can strand "Scanning…", and scans run in parallel

- **Where:** `lib/features/wifi_scan/presentation/bloc/wifi_scan_bloc.dart:53-66` and `dashboard_page.dart:326`.
- **Problem:**
  - There is no try/catch around `_permissions.read()` or `request()`. permission_handler throws "A request for permissions is already running", and it can also throw when the activity is detached.
  - The default concurrent transformer lets pull-to-refresh start a second full scan while one is running. An older result can then land last and overwrite a newer one.
- **What the user sees:** If the only running handler throws, the state stays `WifiScanInProgress`. With no earlier result, `_ScanningView` has no Retry button, so the user is stuck.
- **Fix:** Catch the exceptions and fall back to `read()`. Use `droppable()` or `restartable()` from bloc_concurrency. Disable `RefreshIndicator` while a scan is running.

### F15. Check counts disagree between screens and blame the device for network blocks

- **Where:** `security_insight_card.dart:80-83` and `110-117`, `security_report_page.dart:387-388`, `history_list_item.dart:117-118`, `history_page.dart:395-404`, and `app_strings.dart:419-422`.
- **Problem:**
  - The dashboard and the report divide by `gradedCount`, which includes unavailable checks. History divides by `checksMeasured`, which leaves them out. The same scan reads "4 of 6" on the dashboard and "4 of 4" in History.
  - `checksUnavailableCount` says "could not be measured on this device", but it also counts checks that the network blocked.
- **Fix:** Use one definition everywhere: passed out of measured, plus separate counts for "not measured on this device" and "blocked by this network". Persist the blocked count separately.

### F16. Tile colours ignore severity and partial credit

- **Where:** `security_insight_card.dart:188-206` and `245-255`, and `onboarding_step_secure_connection.dart:58-70`.
- **Problem:**
  - `_CheckRow` paints any failed DNS check red "Action needed", even when the verdict calls it a warning; the report's bento card shows it amber.
  - `_MeasurementLine` paints every pass green. That includes Enhanced Open, which the verdict lists as a warning, and partial-credit WPA2, which the report shows as amber "Partial credit".
  - The onboarding key shows WEP amber, while the rest of the app shows it red. It also shows WPA2-PSK green.
- **Fix:** Use one shared colour helper that takes severity, partial credit and the verdict reasons into account.

### F17. System back from Reports or History closes the app

- **Where:** `lib/core/config/router/app_router.dart:135-142`.
- **Problem:** `PopScope(canPop: index == 0)` in the shell is never consulted on go_router 13.2.5. When the root navigator cannot pop, `popRoute` returns false and the app exits. The bug was fixed upstream in go_router 14.6.1.
- **Fix:** Upgrade go_router to 14.6.1 or later, or handle back in the shell with a `BackButtonListener`.

### F18. The Nearby page has no resume re-check and prompts pointlessly on iPhone

- **Where:** `nearby_page.dart:181-183`, `39-60` and `69-71`.
- **Problem:**
  - The permission-denied state offers only `openAppSettings` and never re-checks when the app resumes. After granting in Settings, the user returns to the same screen.
  - Every visit asks again.
  - On iPhone the page asks for location for a feature Apple does not allow. Retry can never succeed there.
- **Fix:** Re-check on resume. On iOS, show "not available on iPhone" straight away, without the prompt.

### F19. Clearing history keeps the two-minute duplicate filter

- **Where:** `history_bloc.dart:37-45` and `wifi_scan_bloc.dart:101-115`.
- **Problem:** After "Clear history", a rescan of the same network within two minutes is not saved, so History stays empty after "Scan Again".
- **Fix:** Reset `_lastPersistedKey` when history is cleared.

### F20. History reloads twice and flashes a full-screen spinner

- **Where:** `history_page.dart:40-45` and `app_router.dart:56-61`.
- **Problem:** Both the shell listener and the page listener reload history. The reload replaces the `RefreshIndicator` list with a full-screen spinner.
- **Fix:** Keep one listener, and keep the list on screen while it reloads.

### F21. History shows broken times

- **Where:** `history_list_item.dart:130-136` and `history_page.dart:405-406`.
- **Problem:** The row shows a negative "-3m ago" after the clock moves back. The detail sheet prints the raw `DateTime.toString()`, for example "2026-12-10 23:47:23.123456".
- **Fix:** Clamp the difference to "just now", and format the date with `DateFormat`.

### F22. Grammar breaks when two permissions are missing

- **Where:** `permission_notice.dart:28` and `app_strings.dart:91-98`.
- **Problem:** The names are joined with " and " in front of singular verbs, which produces "Location and Nearby Wi-Fi devices is blocked" and "… was not granted".
- **Fix:** Use plural verbs when two names are listed.

### F23. The secure verdict's body contradicts the VPN reason

- **Where:** `app_strings.dart:273-274` and `evaluate_security_verdict.dart:176-182`.
- **Problem:** With a real VPN on, the secure body says "Encryption, certificates and DNS all checked out on this network". The VPN reason underneath says those checks measured the tunnel, not the Wi-Fi.
- **Fix:** Add a VPN-specific secure body.

## Copy that is or will become false

| ID | Where | Problem | Fix |
| --- | --- | --- | --- |
| C01 | `ios/Runner/Info.plist:55-56` | `NSLocalNetworkUsageDescription` says SpotSafe measures the round-trip time to your router. The latency probe connects to `one.one.one.one:443`, and nothing contacts a LAN address. | Remove the key, or describe a real local-network use. |
| C02 | `ios/Runner/Info.plist:57-58`, `59-60` and `10` | The "Always" text promises to "analyze nearby WiFi networks", which iOS does not allow, and the app never requests Always. The "When In Use" text mentions only the network name; it must also cover the security type and precise location for `NEHotspotNetwork`. `CFBundleDisplayName` is "Checkmywifi", while every screen says SpotSafe. | Rewrite all three, and add `NSLocationTemporaryUsageDescriptionDictionary`. |
| C03 | `app_strings.dart:28-33` | `onboarding2Body` says "Apple does not expose this on iPhone". That becomes false once `NEHotspotNetwork.securityType` is read. It also calls advertised capabilities "the real security type". | Name the source: the system for Android 12+ and iOS 15+, the advertised capabilities otherwise. |
| C04 | `app_strings.dart:36-42` | "Seven checks", but the proxy check makes eight, and the list leaves it out. | Update the count and the list. |
| C05 | `app_strings.dart:50-52`, `66-68` and `71-74` | `onboarding4Granted` is false on Android 12 and older (F01), with approximate location (F04), and on iOS before 15. The "Why" text and `permissionBody` are Android-only but are shown on iPhone. | Make them platform-aware. |
| C06 | `app_strings.dart:153-155` | The iOS VPN path "Settings › General › VPN" is out of date. | Use "Settings › General › VPN & Device Management". |
| C07 | `app_strings.dart:207-210` | `reportFixEvilTwin` asserts "they are not one router". The heuristic also trips on same-vendor mesh or tri-band access points, which the verdict already calls "suspicious". | Give each severity its own fix text. |
| C08 | `app_strings.dart:397-401` | `nearbyUnsupported` is shown for every non-yes `canStartScan` result and blames location services. `nearbyPermissionDenied` says "Location" when only Nearby devices was refused. | Write one message for each `CanStartScan` value. |
| C09 | `app_strings.dart:419-422` | "could not be measured on this device" also counts checks the network blocked. | Say "could not be measured", and split the counts (F15). |
| C10 | `app_strings.dart:335-337` | "(and Precise Location on iPhone)": Android 12+ has the same Precise switch. On Android 12 and older, the advice cannot help (F01). | "Allow precise location access." |
| C11 | `app_strings.dart:280-282` | The inconclusive body says "a check … could not run", but the same body is used when the portal check ran and found a portal. | Add a portal-specific body. |
| C12 | `app_strings.dart:199-201` | "not with the strongest scheme it could use": the app cannot know what the router supports. | "WPA3 earns full weight; this network uses WPA2." |
| C13 | `app_strings.dart:23-26` | "never counted as safe" is contradicted by History (F07) and the insight card (F06). | Becomes true once those two follow the verdict. |
| C14 | `wifi_scan_service.dart:25-28` | `_kPermissionDeniedReason` says "Location permission denied" even when location is granted (F01, F04). | Build the reason from `ScanPermission.missing` and `problem`. |
| C15 | `wifi_scan_repository_impl.dart:57-60` | The timeout message says "This network accepted the connections but never answered them". A stalled platform channel times out the same way. | State the timeout only. |

## Change map for the planned features

"Done" means the change is already in the working tree; "To do" means it is still needed.

### (a) Verdict (secure, caution, not secure, inconclusive) as the headline answer

- **Done:**
  - `security_verdict.dart:12`: the enum, reasons and tones.
  - `evaluate_security_verdict.dart:31`: the evaluator. Its level order still needs the F11 fix at lines 211-216.
  - `scan_result.dart:95`: the required `verdict`.
  - `wifi_scan_repository_impl.dart:49`: the verdict is computed.
  - `dashboard_page.dart:371-399`: the ring colour, `VerdictChip` and `VerdictCard`.
  - `security_report_page.dart:260-273`: the card and the ring colour.
  - `verdict_copy.dart` and `verdict_card.dart`.
- **To do:**
  - `test/features/wifi_scan/wifi_scan_bloc_test.dart:39`: `ScanResult(...)` lacks the required `verdict`, so the test no longer compiles.
  - `security_insight_card.dart:32`: take the accent from the verdict. At `245`, colour `_CheckRow` by severity.
  - `security_report_page.dart:387`: colour the header badge from the verdict.
  - `score_circle_widget.dart:8-13` and `82`: the doc still describes band colours, and the fallback `AppColors.scoreColor`. Make `color` required or default it to neutral.
  - `app_colors.dart:43-54`: retire `scoreLabel` as a verdict, and keep `scoreColor` for the secondary number only.
  - `scan_history_entry.dart:10-69`: add a nullable `verdictLevel`, reason codes and the inconclusive, partial and ungraded flags.
  - `scan_history_model.dart:37-96`: JSON and entity mapping for the new fields, and null the legacy score at `53`.
  - `wifi_scan_bloc.dart:117-131`: write the verdict into the history entry.
  - `history_list_item.dart:23-27` and `79-98`: use `VerdictChip`, and show legacy rows as neutral.
  - `history_page.dart:177-209` (stats), `286` and `347` (featured card), and `373-376` (detail sheet).
  - `trend_gauge_widget.dart:64-67`: make the average ring neutral.
  - `onboarding_step_safety_score.dart:18`, `23` and `49-65`: teach the verdict levels instead of the Safe/Risky/Dangerous bands.
  - `app_strings.dart`:
    - `22-26` (onboarding 1) and `374-376` (history labels).
    - `243-245`: `scoreInconclusive` is no longer used by the dashboard.
    - `273-285`: F11, F23 and C11.
  - `test/features/history/history_bloc_test.dart:22` and `get_scan_history_usecase_test.dart:17`: update these if the entry gains required parameters.

### (b) New `SecurityCheckKind.proxy`

- **Done:**
  - `security_check.dart:8-22`: the enum value.
  - `calculate_security_score_usecase.dart:110`: weight 0.
  - `check_display_info.dart`: `nameOf` at 192, `_iconFor` at 203, `_fixFor` at 214, `statusLabel` at 138-144, `guidance` at 186-187 and `isCaution` at 114-120.
  - `dashboard_page.dart:198-206`: `_kindLabel`.
  - `check_bento_card.dart:23-36`.
  - `security_insight_card.dart:199-201`.
  - `evaluate_security_verdict.dart:146-149`.
  - `wifi_scan_service.dart:117` and `757-797`.
  - `app_strings.dart:180`, `225-228`, `259-260` and `325-328`.
  - These are all the exhaustive switches over `SecurityCheckKind` in `lib/`.
- **To do:**
  - `calculate_security_score_usecase.dart:201-204`: kinds that were never emitted are added to `unmeasured`, including weight-0 kinds. A missing proxy check therefore makes the score read "Partial — Proxy could not be measured". Skip weight-0 kinds.
  - The native halves (F12): `MainActivity.kt:23` (or a new `ConnectionReader.kt`) and `AppDelegate.swift:13`.
  - `app_strings.dart:36-42`: change "Seven checks" and add Proxy to the list.
  - `test/features/wifi_scan/calculate_security_score_usecase_test.dart:55`, `305` and `312`: expectations derived from `SecurityCheckKind.values`.
  - `security_report_page.dart:478-504`: add a proxy row to `_NetworkFacts`.

### (c) Ungraded encryption (encrypted, grade unknown)

- **Done:**
  - `wifi_info.dart:19`: `WifiSecurityTier.personal`.
  - `security_check.dart:90`: `ungraded`.
  - `scan_result.dart:57`: `SecurityScore.ungraded`.
  - `calculate_security_score_usecase.dart:119`, `137` and `159-164`.
  - `check_display_info.dart:131-135`, `158-160` and `174-178`.
  - `security_tier_palette.dart:25-27`.
  - `dashboard_page.dart:419-431`.
  - `security_report_page.dart:443-446`.
  - `evaluate_security_verdict.dart:87-92`.
- **To do:**
  - `network_stats_card.dart:36-41` and `153-163`: the Security tile and cipher colour for `personal`, where the cipher is null.
  - `app_strings.dart:28-33` and `199-201`: copy.
  - `onboarding_step_secure_connection.dart:42-82` (optional): a key row for "WPA Personal (version not reported)".
  - Platform work: on iOS the `personal` result exists only once F12's `NEHotspotNetwork` read is implemented.

### (d) New `WifiInfo` fields: security source, Private DNS, proxy and WPS

- **Done:** `wifi_info.dart:28-41` (`SecuritySource`), `54` and `63-65` (`securitySource`, `wpsAdvertised`, `privateDnsActive`, `privateDnsServer`), `evaluate_security_verdict.dart:183-192`.
- **Two gaps against the plan:**
  - There is no `proxy` field on `WifiInfo`. The proxy is modelled only as a check.
  - The field is named `wpsAdvertised`, not `wpsEnabled`.

  Decide and document both.
- **To do:**
  - `network_stats_card.dart:36-41`: show the source on the Security tile. At `97-121`, add WPS, Private DNS and proxy rows.
  - `security_report_page.dart:359-361`: show the source on the security line. At `478-504`, add the same rows to `_NetworkFacts`.
  - `app_strings.dart:119-137`: new labels and values.
  - `wifi_scan_bloc.dart:117-131` (optional): persist the source.
  - `ios/Runner/Info.plist:59-60`: purpose text and the temporary precise-location key.
  - `permission_handler_scan_gate.dart:87-88` and `permission_notice.dart:34-40`: the reduced-accuracy state (F04).
  - The native halves (F12).
