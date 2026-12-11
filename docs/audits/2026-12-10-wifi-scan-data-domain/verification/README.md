# Verification of the 2026-12-10 logic audit (F1–F22)

Date: 2026-12-11, about 00:15. This was a read-only check of the audit in
`docs/audits/2026-12-10-wifi-scan-data-domain/README.md`. No source file was changed. This README is
the only file written to the repository.

## Baseline and method

- **Baseline:** commit `4ddab13` (HEAD). The audit cites this commit. A finding is **real** when its
  failure scenario can be traced through the HEAD code on a device or network that exists. It is
  **not real** when the code was misread, the state cannot be reached, it is already handled, or the
  point is only style.
- **Working tree:** another session changed the working tree during this check. It added the
  verdict engine, the native connection reader (`ConnectionReader.kt`), Wi-Fi binding and per-probe
  time budgets. The "Working tree" column is a snapshot taken at about 00:13 on 2026-12-11. It is
  not a review of that work.
- **Sources read:**
  - permission_handler_android 12.1.0: `PermissionUtils.java:328-333`, `PermissionManager.java:368`,
    `:440` and `:480-501`. The Dart side passes `Permission._(31)` straight to the method channel.
  - Dart SDK 3.13.7 `lib/io/secure_socket.dart`: lines 49-52, 302-321 and 980-989.
  - network_info_plus 5.0.3 iOS `FPPNetworkInfoPlusPlugin.m:68-80`.
  - AOSP `InformationElementUtil.java` on the android10, 11, 12, 13 and 14 release branches.
  - hostapd `src/ap/wpa_auth_ie.c`: the condition for writing the Group Management Cipher Suite.
- **Runs:** scratch `flutter test` probes on copies of HEAD and of the working tree, kept outside the
  repository. They covered `WifiCapabilityParser`, `checkEncryption`, `detectEvilTwin`, the
  `ScanResult` tallies and `refinePortalWithOs`. The HEAD test suite passes 37 of 37.

## Summary

20 of the 22 findings are real. F5 and F21 are not. F12 and F20 are real at HEAD but already fixed
in the working tree.

| ID | Verdict | HEAD 4ddab13 | Working tree at 00:13 |
|----|---------|--------------|-----------------------|
| F1 | real | Android 7–12L always "denied", no dialog | Gate unchanged |
| F2 | real | Probes follow the default network | Fix in progress (`bindToWifi`, `ProbePath`) |
| F3 | real | TLS handshake unbounded; the 20 s deadline drops the whole scan | 14 s per-probe budget saves the scan; the socket still leaks |
| F4 | real | Every `HandshakeException` is reported as interception | Clock and portal cases handled; mid-handshake close and old roots remain |
| F5 | not real | Parser rule is wrong but unreachable (F1) | Fixed in the parser |
| F6 | real | WPA2-TKIP passes with 26 of 30 | Unchanged |
| F7 | real | Hidden OWE BSS graded "Open" | Now critical ("Not secure"); only the negotiated type can fix it |
| F8 | real | "PMF absent" is invented, also on Android 13 | Unchanged |
| F9 | real | LA bit, extender and 6 GHz pairs fail | LA bit fixed; extender and 6 GHz still fail as a warning |
| F10 | real | Hidden-SSID clone passes; "stale" reason is invented | Unchanged |
| F11 | real | SocketException taken as NXDOMAIN; `.invalid`; search domains | `.com` canary added; the rest remains |
| F12 | real | History labels an inconclusive scan "Safe" | Fixed: verdict persisted and shown |
| F13 | real | "4 of 6" on the dashboard, "4 of 4" in History | Unchanged |
| F14 | real | Unreachable latency is a failed check | Unchanged (verdict ignores latency) |
| F15 | real | DoH blocked: DNS is 0 of 20 and Inconclusive | `dns.google` fallback added |
| F16 | real | Android text and a permission prompt on iOS | Text fixed; the iOS prompt still over-promises |
| F17 | real | IPv6-only iPhone reads as "Not connected" | Unchanged unless the native reader reports `onWifi` |
| F18 | real | Dedupe drops a changed verdict | Unchanged |
| F19 | real | Legacy scores kept; real "Unknown Network" SSID erased | Unchanged |
| F20 | real | OSEN and DPP-only graded "Open" | Fixed in the parser |
| F21 | not real | No production path makes a null cause | Same |
| F22 | real | Coverage gaps, one wrong comment, one wrong fixture | Unchanged |

