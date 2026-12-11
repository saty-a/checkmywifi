# SpotSafe audit: does the app answer "is my Wi-Fi secure?" correctly?

Date: 2026-12-10. Read-only code audit; no source file was changed.

## Scope, baseline and method

- **Scope:** `lib/features/wifi_scan/data/**`, `lib/features/wifi_scan/domain/**`,
  `lib/features/history/data/**`, `lib/features/history/domain/**`, `test/**`. Also the history
  dedupe window in `lib/features/wifi_scan/presentation/bloc/wifi_scan_bloc.dart`, because the
  audit brief asked about it.
- **Baseline:** commit `4ddab13` (`main` = `origin/main`). **Every file:line below refers to that
  commit.** While the audit ran, another session started implementing the planned verdict engine
  and connection reader in the working tree. That work was uncommitted and changed from minute to
  minute. Where it touched a finding, the entry has a "Working tree" note. Treat those notes as a
  snapshot taken around 23:45, not as a review of that work.
- **Method:**
  - Read every file in scope.
  - Checked plugin and SDK behaviour in their source: permission_handler_android 12.1.0,
    wifi_scan 0.4.1+2, network_info_plus 5.0.3, and the Dart SDK 3.13.7
    `secure_socket.dart` / `socket_patch.dart`.
  - Ran the HEAD test suite on an isolated export: 37 of 37 tests pass.
  - Ran scratch probes of `WifiCapabilityParser`, `detectEvilTwin`, `checkEncryption` and the
    `ScanResult` tallies against HEAD. The outputs are quoted below as "verified".
- **Rule applied:** every displayed value must come from a real measurement or be reported as
  unavailable. Unavailable is never a verdict. A platform or permission cause is excluded from the
  score. A network cause counts as zero.
- **Already known, so not reported again:** the score bands that label WEP or TLS-failed networks
  "Safe"; the planned verdict engine, native connection reader, proxy check and Private DNS
  awareness.

## Summary

| ID | Severity | Location (HEAD 4ddab13) | Finding |
|----|----------|-------------------------|---------|
| F1 | blocker | `lib/features/wifi_scan/data/datasources/permission_handler_scan_gate.dart:24` | Android 7–12L always reads as "permission denied": encryption and evil-twin never run |
| F2 | blocker | `lib/features/wifi_scan/data/datasources/wifi_scan_service.dart:73` | Probes run on the default network. On an unvalidated Wi-Fi they measure mobile data ("no captive portal" at a hotel) |
| F3 | major | `lib/features/wifi_scan/data/datasources/network_probe_service.dart:406` | The TLS handshake has no timeout. One stalled handshake discards the whole scan at the 20 s deadline |
| F4 | major | `lib/features/wifi_scan/data/datasources/network_probe_service.dart:450` | Every HandshakeException is reported as interception: clock skew, a mid-handshake reset, an old root store |
| F5 | major | `lib/features/wifi_scan/domain/wifi_capability_parser.dart:134` | WPA2 networks scanned on Android 7–10 are graded "WPA (TKIP) — legacy" and fail |
| F6 | major | `lib/features/wifi_scan/domain/wifi_capability_parser.dart:138` | WPA2-TKIP and WPA/WPA2 mixed TKIP pass as "WPA2-PSK" with 26 of 30 points |
| F7 | major | `lib/features/wifi_scan/domain/wifi_capability_parser.dart:89` | A phone on the hidden OWE BSS of a transition pair is told the network is "Open" and fails |
| F8 | major | `lib/features/wifi_scan/domain/wifi_capability_parser.dart:79` | "PMF absent" is made up on releases that never print [MFPR]/[MFPC], WPA3 included |
| F9 | major | `lib/features/wifi_scan/data/datasources/wifi_scan_service.dart:379` | Evil-twin false positives: locally administered BSSIDs, multi-vendor mesh, Wi-Fi 6E (6 GHz WPA3 beside WPA2) |
| F10 | major | `lib/features/wifi_scan/data/datasources/wifi_scan_service.dart:338` | Evil twin of a hidden SSID passes, quoting the attacker's AP; "stale results" is an invented reason |
| F11 | major | `lib/features/wifi_scan/data/datasources/network_probe_service.dart:336` | The NXDOMAIN leg: `.invalid` can be answered on the device; SERVFAIL counts as NXDOMAIN; search-domain wildcards |
| F12 | major | `lib/features/history/domain/entities/scan_history_entry.dart:39` | History keeps the score but drops "inconclusive/partial", so the dashboard says Inconclusive and History says Safe |
| F13 | minor | `lib/features/wifi_scan/domain/entities/scan_result.dart:103` | "n of m checks passed" counts excluded checks: iPhone shows "4 of 6", History "4 of 4" |
| F14 | minor | `lib/features/wifi_scan/data/datasources/network_probe_service.dart:561` | An unreachable latency probe is a measured failure, not blocked; 1.1.1.1 is a fragile target |
| F15 | minor | `lib/features/wifi_scan/data/datasources/network_probe_service.dart:277` | The DNS comparison depends on cloudflare-dns.com; a policy block of DoH costs 20 points |
| F16 | minor | `lib/features/wifi_scan/data/datasources/wifi_scan_service.dart:30` | iOS users get Android-specific reasons and a "permission" cause for a platform limit |
| F17 | minor | `lib/features/wifi_scan/data/datasources/wifi_scan_service.dart:175` | Any NetworkInfo error aborts the scan; iOS on IPv6-only Wi-Fi reads as "Not connected" |
| F18 | minor | `lib/features/wifi_scan/presentation/bloc/wifi_scan_bloc.dart:110` | The dedupe window drops a re-scan whose verdict changed (after portal sign-in, or a new evil twin) |
| F19 | minor | `lib/features/history/data/models/scan_history_model.dart:51` | Legacy entries keep scores computed from fabricated verdicts; the sentinels can erase real values |
| F20 | minor | `lib/features/wifi_scan/domain/wifi_capability_parser.dart:147` | OSEN and DPP-only fall through to "Open — unencrypted" |
| F21 | minor | `lib/features/wifi_scan/domain/usecases/calculate_security_score_usecase.dart:158` | An unavailable check with a null cause is excluded, which favours the network |
| F22 | minor | `test/features/wifi_scan/calculate_security_score_usecase_test.dart:266` | Parser, evil twin, probes, gate and history model have no tests; one wrong comment and one wrong fixture |

