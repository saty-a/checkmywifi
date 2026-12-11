# Verification of the presentation audit ([`../2026-12-10-presentation/README.md`](../2026-12-10-presentation/README.md))

Date: 11 December 2026, about 00:00–00:16 IST. This was a read-only check of the 38 findings (F01–F23, C01–C15) in the presentation audit. No source file was edited. The only file written is this README, because it was asked for.

## Baseline and method

- **Baseline: the working tree, not HEAD (`4ddab13`).** Another session was editing the working tree while this check ran. These files changed while they were being read: `evaluate_security_verdict.dart`, `security_verdict.dart`, `verdict_copy.dart`, `connection_reader.dart`, `connection_snapshot.dart`, `wifi_scan_service.dart`, `ConnectionReader.kt`, `MainActivity.kt` and `AppDelegate.swift`. The verdicts describe the tree as it stood at **00:15 IST**. Line numbers are from that snapshot, and they will move.
- **Plugin behaviour was checked in the pub-cache sources:**
  - permission_handler_android 12.1.0: `PermissionUtils.getManifestNames`, plus `PermissionManager.determinePermissionStatus`, `requestPermissions` and `onRequestPermissionsResult`.
  - wifi_scan 0.4.1+2: `WifiScanPlugin.kt` and `lib/wifi_scan.dart`.
  - go_router: `delegate.dart` `popRoute` in 13.2.5 (the locked version) against 14.8.1, and the 14.6.1 CHANGELOG entry.
- **How a verdict was decided:**
  - **Real** means the failure happens with the current code. When only part of a finding still holds, it is marked real and the out-of-date part is named.
  - **Not real** means the core defect is gone (fixed in the working tree), was misread, or cannot happen. Any small leftover is named, so it can still be cleaned up.

## Summary

27 real and 11 not real.

| ID | Real? | One-line reason |
|----|-------|-----------------|
| F01 | **Yes** | `nearbyWifiDevices` is required on every Android version. Below API 33 the plugin finds no manifest name for it, so it always reports denied and shows no dialog |
| F02 | **Yes** | Dashboard `initState` still fires `WifiScanPermissionRequested` on every cold start |
| F03 | **Yes** | The re-read on resume turns a fresh denial into "not requested" and hides the denial message |
| F04 | **Yes** (partly out of date) | `request()` reports granted for Approximate while `read()` reports denied. The encryption part of the scenario is out of date |
| F05 | **Yes** | A throttled `startScan()` is ignored, and the plugin emits only when results were updated |
| F06 | No | Fixed: the insight card now uses the verdict colour |
| F07 | No | Fixed: History stores the verdict and shows it. One leftover: the average ring |
| F08 | **Yes** (partly) | Scores from old fabricated rows still feed the average, the trend and Best Connection |
| F09 | **Yes** | The report badge is green whenever nothing failed, and red on a latency failure |
| F10 | **Yes** (partly) | The Wi-Fi calling case is fixed. Local VPN filters still get the green "encrypted tunnel" line |
| F11 | No | Fixed during this check: unknowns now outrank warnings |
| F12 | No | Both native halves exist and are registered |
| F13 | No | The onboarding text was rewritten and the false claim is gone |
| F14 | **Yes** (minor) | The permission calls have no try/catch, and pull-to-refresh can start a second scan in parallel |
| F15 | **Yes** | The dashboard and report divide by graded checks, History by measured checks. "On this device" also counts checks the network blocked |
| F16 | **Yes** | The DNS tile turns red on a warning, every pass shows green, and the onboarding key shows WEP amber |
| F17 | **Yes** | go_router 13.2.5 `popRoute` never consults `PopScope`, so back exits the app from any tab but Home |
| F18 | **Yes** | Nearby never re-checks the permission on resume, offers only Settings, and on iOS Retry can never succeed |
| F19 | **Yes** | Clearing history leaves the 2-minute duplicate filter in place |
| F20 | No | Mostly mis-traced. Only a cosmetic flicker is left |
| F21 | **Yes** (minor) | Relative dates can go negative, and the detail sheet prints a raw `DateTime` |
| F22 | **Yes** (minor) | Two permission names are joined with "and" in front of a singular verb |
| F23 | **Yes** | The "secure" body contradicts the new "checks ran through the VPN" reason |
| C01 | No | `NSLocalNetworkUsageDescription` has been removed |
| C02 | **Yes** (partly) | The display name is still "Checkmywifi". The location strings are fixed |
| C03 | No | `onboarding2Body` was rewritten, and the app's minimum is iOS 15 |
| C04 | No | No count any more, and Proxy is listed (8 checks) |
| C05 | **Yes** (partly) | `onboarding4Granted` still over-claims. The Why and permission bodies are fixed |
| C06 | **Yes** (nit) | The iOS 15+ menu is called "VPN & Device Management" |
| C07 | **Yes** | The evil-twin fix text says "not one router" even for warning-level (mesh) matches |
| C08 | **Yes** (scenario corrected) | One message covers every non-yes result, and "Location" is blamed when only Nearby devices was refused |
| C09 | **Yes** | Same as F15's second half |
| C10 | No | Android 12+ reads the negotiated security type without location. The Android ≤11 case is F01 |
| C11 | **Yes** (minor) | A found portal gets "a check ... could not run" |
| C12 | **Yes** (nit) | Says the network "could use" a stronger scheme, which is never measured |
| C13 | No | History and the insight card now follow the verdict |
| C14 | **Yes** | "Location permission denied" is shown when location is granted (F01, F04) |
| C15 | **Yes** | The timeout message blames the network, but the 20 s deadline is now reached mainly by stalls on the device |