## Corrections to the audit

- **F5:** the version range is wrong. Android 10 already prints `RSN` plus a duplicate `WPA2` group
  (AOSP android10-release). Only Android 7–9 print `[WPA2-…]` without `RSN`.
- **F8:** the problem is wider than stated, and it can be reached today.
  - Android 7–11 print no `[MFPR]`/`[MFPC]` at all.
  - Android 12–13 print them only when the RSNE carries a Group Management Cipher Suite
    (android13 `InformationElementUtil.java:1573-1578` and `:1929-1936`). Android 14 fixed this.
  - hostapd omits that field for the default BIP-CMAC-128
    (`mfp != NO_MGMT_FRAME_PROTECTION && group_mgmt_cipher != WPA_CIPHER_AES_128_CMAC`).
  - Result: Android 13 (API 33) passes the gate and reports "PMF absent" for ordinary PMF and WPA3
    access points. The suggested cut-off of SDK < 31 is too low: use SDK < 34, or treat a missing
    token as unknown.
- **F9:** the 6 GHz case appears on Android 14 and later. On 12–13 the 6 GHz `[MFPR]` token is
  usually missing (see F8).
- **F10:** when Android's active scan returns the hidden BSS with its real SSID, the clone is caught
  as an open/encrypted mix. The false pass needs the hidden BSS to be listed with an empty SSID.
- **F12:** the note "Working tree: history untouched" is out of date. The claim that iPhone scores
  are averaged with Android scores cannot happen, because history is stored locally on each device.
- **Extra (F3/F4 area):** `SecureSocket.connect` throws `SocketException` on its connect timeout
  (`secure_socket.dart:49-52`). The `on TimeoutException` branch in `checkTlsCertificate` therefore
  never runs for the connect phase.

## Notes per finding

**F1 (real).** `_required` adds `nearbyWifiDevices` on every Android version. Below API 33,
`getManifestNames` returns an empty list (`PermissionUtils.java:331`). `determinePermissionStatus`
then returns DENIED on API 23 and later (`PermissionManager.java:480-501`). `requestPermissions`
records DENIED and posts the result without a dialog (`:368`, `:440`). `_readRadio` takes the
degraded branch, so Encryption and Evil Twin are unavailable with cause permission and the detail
"Location permission denied". The score is out of 55. In the working tree the gate is unchanged and
the verdict engine turns these scans into "Inconclusive". On API 31+ the new native reader can
supply a negotiated type ("personal", ungraded).

**F2 (real).** At HEAD the probes use unbound `dart:io` sockets and `getaddrinfo`. Nothing binds
them to the Wi-Fi: `MainActivity` only opens the VPN screen. Android keeps a validated mobile
network as the default network while the Wi-Fi is not validated (a captive portal before sign-in).
The portal, DNS, TLS and latency probes then describe the mobile network. A scratch run confirmed
that the working-tree `refinePortalWithOs` keeps a passing probe and calls Android's portal flag
"may be stale". A fix was in progress at 00:13.

**F3 (real).** `RawSecureSocket.connect` applies `timeout` only to `RawSocket.connect` and then
runs `secure()` with no timer (`secure_socket.dart:312`). At HEAD `measure()` waits on
`Future.wait` of all five probes. The repository's 20 s timeout then returns `ScanFailure` and
drops every completed measurement. The socket is never destroyed, because the connect future never
completes. The working tree now gives each probe a 14 s budget, so the scan survives. The handshake
itself is still unbounded.