## Findings

### F1 (blocker): Android 7–12L can never read the radio

**Problem.** `_required` adds `ScanPermissionKind.nearbyWifiDevices` on every Android version
(`permission_handler_scan_gate.dart:24`). Below API 33, permission_handler_android 12.1.0 maps
NEARBY_WIFI_DEVICES to an empty manifest-name list (`PermissionUtils.getManifestNames`). For an
empty list on API 23 or later, `determinePermissionStatus` returns DENIED, and `requestPermissions`
posts DENIED without showing a dialog. `read()` and `request()` therefore return `granted: false,
problem: denied, missing: [nearbyWifiDevices]` on every Android 7–12L device. The checks are at
lines 40–41 and 67–68.

**Scenario.** A phone runs Android 12. Location is granted and the phone is on a WPA2 home network.
- `_readRadio` takes the degraded branch (`wifi_scan_service.dart:100`) and never scans.
- Encryption and Evil Twin come back unavailable with cause permission, and the detail says
  "Location permission denied", although location was granted.
- "Grant permission" asks again and is denied again, with no dialog.
- The score is out of 55 on every scan.

The bug also hides F5–F8 on those devices: fixing the gate will expose them.

**Fix.**
- Require nearbyWifiDevices only when SDK_INT is 33 or higher (read sdkInt from the native reader
  or device_info_plus), or treat it as satisfied below 33.
- Base the degraded path on what `canGetScannedResults` reports.

**Working tree.** The gate is unchanged. The new verdict engine requires Encryption, so these
devices would get "Inconclusive — needs permission" on every scan. That is avoided only if the
degraded path uses the reader's negotiated security type (API 31+).

### F2 (blocker): path probes measure whichever network is the default, not the Wi-Fi

**Problem.** The captive-portal, DNS, TLS and latency probes open dart:io sockets and call
getaddrinfo on the process default network. Nothing binds them to the Wi-Fi network or checks
which interface they used. The probes start at `wifi_scan_service.dart:73`; see
`network_probe_service.dart:107`, `216`, `401` and `515`.

**Scenario.** An Android phone with mobile data on joins hotel Wi-Fi and has not signed in yet.
Android keeps the unvalidated Wi-Fi out of the default route, so:
- The GET to connectivitycheck.gstatic.com goes over LTE, gets HTTP 204, and the report says
  "no portal intercepting plain HTTP" for the hotel network.