## Real findings: evidence

**F01 (blocker).** In permission_handler_android 12.1.0, `getManifestNames` adds `NEARBY_WIFI_DEVICES` only when `SDK_INT >= 33` (PermissionUtils L328-333), so below 33 the list is empty. For an empty list, `determinePermissionStatus` returns DENIED (PermissionManager L480-501), and `requestPermissions` records DENIED without showing a dialog (L364-386). The gate (`permission_handler_scan_gate.dart:22-25`), `nearby_page.dart:39-41` and `onboarding_step_permission.dart:52-55` still require this permission on every Android version, so `read()` and `request()` never report granted on Android 12 and older. Onboarding looks only at the location status, so it still says "granted".
- On Android 11 and older there is no negotiated type: the native reader sends `securityTypeCode` only from API 31. Encryption therefore becomes unavailable for a "permission" reason, and the verdict says "Allow location access".
- On Android 12 the native reader now supplies the negotiated type, so encryption survives. The evil-twin check and the Nearby page are still lost there.

**F02.** `dashboard_page.dart:44-46` dispatches `WifiScanPermissionRequested` whenever the singleton bloc is `WifiScanInitial`. That covers every cold start, including the one right after onboarding and the one after "Continue Without It". `request()` (`wifi_scan_bloc.dart:62-66`) shows the system dialog again after any denial that is not permanent. On Android 11+ the second denial becomes permanent.

**F03.** On resume, `_readStatus()` maps a plain "denied" to `notRequested` (`onboarding_step_permission.dart:71-93`). Android delivers `onRequestPermissionsResult` before `onResume`, so the resume re-read overwrites the "denied" phase that `_request()` just set, and the denial status card disappears. One correction: the button reads "Allow Location Access" in both phases. The visible regression is the lost denial message, not a button coming back.

**F04.** permission_handler_android stores the first location result (COARSE) for `LOCATION_WHEN_IN_USE` (`onRequestPermissionsResult` L244-262), while `determinePermissionStatus` takes the strictest of COARSE and FINE (L504-584). So with Approximate location, `request()` says granted and `read()` says denied. The bloc keeps `request()`'s answer (`wifi_scan_bloc.dart:62-66, 81-86`), while `WifiScanService._readRadio` reads again and skips the radio scan.
- On Android 13+: no permission notice appears, yet the SSID and the evil-twin check are unavailable, with the detail "Location permission denied". The notice then appears after a read-only rescan and disappears again after the next request.
- Out of date: encryption is no longer lost on Android 12+, because the negotiated type is read. On iOS, the encryption detail and fix text now mention Precise Location, but no notice is shown there either.