**F4 (real).** At HEAD every `HandshakeException` becomes a failed check. Its detail says
"Something on this network is presenting a certificate this device does not trust". Dart raises
`HandshakeException('Connection terminated during handshake')` when the peer closes the connection
during the handshake (`secure_socket.dart:980-989`), so no certificate was ever presented. Clock
skew and a missing root also fail as interception. The working tree turns clock skew into
"fix your clock" (from the HTTP `Date` header) and does not count TLS behind a portal. A
mid-handshake close or an old root store is still critical, and the second host doubles the
exposure.

**F5 (not real).** The HEAD parser rule is wrong. A scratch run gave: `[WPA2-PSK-CCMP][ESS]` →
"WPA (TKIP) — legacy", failed, credit 0.30. But only Android 7–9 produce such a string, and F1 stops
every device below API 33 before the parser runs. The working-tree parser already counts `WPA2` as
RSN, and the same string grades WPA2-PSK, 0.85. The defect would appear only if F1 were fixed on
HEAD without the parser change.

**F6 (real).** TKIP is checked only in the enterprise branches. A scratch run on both trees gave:
- `[WPA2-PSK-TKIP][RSN-PSK-TKIP][ESS]` → "WPA2-PSK, cipher TKIP (deprecated)", passed, 26 of 30.
- Mixed WPA/WPA2 with CCMP+TKIP → WPA2-PSK, CCMP, passed, 0.85.

This can be reached on Android 13+. The working-tree verdict raises no warning for it.

**F7 (real).** Android 13 adds an `[RSN-OWE_TRANSITION-CCMP]` group to any BSS that carries the OWE
Transition Mode element. The OWE BSS of a pair carries it too. Both parsers test `OWE_TRANSITION`
before `OWE`. Scratch run: `[RSN-OWE-CCMP][RSN-OWE_TRANSITION-CCMP][ESS][MFPR][MFPC]` →
oweTransition, not secured, credit 0, Encryption failed as "Open (OWE transition)". In the working
tree this is critical, so the verdict is "Not secure".

**F8 (real).** A missing token becomes `PmfState.absent`. A scratch run on both trees gave
`[RSN-SAE-CCMP][ESS]` → "WPA3-SAE … PMF absent, so deauthentication attacks are possible". The
Android 7–11 trigger is hidden by F1. The Android 13 trigger is open now (see Corrections).

**F9 (real).** A scratch run at HEAD failed three pairs with cause null and took the 15 points:
an LA-bit pair (`a4:2b:b0` / `a6:2b:b0`), an ISP router beside a different-brand extender, and
6 GHz SAE with `[MFPR]` beside 2.4 GHz WPA2. The working tree masks the LA bit, so that pair now
passes. The extender and 6 GHz pairs still fail as a warning, with 0 of 15.

**F10 (real).** Twins are chosen by SSID only. A scratch run on both trees:
- The own hidden BSS is listed with SSID "" and an open "Corp" clone is present. Result: passed,
  "advertised by exactly one access point (de:ad:be:ef:00:01, -40 dBm)".
- With no clone, the detail claims "the cached results are stale".
- An SSID of `Cafe ` against the trimmed `Cafe` gives the same "stale" claim.