- DNS, TLS and latency also describe the mobile carrier, not the hotel.
- The reverse also happens: a carrier resolver that rewrites NXDOMAIN fails "DNS Integrity" for a
  clean home Wi-Fi whenever that Wi-Fi is unvalidated.
- With an always-on VPN, every path check measures the tunnel.
- On iOS, Wi-Fi Assist can move connections to cellular.

**Fix.**
- During `measure()`, bind the process to the Wi-Fi `Network`
  (`ConnectivityManager.bindProcessToNetwork`) and unbind afterwards. This covers both dart:io
  sockets and lookups.
- At minimum, compare each TLS, latency and HTTP socket's local `socket.address` with the Wi-Fi
  IPv4 address. When they differ, report the probe unavailable with a dedicated cause.
- Treat NET_CAPABILITY_CAPTIVE_PORTAL, or a missing VALIDATED capability, as overriding a probe that
  passed.

**Working tree.** `refinePortalWithOs` keeps the passed probe and adds "Android still flags a
captive portal on this network, so its flag may be stale". In this scenario Android's flag is right
and the probe is wrong.

### F3 (major): the TLS handshake has no deadline, so one stall erases every result

**Problem.** The `timeout:` passed to `SecureSocket.connect` covers only the DNS lookup and the TCP
connect. In Dart SDK `lib/io/secure_socket.dart:312`, `secure()` runs after
`RawSocket.connect(timeout)` has completed, so the handshake itself has no deadline. Every other
probe is bounded: portal ≤10 s, DNS ≤11 s, latency ≤12 s.

**Scenario.** A transparent proxy or portal accepts TCP on port 443 and never answers the
ClientHello. A PMTU black hole that drops the certificate flight has the same effect.
- `checkTlsCertificate` (`network_probe_service.dart:406`) never completes, so the `Future.wait` at
  `wifi_scan_service.dart:73` never resolves.
- The 20 s deadline (`wifi_scan_repository_impl.dart:17`, `:34`) then returns a ScanFailure. It
  discards the encryption verdict and a captive-portal FAIL that had already been measured.
- The socket stays open until the OS gives up on it.

**Fix.**
- Use `SecureSocket.startConnect` and put a `.timeout()` on connect plus handshake. On expiry, call
  `task.cancel()` or destroy the socket, and report unavailable with cause network.
- Give each probe future its own timeout that returns unavailable with cause network, so the scan
  deadline can never erase measurements that had already completed.

**Working tree.** The handshake is still unbounded, now for two hosts in parallel.

### F4 (major): every handshake error is reported as interception

**Problem.** `network_probe_service.dart:450-459` turns every HandshakeException into FAILED:
"…was rejected … Something on this network is presenting a certificate this device does not trust."

**Scenarios.**
- The device clock is wrong, so verification fails with "certificate has expired" or "not yet
  valid". The network is blamed for the phone's clock.
- The connection is closed mid-handshake ("Connection terminated during handshake"). No certificate
  was presented at all.
- An old device's system store lacks the issuing root.
- A captive portal answers port 443 with its own certificate before sign-in.

Each case scores 0 of 15 as a measured failure and reads as active interception.

**Fix.**
- Pass `onBadCertificate` to capture the presented certificate, and still return false.
- If no certificate was captured, report unavailable with cause network.
- If the issuer or SPKI is the expected one but the validity period excludes the device's time,
  report a device-clock cause.
- If the issuer is unexpected, report interception.
- Correlate the result with the portal check.

**Working tree.**
- Adds `UnavailableCause.device`, driven by the plain-HTTP `Date` header. Whoever can rewrite plain
  HTTP can fake that header and turn "not secure" into "fix your clock".
- "Connection terminated during handshake" is still a critical rejection.
- The second host, www.google.com, adds false rejections where Google connections are reset during
  the handshake.

### F5 (major): WPA2 networks scanned on Android 7–10 are graded legacy WPA

**Problem.** `PSK && !RSN` is graded WPA legacy (`wifi_capability_parser.dart:134-136`). Android
7–10 print the RSN element as `[WPA2-…]` with no `RSN` token. The `[RSN-…]` group plus a `WPA2`
duplicate first appeared in Android 11. minSdk is 24, through `flutter.minSdkVersion`.