**F05.** `nearby_page.dart:99-103` sets `_isRefreshing` and ignores the bool that `startScan()` returns. wifi_scan 0.4.1+2 emits only when `EXTRA_RESULTS_UPDATED` is true (`WifiScanPlugin.kt:85-88`), and `canStartScan` does not check throttling. A throttled scan therefore leaves the spinner running and the Rescan button disabled until some unrelated successful scan broadcast arrives (from the system or another app), so "forever" overstates it. `_startRealtime` has no try/catch.

**F08.** `ScanHistoryModel.fromJson` sets the fabricated `ssid` and `securityType` to null but keeps `score` (`scan_history_model.dart:51-55`). These rows now render grey as "Score only", not green "Safe". However, `_HistoryStats.from` in `history_page.dart` still includes them in the average and the trend, and can feature one as Best Connection, because a null verdict ranks with inconclusive. This only affects devices that ran the pre-git build.

**F09.** `security_report_page.dart:383-392` colours the "n of m checks passed" badge green whenever `failedCount == 0`, however many checks were unavailable and whatever the verdict says. It turns red for a latency failure (`network_probe_service.dart:760-766`), which the verdict ignores.

**F10 (partly).** The Wi-Fi calling scenario is fixed as of 00:15:
- `mergeVpnEvidence` now lets the OS decide (`wifi_scan_service.dart`, about L889-916).
- The iOS reader (`AppDelegate.swift`, `composeVpn`) reports `vpnActive: false` when the preferred interface is Wi-Fi or cellular.

Still real: local VpnService filters (NetGuard, Blokada, AdGuard local mode) set `TRANSPORT_VPN` on the default network, so `present` is true. VerdictCard then shows the unconditional green `verdictVpnMitigation` (`verdict_card.dart:61-78`) and `reasonVpnActiveFix` ("this network carries it without being able to read it"). Both are false for a local filter. The `ipsec` interface-name heuristic also still decides on its own whenever the OS signal is null.

**F14 (minor).** There is no try/catch around `_permissions.read()` or `request()` (`wifi_scan_bloc.dart:53-66`). bloc 8.1.4 runs event handlers concurrently by default. `_SuccessView`'s RefreshIndicator stays enabled during `WifiScanInProgress` (`dashboard_page.dart:141-143, 326-327`), so pull-to-refresh starts a second scan in parallel, and the slower, older scan can emit last. The path where a permission call throws ("request already running", or no activity) is rare.

**F15 / C09.**
- The dashboard and the report show `passedCount / gradedCount` (`security_insight_card.dart:75-78`, `security_report_page.dart:387-388`), and graded checks include unavailable ones. History shows `checksPassed / checksMeasured` (`history_list_item.dart:126-127`, `history_page.dart:427-431`), which leaves them out. So the same scan reads "4 of 6" on the dashboard and "4 of 4" in History.
- `unavailableCount` (`scan_result.dart:133`) also counts checks the network blocked, but `checksUnavailableCount` says "on this device" (`app_strings.dart:439-441`). That contradicts the dashboard line "this network blocked n of m checks".

**F16.** Three colour mismatches:
- `_CheckRow` paints every failure red "Action needed" (`security_insight_card.dart:246-250`), while the bento card paints warnings amber (`check_bento_card.dart:28-29`).
- `_MeasurementLine` paints every pass green (L184-187). That includes Enhanced Open, which the verdict lists as a warning, and partial-credit WPA2, which the bento card paints amber.
- The onboarding key shows WEP amber (`onboarding_step_secure_connection.dart:65-70`), while `securityTierColor` and the verdict show it red.