**F11 (real).** At HEAD `_probeNxDomain` treats every `SocketException` as NXDOMAIN. Dart raises
`SocketException` for any `getaddrinfo` error, including EAI_AGAIN and EAI_FAIL. A caching resolver
on the network (for example Unbound's default local zones) can answer `.invalid` itself, so an
upstream that rewrites NXDOMAIN is never asked. The canary is not absolute, so search domains apply
after the first NXDOMAIN. The working tree adds a random `.com` canary but keeps the other two
issues.

**F12 (real at HEAD).** The entry and its JSON keep `score` only. `history_list_item.dart` and
`history_page.dart` label rows with `AppColors.scoreLabel` (above 70 is "Safe"). The dashboard
shows "Inconclusive" for a blocked probe (`dashboard_page.dart:315-328`). The working tree saves
`verdict` and shows a verdict chip, and older entries read "Score only", so this is fixed there.

**F13 (real).** `gradedCount` counts every non-informational check. A scratch run of the iPhone
shape gave "4 of 6" on the dashboard and "4 of 4" in History, which uses `checksMeasured`.
`checksUnavailableCount` says "could not be measured on this device" even when the network blocked
the probe.

**F14 (real).** When no sample completes, the check fails with "the path is unreachable". The code's
own definition of `UnavailableCause.network` is "a timeout, a refused connection". So this case
never sets `isInconclusive` and counts as a failed check. The target is `addrs.first`, which can be
IPv6. The test at `calculate_security_score_usecase_test.dart:169-179` fixes this behaviour in
place. The score is the same either way; the tally and the label differ.

**F15 (real; a design limit).** When `cloudflare-dns.com` cannot be reached, the DNS check becomes
unavailable (network) although the NXDOMAIN leg passed (`network_probe_service.dart:277-286`). On a
network that blocks DoH this gives 0 of 20 and "Inconclusive". This follows the "network cause
counts as zero" rule, but a pinned answer set for one.one.one.one would avoid it.

**F16 (real).** At HEAD `_kLocationServiceOffReason` names Android, and iOS shows it when location
services are off. On iOS with location refused, the radio checks get cause permission. The
permission notice promises the security type, the cipher and the evil-twin check, and iOS can
deliver none of them at HEAD. The working-tree text is now platform-neutral, but the notice still
promises the cipher and the evil-twin check on iOS.

**F17 (real).** At HEAD `_buildWifiInfo` throws "Not connected" when SSID, BSSID and IP are all
null. On iOS, `getWifiIP` reads `AF_INET` only. An iPhone with approximate location (which still
reads as granted) on an IPv6-only Wi-Fi reaches that path. Any NetworkInfo exception on the granted
path also becomes a `ScanException` and drops the probes. The working tree behaves the same unless
the native reader reports `onWifi`.

**F18 (real).** The 2-minute dedupe keys on identity only (`wifi_scan_bloc.dart:101-115`). A rescan
after a portal sign-in, or after a new evil twin appears, is not saved. Without an SSID or BSSID the
key is `gw|ip`, and two networks can share it. The test covers identical results only.

**F19 (real, minor).** Legacy entries get `securityType` set to null but keep their score and check
counts, which were computed from invented verdicts. The "Unknown Network" sentinel applies to every
entry, so a network with that real name loses it when decoded. Invented scores affect only installs
that ran the build from before the rewrite.

**F20 (real at HEAD, rare).** A scratch run gave `[OSEN-OSEN-CCMP][ESS]` and
`[RSN-DPP-CCMP][ESS][MFPR][MFPC]` → "Open — unencrypted", Encryption failed. Android 13 prints both
tokens. The working-tree parser has OSEN and DPP branches.

**F21 (not real).** Only `SecurityCheckModel.unavailable` creates unavailable checks in `lib/`, and
it requires a non-null cause. `withDetail` copies the cause, and checks are never decoded from JSON.
A null cause can occur only in tests or in future code.

**F22 (real).**
- No test references `WifiCapabilityParser`, `detectEvilTwin`, `checkEncryption`,
  `NetworkProbeService`, `PermissionHandlerScanGate` or `ScanHistoryModel`.
- The scorer test copies the weak-tier list at lines 37-41 instead of calling the service.
- The comment at line 266 says "30 of 100", but the earned weight is 45, which is what the test
  asserts.
- The bloc fixture gives value 95 for one passed 15-point check. The scorer would compute 100.
- The HEAD suite passes 37 of 37 with F1 and F6–F11 in place.