**Verified.**
- `[WPA2-PSK-CCMP][ESS]` gives tier wpa, "WPA (TKIP) — legacy with cipher CCMP (AES-128)",
  Encryption FAILED, credit 0.30.
- `[WPA-PSK-CCMP+TKIP][WPA2-PSK-CCMP+TKIP][ESS]` and `[WPA2-FT/PSK-CCMP][ESS]` give the same result.
- Android 11+ grades the identical access point WPA2-PSK, credit 0.85.
- At HEAD the bug is masked on API < 33 by F1.

**Fix.** Count `[WPA2-` as RSN. Never claim TKIP unless the TKIP token is present.

**Working tree.** Fixed (`hasRsn = RSN || WPA2`, label "WPA — legacy").

### F6 (major): TKIP is ignored for PSK networks

**Problem.** `hasTkip` (`:84`) is read only by the enterprise branches. PSK networks are graded by
the authentication suite alone (`:129-138`).

**Verified.**
- `[WPA2-PSK-TKIP][RSN-PSK-TKIP][ESS]` gives "WPA2-PSK with cipher TKIP (deprecated)", PASSED,
  26 of 30 points.
- WPA/WPA2 mixed TKIP (`…[RSN-PSK-CCMP+TKIP][ESS]`) gives "WPA2-PSK, CCMP", PASSED, 0.85. Yet WPA1
  clients are admitted and broadcast traffic is TKIP-encrypted.
- iOS labels both networks "Weak Security".

**Fix.**
- RSN with TKIP-only pairwise ciphers: tier wpa (fail or warning).
- TKIP alongside CCMP, or a WPA1 group present: reduce the credit and say "TKIP still accepted".

**Working tree.** Not addressed. The verdict engine warns only for tier wpa.

### F7 (major): a phone on the encrypted half of an OWE-transition network is told it is open

**Problem.** `OWE_TRANSITION` is checked before `OWE` (`:89-96`). The hidden OWE BSS of a
transition pair also carries the OWE Transition Mode element, so Android prints both tokens for it.

**Verified** with `[RSN-OWE-CCMP][RSN-OWE_TRANSITION-CCMP][ESS][MFPR][MFPC]`:
- `matchByBssid` finds the hidden BSS the phone joined.
- Tier is oweTransition, so `isSecured` is false and credit is 0.
- Encryption FAILED: "Open (OWE transition) with cipher CCMP (AES-128), PMF required."
- The Evil Twin check describes the open BSS instead, because the hidden one has an empty SSID.

**Fix.**
- Grade owe when the BSS's own RSN group carries the OWE authentication suite (an `OWE-` token
  outside the OWE_TRANSITION group, plus MFPR).
- Keep oweTransition for the open BSS.
- Prefer the security type the OS reports for the connection.

**Working tree.** Correct where the reader reports OWE (API 31+). API 24–30 is unchanged, and the
verdict engine maps a failed oweTransition to openNetwork, which is critical.

### F8 (major): "PMF absent" is reported when PMF was never measured

**Problem.** The parser treats a missing [MFPR]/[MFPC] token as `PmfState.absent` (`:75-79`).
Android 7–10 never print those tokens; they arrived with Android 12's WPA3-Enterprise detection. On
those releases a missing token measures nothing. The value is shown at `wifi_scan_service.dart:257`
and stored at `wifi_info_model.dart:65`.

**Verified** with `[RSN-SAE-CCMP][ESS]`: "WPA3-SAE … PMF absent, so deauthentication attacks are
possible". PMF is mandatory for SAE, and the PMF tile turns red.

**Fix.**
- Report `PmfState.unknown` when no MFP token is present and the SDK is below 31 (sdkInt from the
  reader).
- Infer at least "capable/required" for SAE, OWE and Suite-B.

**Working tree.** Not addressed.

### F9 (major): evil-twin false positives on ordinary home and campus networks

**Problem.**
- The "different OUI" test compares the raw first three octets (`wifi_scan_service.dart:356`,
  `:379-381`, `:422-423`).
- The PMF-downgrade test fires on any pair of one MFPR access point and one PMF-absent access point
  under the same SSID (`:367-368`, `:382-384`).