**F17.** In go_router 13.2.5, `GoRouterDelegate.popRoute` returns false without calling `maybePop` when neither the root nor the shell navigator can pop (`delegate.dart:54-78`). `PopScope(canPop: index == 0)` (`app_router.dart:135-142`) is therefore never consulted, and Android back exits the app from Reports, History or Nearby when they were reached with `go()`. The 14.6.1 changelog says "Fixed `PopScope` ... in the Root routes", and `popRoute` in 14.8.1 calls `maybePop`.

**F18.** `_PermissionDeniedView` offers only `openAppSettings`, and the page has no lifecycle observer (`nearby_page.dart:181-182, 450-482`), so coming back from Settings shows the same stale screen. Every mount requests the permissions again (L39-60). On iOS, Retry re-runs `_startRealtime` and always lands on `notSupported`. Minor corrections:
- L67-71 test `canGetScannedResults`, not `canStartScan`.
- An iOS first-time prompt on this page is unlikely, because the dashboard already prompted.

**F19.** Clearing history (`history_bloc.dart:37-45`) never resets `WifiScanBloc._lastPersistedKey` or `_lastPersistedAt` (`wifi_scan_bloc.dart:48-49, 108-115`). A rescan of the same access point within 2 minutes of the last saved scan therefore returns `saved: false`, and History stays empty with no feedback.

**F21 (minor).** `_formatDate` (`history_list_item.dart:139-145`) does not guard against a negative difference, so it prints "-3m ago". Timestamps are stored as local ISO strings with no UTC offset, so travelling west to a new time zone also produces future timestamps. The detail sheet prints the raw `toLocal().toString()`, microseconds included (`history_page.dart:437-438`).

**F22 (minor).** `permission_notice.dart:28` joins the permission names with " and " and passes them into singular templates ("is blocked", "was not granted"). Both names are missing when an Android 13+ user denies both, or on Android 12 and older whenever location is denied (F01).

**F23.** With a VPN present the level stays "secure" (`evaluate_security_verdict.dart:224-233`). The secure body, "Encryption, certificates and DNS all checked out on this network", now appears next to the new `checksThroughVpn` reason (L186-197), which says the checks "describe the VPN's path, not this Wi-Fi's". The title still reads "This Wi-Fi looks secure".

**C02 (partly).** The Always location string was removed, and the When-In-Use string now mentions the security type and precise location. But `CFBundleDisplayName` is still "Checkmywifi" (`Info.plist:9-10`), so the home screen and the location prompt name a different app than "SpotSafe".

**C05 (partly).** `onboarding4WhyBody` and `permissionBody` are now platform-neutral. `onboarding4Granted` ("can read the network's real security settings", `app_strings.dart:51-53`) is still false in two cases:
- Android 11 and older, where the F01 gate skips the radio.
- iPhone with Approximate location, where iOS withholds the Wi-Fi details.

**C06 (nit).** `vpnSettingsHintIos` still says "Settings › General › VPN" (`app_strings.dart:156-158`). The deployment target is iOS 15.0, where that menu is called "VPN & Device Management".

**C07.** `CheckDisplayInfo.guidance` calls `_fixFor(evilTwin)` for every evil-twin failure (`check_display_info.dart:179, 214-223`), including warning-severity hardware-prefix (OUI) or PMF mismatches. The owner of a mesh or tri-band router is told "they are not one router. Disconnect".

**C08 (scenario corrected).** The Android 11 scenario is wrong: that user reaches `_PermissionDenied` first because of F01. The defect is still real:
- Every non-yes `canGetScannedResults` result becomes `nearbyUnsupported` (`nearby_page.dart:67-71`). With Approximate location on Android 13+, `canGetScannedResults()` (whose `askPermissions` defaults to true) prompts again and returns `noLocationPermissionUpgradeAccuracy`, and the message then blames the iPhone or location services.
- `nearbyPermissionDenied` says "Location" when only Nearby Wi-Fi devices was refused.

**C11 (minor).** A found portal forces "inconclusive" (`evaluate_security_verdict.dart:227-228`), and the verdict body depends only on the level. So a sign-in portal gets "Nothing alarming was found, but a check the answer depends on could not run" (`app_strings.dart:283-285`), although the portal probe ran and found the portal. Since F11's fix, the same body also appears whenever warnings are listed next to an unknown.

**C12 (nit).** `checkPartialCreditHint` (`app_strings.dart:202-204`) says the network "could use" a stronger scheme. Nothing measures what the router supports.

**C14.** `_kPermissionDeniedReason` (`wifi_scan_service.dart:25-28`) is used whenever the gate is not granted and the location service is on. That includes Android 11 and older with location granted (F01) and Android 13+ with Approximate location (F04). It shows up in the evil-twin detail and, when the security type is unknown, under the SSID in the report header (`security_report_page.dart:359-361`).

**C15.** `wifi_scan_repository_impl.dart:56-60` tells the user "This network accepted the connections but never answered them" for every 20 s timeout. Each probe is now capped at 14 s (`_kProbeBudget`), so the deadline is mainly reached by waits on the device:
- `bindToWifi` and `releaseWifiBinding` (up to 4 s each) around 14 s of probes add up to 22 s.
- The platform calls in `_readRadio` (permission, network_info_plus and wifi_scan) have no timeouts.

## Not-real findings: evidence

- **F06.** `security_insight_card.dart:31` now sets `accentColor = VerdictCopy.color(verdict.level)`. The border, icon, badge and "View Report" link all use it. Inconclusive is blue-grey, and partial scores show `scoreCoverage` (L114-126).
- **F07.** History now records the verdict (`wifi_scan_bloc.dart:124`). The row, the featured card and the detail sheet all use `VerdictCopy`. Legacy rows are grey "Score only", and Best Connection leaves out "not secure" and ranks by verdict. **Leftover:** the average ring (`trend_gauge_widget.dart:67`) still uses `AppColors.scoreColor`, and it averages scans of every verdict.
- **F11.** Fixed while this check ran: unknowns now outrank warnings (doc L20-28, level L227-228). Unknown encryption plus a proxy now gives "inconclusive", not "caution". **Leftover:** see C11.
- **F12.** `ConnectionReader.kt` implements `readConnection` (and now `bindToWifi`). `MainActivity.kt` registers `com.sun2.checkmywifi/connection`. `AppDelegate.swift` registers the channel in `didInitializeImplicitFlutterEngine`.
- **F13.** `onboarding4Body` (`app_strings.dart:45-49`) no longer claims "nothing leaves your device" and no longer opens with "Android only releases…".
- **F20.** Switching tabs does not reload History (only when the state is `HistoryInitial`, `history_page.dart:29-31`). Pull-to-refresh only fires at scroll offset 0, so no scroll position is lost. **Leftover (cosmetic):** when a scan saves while History is on screen, both listeners reload it. Each reload emits `HistoryLoading`, so the list flashes to a spinner twice and its scroll position resets.
- **C01.** `NSLocalNetworkUsageDescription` is no longer in `Info.plist`.
- **C03.** `onboarding2Body` was rewritten. The iOS deployment target is 15.0, so `securityType` is always available.
- **C04.** `onboarding3Body` no longer gives a count, and `onboarding3Checks` lists Proxy (8 checks). Only a code comment (`onboarding_step_network_analysis.dart:66`) still says "seven".
- **C10.** On Android 12+ the negotiated type is read without location permission, so an Approximate user sees this reason only if the OS reports `SECURITY_TYPE_UNKNOWN`. On Android 11 and older there is no Approximate option, and the advice fails only because of F01.
- **C13.** History and the insight card now show the verdict. A scan whose encryption was not measured reads "Unconfirmed", not "Safe". **Leftover:** the average ring colour, as in F07.