**Verified at HEAD.** Each of these FAILED and lost 15 points:
- A router whose 5 GHz or guest BSSID is locally administered (`a4:2b:b0` vs `a6:2b:b0`).
- An ISP router plus a different-brand extender with the same SSID and security.
- A Wi-Fi 6E router with WPA3/MFPR on 6 GHz (mandatory there) beside WPA2 on 2.4 GHz.

The same tests also flag mesh nodes from different OUI batches, campus or eduroam access points
across vendor generations, public SSIDs such as xfinitywifi, and OWE-transition pairs.

**Fix.**
- Mask the locally-administered bit, and skip the vendor comparison for locally administered
  addresses.
- If the security is identical across OUIs, report that as informational or a warning, not a
  failure.
- Ignore MFPR when the MFPR BSS is on 6 GHz or is the OWE half of a transition pair.
- Judge everything relative to the connected BSSID.

**Working tree.** The LA-bit mask is added, and the OUI and PMF reasons now carry severity warning
("Caution"). The 6 GHz and OWE PMF cases are still flagged.

### F10 (major): an evil twin of a hidden SSID passes

**Problem.** Twins are selected by SSID only (`:338-349`). The connected BSSID is never required to
be among them.

**Verified.**
- The phone is on the hidden SSID "Corp". Its own BSS is listed with SSID "", so it is left out.
- An attacker broadcasts "Corp" openly.
- The check PASSES with `"Corp" is advertised by exactly one access point (de:ad:be:ef:00:01,
  -40 dBm)`, which is the attacker's AP.
- If there is no visible clone, twins is empty and the check says "the cached results are stale",
  an invented reason.
- The same happens for an SSID with leading or trailing spaces: `_cleanSsid` trims it (`:224`), but
  scan SSIDs are not trimmed.

**Fix.**
- Seed the twin set with the access point matched by BSSID.
- Treat a visible BSS that advertises a hidden network's name as a finding: critical if it is open.
- State the real reason.
- Normalise SSIDs the same way on both sides.

**Working tree.** Unchanged.

### F11 (major): the NXDOMAIN probe can pass without asking the network

**Problem.** The canary is a `.invalid` name (`:28`, `:218`), and any SocketException counts as
NXDOMAIN (`:336`).

**Scenarios.**
- RFC 6761 lets stub and caching resolvers answer `.invalid` themselves: Unbound's default
  local-zone, systemd-resolved. The network's resolver is never asked, and an ISP resolver that
  rewrites NXDOMAIN passes with "correctly returned NXDOMAIN".
- EAI_AGAIN and EAI_FAIL (SERVFAIL, REFUSED, resolver down) also throw SocketException. They are
  printed as a measured NXDOMAIN (`:282`).
- The name is not absolute. If the DHCP search domain has a wildcard record, the canary resolves
  and the check says "This resolver fabricates DNS answers".

**Fix.**
- Use a random label under a real TLD, written as an absolute name (trailing dot).
- Classify the OSError: EAI_NONAME is NXDOMAIN; anything else is unavailable.
- Optionally query the resolvers listed in the reader's `dnsServers` directly over UDP.

**Working tree.** A random `.com` canary is added. The SocketException and search-domain problems
remain.

### F12 (major): History says "Safe" for a scan the dashboard called inconclusive

**Problem.** `ScanHistoryEntry` (`:9-24`, `:39`) and its JSON (`scan_history_model.dart:64-78`)
keep `score` but none of `blockedByNetwork`, `unmeasured` or coverage, and no verdict.

**Scenario.**
- A corporate network blocks cloudflare-dns.com. DNS is unavailable (cause network), and the
  dashboard shows 80/100 with "Inconclusive — this network blocked 1 of 6 checks".
- History shows the same scan as "80/100 (Safe)" (`history_list_item.dart:25-27`,
  `history_page.dart:286`, `:347`, `:376`).
- iPhone scores, which are out of 55, are averaged with 100-point Android scores and can be ranked
  "best scan".

**Fix.** Persist `isInconclusive` and `isPartial` (or the kind lists plus `measuredWeight`), and
the VerdictLevel once it exists. Decode older entries as unknown.

**Working tree.** History untouched.

### F13 (minor): tallies count checks the score excludes

`gradedCount` (`scan_result.dart:91-103`) includes unavailable checks, even platform and permission
ones that the scorer excludes.
- **Verified:** on an iPhone where every measurable check passed, the dashboard says "4 of 6 checks
  passed" while History says "4 of 4" (`scan_history_entry.dart:52`).
- `unavailableCount` (`:109`) puts network-blocked probes together with device limits, and
  `app_strings.dart:298` calls all of them "could not be measured on this device".
- `coverage` includes blocked weight.

**Fix.** Use verdict checks as the denominator, and report blocked and excluded checks separately.

### F14 (minor): a dead latency path is reported as a measured failure

When every sample fails (`network_probe_service.dart:561-569`), the check is FAILED rather than
unavailable with cause network. It never marks the score inconclusive, and it is tallied as a
measured failure.
- 1.1.1.1:443 is often blocked by corporate firewalls as DoH/DoT control.
- Some equipment uses 1.1.1.1 internally (for example a Cisco WLC virtual interface), which gives a
  fake ~2 ms pass.
- `addrs.first` (`:523`) may be IPv6 on a network with broken IPv6.
- The test at `calculate_security_score_usecase_test.dart:169-179` locks this behaviour in.

### F15 (minor): DNS integrity depends on reaching cloudflare-dns.com

When DoH is unreachable (`:277-297`), the whole check is unavailable with cause network: 20 points
count as zero and the score is marked "Inconclusive". The NXDOMAIN result that did run is thrown
away. Blocking DoH is a normal enterprise and parental-control policy.

**Fix.** one.one.one.one's answers are documented: 1.1.1.1 and 1.0.0.1, plus
2606:4700:4700::1111 and ::1001. Compare against that pinned set, use DoH only as a secondary
check, and report a partial result.

**Working tree.** A dns.google fallback is added. It is usually on the same block lists.

### F16 (minor): iOS users get Android wording and the wrong cause

The degraded path reuses Android text on iOS (`wifi_scan_service.dart:24-32`, `:100-116`):
- With location services off it says "Android will not release the network name".
- With location denied it implies that granting it reveals the security settings. At HEAD it never
  does on iOS.
- The cause is permission instead of platform (`:209-216`).

### F17 (minor): a NetworkInfo error throws away the whole scan

On the granted path, any NetworkInfo exception becomes a ScanException (`:175`), and five completed
probes are discarded. `getWifiIP` is IPv4-only on iOS. On IPv6-only Wi-Fi, with SSID and BSSID
unavailable (approximate location, or the entitlement not provisioned), the check at `:145`
reports "Not connected to a Wi-Fi network". Degrade instead, and use IPv6 or the reader's `onWifi`.

### F18 (minor): the dedupe window drops a re-scan whose verdict changed

`wifi_scan_bloc.dart:101-115` dedupes on identity only.
- A scan right after captive-portal sign-in (inconclusive becoming complete) is not saved. Neither
  is one that newly finds an evil twin within 2 minutes. History keeps the old verdict.
- With no SSID or BSSID, the key `gw|ip` collides across different networks that share a default
  subnet and lease, for example TP-Link's 192.168.0.1 and .100.
- The test at `wifi_scan_bloc_test.dart:121-143` only covers identical results.

**Fix.** Include the verdict or check statuses in the key.

### F19 (minor): legacy history keeps scores built from fabricated verdicts

Legacy entries are detected by the fabricated `'WPA2/WPA3'` value, which is mapped to null
(`scan_history_model.dart:5`, `:51-52`). But they keep `score` and `checksPassed`, which the old
build computed from the same invented verdicts (`isSecured: true`, Evil Twin `passed: true`).
Those scores still feed History's average, best scan and trend.
- A real network named "Unknown Network" is erased to null (`:9`, `:49`).
- Any future label that equals `'WPA2/WPA3'` exactly would also be erased.

**Fix.** Null the score and counts when the sentinel matches. Apply the sentinels only to entries
that lack the new schema's keys.

### F20 (minor): OSEN and DPP-only networks are reported as open

Authentication suites not in the parser's chain fall through to "Open — unencrypted" (`:147`).
Verified: OSEN is reported as open "with cipher CCMP". DPP-only is also reported as open.

The token-substring audit is otherwise clean:
- PSK, FT/PSK and PSK-SHA256 match only each other; so do SAE, FT/SAE and SAE_EXT_KEY; EAP,
  EAP-FILS and FT/EAP; OWE and OWE_TRANSITION.
- `[WPS]` collides with nothing.
- `[ESS][WPS]` is correctly reported as open.

**Working tree.** OSEN and DPP branches are added.

### F21 (minor): a null cause favours the network

An unavailable check with `cause == null` is excluded from the score
(`calculate_security_score_usecase.dart:156-160`). The public `SecurityCheck` constructor allows a
null cause, and the tests use it. Treat null as cause network, or assert that it is never null.

### F22 (minor): missing tests, a wrong comment and a wrong fixture

- No tests cover `WifiCapabilityParser`, `detectEvilTwin`, `checkEncryption`, the probe
  classification, `PermissionHandlerScanGate` or the history model round trip. F1 and F5–F11
  shipped with a green suite.
- `calculate_security_score_usecase_test.dart:37-41` copies the service's weak-tier list instead of
  calling it.
- The comment at `:266` says "30 of 100", but the test asserts 45.
- `wifi_scan_bloc_test.dart:56-58` claims a value of 95 from one passed 15-point check; the correct
  value is 100.

## Change map (HEAD 4ddab13 lines)

### Native current-connection reader merged with scan data
- `lib/features/wifi_scan/data/datasources/wifi_scan_service.dart:49-58`: inject a
  ConnectionReader (new data source) next to NetworkInfo, the scanner and the probes.
- `wifi_scan_service.dart:70-92`: read the snapshot alongside the radio. Stop when off Wi-Fi.
  Bind or verify the probe route (F2).
- `wifi_scan_service.dart:97-121`: the degraded path must still use the negotiated type. Android
  12+ `getCurrentSecurityType` needs no location permission, and iOS 15+ provides
  `NEHotspotNetwork.securityType`.
- `wifi_scan_service.dart:129-177`: merge the snapshot with the matched access point: SSID and
  BSSID fallback, RSSI, frequency and standard when the scan is unmatched. Set
  `securityUnavailableReason` only when both sources are missing.
- `wifi_scan_service.dart:181-202`: the iOS text "Apple does not expose the security settings" is
  false on iOS 15+.
- `wifi_scan_service.dart:209-216`: `_causeOf` returns platform even when the reader knew the type.
- `wifi_scan_service.dart:241-292`: grade the resolved security and say which source it came from.
- `wifi_scan_service.dart:313-418`: anchor the evil-twin check on the connected BSSID and the
  negotiated type.
- `lib/features/wifi_scan/data/models/wifi_info_model.dart:34-78`: `from()` must take the resolved
  security and the connection's radio figures. The unmatched branch (`:43-52`) currently drops
  everything.
- `lib/features/wifi_scan/data/datasources/access_point_scanner.dart:175-180`: normalise BSSIDs to
  two-digit octets, because iOS BSSIDs can drop leading zeros. `:182-190`: capture the scan
  `timestamp` so a stale scan can be detected.
- `lib/features/wifi_scan/domain/wifi_capability_parser.dart:71-157`: fix the RSN token (F5), TKIP
  (F6), OWE (F7) and PMF (F8) before the advertised parse refines the negotiated type.
- `lib/features/wifi_scan/data/repositories/wifi_scan_repository_impl.dart:17`, `:34`: the
  deadline must cover the reader's timeout plus bounded probes (F3).

### Verdict engine
- `lib/features/wifi_scan/domain/entities/scan_result.dart:72-120`: ScanResult gains `verdict`
  (constructor `:73-78`, fields `:80-83`, props `:120`).
- `lib/features/wifi_scan/domain/entities/security_check.dart:45-58`, `:74-82`, `:124-135`: add a
  severity for failures, and its props.
- `lib/features/wifi_scan/data/models/security_check_model.dart:4-15`: pass the severity; add a
  `.failed` constructor.
- `lib/features/wifi_scan/data/repositories/wifi_scan_repository_impl.dart:36-48`: compute the
  verdict after the score and put it into ScanResult.
- `lib/features/wifi_scan/data/datasources/network_probe_service.dart:129-163`: portal failures
  are a warning (inconclusive until sign-in). `:223-231`, `:302-311`: grade the DNS failure.
  `:431-459`: TLS critical versus unavailable (F4). `:561-570`: latency never affects the verdict.
- `wifi_scan_service.dart:273-291`: encryption severity: open and WEP critical, WPA and TKIP a
  warning.
- `wifi_scan_service.dart:387-395`: evil-twin severity: an open/encrypted mix is critical;
  OUI and PMF are a warning. Otherwise the F9 false positives become a headline "Not secure".
- `lib/features/history/domain/entities/scan_history_entry.dart:10-24`, `:26-52`, `:55-69`: store
  the verdict level and the inconclusive/partial flags (F12).
- `lib/features/history/data/models/scan_history_model.dart:13-27`, `:37-62`, `:64-78`,
  `:80-96`: serialise them; old entries decode as unknown.
- `test/features/wifi_scan/wifi_scan_bloc_test.dart:38-63`: the ScanResult fixture must supply
  `verdict`.

### New SecurityCheckKind `proxy`
- `lib/features/wifi_scan/domain/entities/security_check.dart:8`: add the enum value.
- `lib/features/wifi_scan/domain/usecases/calculate_security_score_usecase.dart:93-101`: weight
  (0 if it is informational), the table at `:54-62`, and the never-emitted loop at `:180-183`
  (the check must be emitted on every platform or it counts as unmeasured).
- `wifi_scan_service.dart:73-79`, `:86-90`: emit the proxy check from the reader's proxy fields.
- `network_probe_service.dart:111-118`: Dart's HttpClient ignores the system proxy, so the probes
  go direct. Record that in the details, or honour or compare the proxy.
- `test/features/wifi_scan/calculate_security_score_usecase_test.dart:51-61`: `_all()` would build
  `proxy` as a passed verdict; make it informational, as production does.

### Ungraded encryption state
- `lib/features/wifi_scan/domain/entities/wifi_info.dart:3-16`: add a tier for "Personal, version
  not reported" (iOS personal; Android PSK without a matched scan).
- `security_check.dart:76-82`, `:121`, `:124-135`: add an `ungraded` flag, and exclude it from
  `isPartialCredit` and from props.
- `calculate_security_score_usecase.dart:106-119`: credit null for that tier. `:123-129`: zero
  earned points. `:142-176`: exclude from both sides of the ratio and record it. `:185-199`: return
  it.
- `scan_result.dart:13-28`, `:51-52`, `:57`, `:67-68`: add an `ungraded` list to SecurityScore,
  and update `isComplete`, `isPartial` and props.
- `wifi_scan_service.dart:244-252`, `:273-280`, `:286-290`: report ungraded as a pass, not as
  unavailable.
- `wifi_capability_parser.dart:42-46`: `isSecured` is true for the new tier.
- `security_check_model.dart:4-15`: pass the flag through.
- `wifi_info_model.dart:61-64`: label and cipher for an ungraded tier.
- `calculate_security_score_usecase_test.dart:28-47`: `_encryption()` maps a null credit to
  unavailable, which models the new tier wrongly.

### WifiInfo fields `securitySource`, `privateDnsActive`, `privateDnsServer`, `proxy`, `wpsEnabled`
- `wifi_info.dart:20-40`, `:42-59`, `:62-81`: the fields, a SecuritySource enum, and props.
  Name the WPS field `wpsAdvertised`: a scan shows only that the WPS IE is present, not whether PIN
  mode is enabled.
- `wifi_info_model.dart:6-25`, `:34-42`, `:43-52`, `:55-77`: constructor, `from()` parameters,
  the unmatched branch (it must keep the reader-only fields), and the matched branch (WPS and
  source).
- `wifi_capability_parser.dart:13-20`, `:22-38`, `:50-56`, `:150-156`: CapabilityParse gains the
  WPS flag from `[WPS]`.
- `wifi_scan_service.dart:153-162`, `:170-173`: pass the fields through, including on the
  degraded catch path.
- `network_probe_service.dart:216-321`: with Private DNS in strict mode the system resolver is not
  this network's resolver. The details must not say "this network's resolver".

### Outside data/domain (for completeness)
- `lib/features/security_report/domain/check_display_info.dart` and
  `lib/features/wifi_scan/presentation/pages/dashboard_page.dart:197-203`: these exhaustive
  switches need `proxy`.
- `lib/features/wifi_scan/presentation/bloc/wifi_scan_bloc.dart:117-131`: write the verdict and
  flags to history.
- History widgets: label rows by stored verdict or inconclusive status, not by score alone.
- Native halves of the reader: `android/app/src/main/kotlin/.../MainActivity.kt` and
  `ios/Runner/AppDelegate.swift`.

## Environment note

During the audit, `/System/Volumes/Data` had only about 280–340 MiB free. Background
`flutter build` runs may fail with "No space left on device".
