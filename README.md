# SpotSafe (CheckMyWifi)

SpotSafe answers one question: **is the Wi-Fi this phone is connected to secure?** It is a Flutter app for Android and iOS with no backend. Every value it shows comes from a measurement made on the device, or is reported as unavailable with the reason.

This README records what a review of the app found in December 2026, what was changed, and what the platforms still do not allow. Detailed research notes and audits are linked at the end.

## How the answer is reached

### The verdict comes first

The headline is a verdict with four levels: **Secure**, **Caution**, **Not secure** and **Unconfirmed** (`VerdictLevel.inconclusive` in code). It is decided from the findings by `EvaluateSecurityVerdict` (`lib/features/wifi_scan/domain/usecases/evaluate_security_verdict.dart`), in this order:

1. Any critical finding makes the network **Not secure**: an open or WEP link, TLS certificates rejected by every site that answered (unless the device clock looks wrong), DNS answers for a real domain that point somewhere else, or an evil twin that offers an open copy of the network. A rejected certificate beside a verified one is only a warning. TLS and DNS results count only when they were measured over this Wi-Fi.
2. A captive portal makes the verdict **Unconfirmed** until the user signs in. Before sign-in a portal intercepts DNS and HTTPS by design, so TLS and DNS failures behind it are not treated as attacks.
3. If a required check could not be measured, the verdict is **Unconfirmed**, even when warnings were also found. The required checks are encryption, the TLS certificate, DNS integrity and the captive portal. A check that travelled through a VPN or over mobile data does not count as measured, even when it passed, because it tested that path and not the Wi-Fi.
4. Any warning makes it **Caution**. Warnings include legacy WPA/TKIP, Enhanced Open (OWE, encrypted but unauthenticated), a proxy set for the network, and an evil-twin pattern that a mesh system could also explain.
5. Otherwise it is **Secure**.

A VPN does not make the network better or worse, so it never turns a warning or a critical finding into a pass. Its usual effect is the opposite: with the probes inside the tunnel, the Wi-Fi's own path goes untested and the verdict is Unconfirmed until the VPN is off. Beside a critical finding no reason suggests turning a VPN or Private DNS off, because a new scan could not lift that verdict.

### The score is secondary

The 0–100 score is a weighted summary and never the answer. Weights: encryption 30, DNS integrity 20, captive portal 15, TLS certificate 15, evil twin 15, latency 5. The VPN and proxy checks are informational and weigh nothing. A check that could not run because of the platform, a permission or the device (for example its clock), or that travelled over another path than the Wi-Fi, is left out of both sides of the ratio. A check that the network blocked counts as zero. When every weighted check was left out, the score is empty rather than 0. Blocked checks are never left out, so a scan whose counted checks were all blocked scores 0.

### What is measured, and where it comes from

| Check | Source |
|---|---|
| Encryption | The security type the phone actually negotiated, from the operating system (Android 12+, iOS 15+), refined by what the access point advertises in scan results (Android only). |
| Evil twin | Other access points in the scan list broadcasting the same name. Android only: iOS gives apps no scan list. |
| Captive portal | An HTTP request to connectivity-check URLs, plus the operating system's own portal and validation flags on Android. |
| DNS integrity | Random names that must not exist (an answer means the resolver invents results), and a name with fixed, published addresses. |
| TLS certificate | TLS handshakes with two well-known hosts, graded together. Off a portal, a certificate rejected by every host that answered means interception; a rejection beside a verified host is a warning; an expired or not-yet-valid certificate with no host verified leaves the check unconfirmed, because a wrong device clock looks the same. |
| Latency | Round-trip time; not a security property and ignored by the verdict. |
| Proxy, VPN, Private DNS, WPS | Proxy and VPN are read from the operating system on both platforms; Private DNS only on Android 9 and later. WPS comes from the access point's advertised capabilities in the scan list, so it is Android only. WPS is reported, not graded. |

On Android the probes are bound to the Wi-Fi network (`ConnectivityManager.bindProcessToNetwork`). Without this, Android sends traffic over mobile data while the Wi-Fi has a captive portal or no validated internet, and every probe would describe the mobile network. On iOS the probes are not bound: they use dart:io sockets and follow the default route. iOS can bind a socket natively (`IP_BOUND_IF`, or a required interface type in Network.framework), but SpotSafe does not. When the probes travelled over mobile data, Ethernet or a VPN, they are reported as not having tested the Wi-Fi, are left out of the score, and make the verdict Unconfirmed. That happens on Android too when a VPN does not allow apps to bypass it, because Android then refuses the binding.

### Platform support at a glance

| | Android 12+ | Android 7–11 | iOS 15+ |
|---|---|---|---|
| Negotiated security type | Yes, even without location permission | No | Open, WEP, Personal or Enterprise only, and only with precise location and the Wi-Fi entitlement |
| WPA version, transition mode, cipher | WPA3 (SAE) vs WPA/WPA2 (PSK) from the negotiated type, even without location; WPA vs WPA2, transition mode and cipher from the scan list (precise location) | From the scan list (precise location) | Never |
| PMF | From the scan list: always on Android 14+, only sometimes on 12–13 | Never printed; implied only by WPA3, OWE or 192-bit suites | Never |
| Evil-twin check | Yes (precise location) | Yes (precise location) | Never |
| Network name and BSSID | Precise location | Location permission (precise from Android 10); none on Android 7.0–8.0 | Precise location and the Wi-Fi entitlement |
| Probes over the Wi-Fi | Bound to the Wi-Fi | Bound to the Wi-Fi | Default route |

On iOS, "Personal" covers WPA, WPA2 and WPA3 alike. SpotSafe reports it as encrypted with the version unknown and does not grade it, rather than guessing.

## What the review found

The logic audit and its verification read the code at commit `4ddab13`. The presentation audit and its verification read the working tree while the changes described below were being made. For files already being edited, they describe that work in progress, not `4ddab13`. Each item below was confirmed by reading the code and, where it depends on platform behaviour, the platform sources. Independent agents then tried to refute each finding.

### Build and setup blockers

- **The app did not compile.** `app_theme.dart` used `CupertinoPageTransitionsBuilder` without importing Cupertino.
- **iOS never received the Wi-Fi details.** `Runner.entitlements` contained the `wifi-info` entitlement, but no build configuration referenced it (`CODE_SIGN_ENTITLEMENTS` was missing). `NEHotspotNetwork.fetchCurrent` returns nil without it.
- **iOS location permission could never be granted.** permission_handler compiles location support only when a location macro such as `PERMISSION_LOCATION_WHENINUSE=1` is defined, and the Podfile defined none. Without one, permission_handler reports location services as off and the permission as denied, and a request returns "permanently denied" without showing a prompt. The dashboard therefore told iPhone users that location was switched off.
- **Android 12 and older could never pass the permission gate.** The gate required "Nearby Wi-Fi devices", a permission that exists only from Android 13. permission_handler reports it as denied, with no dialog, on older versions. Location alone is what Android needs for scans and the network name; the nearby permission never replaces it.

### Wrong answers

- **The score decided the answer.** Scores above 70 read "Safe", so a WEP network (73) or a network with an intercepted TLS certificate (85) was called safe.
- **Encryption came only from the scan list.** The connected access point had to be found in a cached, throttled scan by BSSID. When it was missing, encryption was unknown, although the operating system already knew the negotiated type.
- **Several capability strings were misread.** Android 7–9 print `[WPA2-PSK-CCMP]` without an RSN token, and the parser called that legacy WPA. TKIP-only WPA2 was graded as modern WPA2. The hidden, encrypted half of an OWE transition pair was called open. A missing PMF token was reported as "PMF absent", although Android 12–13 print the token only in some configurations and older versions never do. Passpoint sign-up (OSEN) and DPP networks were called open.
- **The probes often measured mobile data, not the Wi-Fi** (see binding above).
- **The DNS check could pass on a network whose resolver rewrites "does not exist" answers.** Its canary used the `.invalid` top-level domain, which a router running Unbound answers itself without asking upstream and which rewriters that match only `www.` names ignore, and every lookup error counted as "does not exist". The comparison step depended on reaching a DNS-over-HTTPS server, which many networks block.
- **TLS errors were all reported as interception.** A handshake had no deadline, so one stall could discard the whole scan. A connection closed during the handshake, a wrong device clock or a captive portal that answered port 443 itself all read as "certificate not trusted".
- **The evil-twin check had false alarms and blind spots.** Dual-band routers with locally administered BSSIDs, extenders from another manufacturer and 6 GHz radios were flagged. A clone of a hidden network passed, because twins were matched by name only.
- **A verdict could outlive its network.** The app measured once and never again by itself. After the phone joined another Wi-Fi, the dashboard and the report kept showing the old network's verdict, and the report kept it as its headline even after a rescan failed.
- **Wi-Fi calling looked like a VPN.** Any `ipsec` interface with a routable address counted as a VPN tunnel, and the dashboard and the report then showed a green "VPN active" label.

### Misleading presentation

- History and the insight card coloured results by score band, and History ignored blocked probes, so a scan the dashboard called "Inconclusive" could read "Safe" in History. The report badge was green whenever no check had failed outright.
- The app asked for permission again on every cold start, and onboarding erased a fresh denial. Both push Android users into a permanent denial.
- Approximate location was treated as granted, yet the scan list and network name need precise location.
- Counts such as "4 of 6 passed" included checks that were never measured, and network-blocked checks were blamed on "this device".
- An unused iOS "Always" location string promised to analyse nearby networks, which iOS does not allow, and a local-network purpose string described a probe that never touches the local network.

## What changed

### Build and setup

- Fixed the Cupertino import, so the app compiles.
- `CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements` is set for Debug, Release and Profile.
- The Podfile defines `PERMISSION_LOCATION_WHENINUSE=1`. The Flutter tool ran its iOS migrations: CocoaPods integration, Swift Package Manager integration (the Runner target now links the generated, gitignored `Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage`, which supplies shared_preferences), the UIScene lifecycle, and a minimum iOS version raised from 13.0 to 15.0; `AppDelegate.swift` registers the plugins and the connection channel from the implicit engine.
- `Info.plist` has one location purpose string that says what is read and why. The unused "Always" key and the local-network key are gone, because no probe touches the local network.
- The Android manifest no longer declares `NEARBY_WIFI_DEVICES`.

### The answer

- `EvaluateSecurityVerdict` decides the verdict from the findings, with reasons in plain language. Every failure carries a severity: critical leads to Not secure, warning to Caution.
- The verdict sets the colour and label of the dashboard hero, the report header, history rows and the featured history card. The insight card's frame and badge take the verdict's colour. Its lines and the check cards take their colour from how the verdict reads each check. A check card's label is the check's own result. History's detail sheet names the verdict. The score ring is neutral wherever a verdict colour does not apply, and History's average is neutral because an average is not a verdict. Home leads with the network name, the verdict chip and the verdict card. The score ring comes after them, smaller.
- Counts read "passed of measured". Checks that gave no result are counted by cause, in separate lines: this device could not measure them, they could not be confirmed (certificate dates that do not fit the clock), they did not travel over this Wi-Fi, or the network blocked them.
- A security type whose version the system does not report is a pass marked ungraded, not a guessed grade. This covers iOS "Personal" and "Enterprise", and Android PSK or EAP with no matching scan result.

### Reading the connection

- A native connection reader answers on the `com.sun2.checkmywifi/connection` channel: `android/app/src/main/kotlin/com/sun2/checkmywifi/ConnectionReader.kt` and `ios/Runner/AppDelegate.swift`. On both platforms it reports the negotiated security type (Android 12+, iOS 15+), the network name and BSSID, proxy and PAC settings, whether a VPN carries the default route, and the default route itself. Android also reports signal, frequency, link speed, Wi-Fi standard, its validated and captive-portal flags, Private DNS and the DNS servers. iOS also reports the location authorization and precision.
- `SecurityResolver` merges the negotiated type with what the access point advertises. The negotiated type decides; the advertised capabilities only refine it (WPA vs WPA2, transition mode, cipher, PMF, WPS).
- `WifiCapabilityParser` was rewritten around Android's real capability strings from Android 7 to 16: bracketed groups, exact suite names, ciphers matched by prefix (Android 16 prints `CCMP-128`), TKIP-only and TKIP-still-accepted networks, both faces of OWE transition, PMF from the `[MFPR]`/`[MFPC]` flags wherever Android prints them or else from what the suite requires (a missing flag means "PMF absent" only on Android 14 and later), `[WPS…]` variants, and unknown suites reported as unknown instead of open.
- An access point that still accepts TKIP beside a stronger cipher keeps its pass but loses 0.25 of the encryption credit, because its broadcast traffic uses TKIP.

### Probes

- On Android the process is bound to the Wi-Fi network for the scan and released afterwards, however the scan ends. Probes that still travelled through a VPN or over another network are reported as not having tested the Wi-Fi. What they found there is kept in the detail text. The captive-portal check then falls back on Android's own flags for the Wi-Fi.
- **DNS:** two fresh random canaries (`www.<random>.com.` and `<random>.com.`, absolute names) must not resolve, and `one.one.one.one` must resolve to its published addresses. A lookup error counts as "does not exist" only for name-not-found error codes. A pass needs the pinned name to resolve in the same run, because Android reports every lookup failure with the same code. A canary that resolves, or a pinned name that points to nowhere (`0.0.0.0`, `::`, loopback) or to a device on the local network, is a warning, because content filters do all of these. Any other wrong address is critical. An IPv4 address wrapped in IPv6 is judged as the IPv4 address. DNS-over-HTTPS is no longer needed.
- **Private DNS:** when the user named a provider, Android sends every lookup there, so this network's own DNS server cannot be tested. The check is then unavailable and the verdict Unconfirmed. Automatic Private DNS still uses the network's server, so the check runs as usual.
- **TLS:** each host has one budget covering connect and handshake, and the socket is destroyed on timeout. The presented certificate is captured even when rejected. Each host is verified, rejected, clock-suspect or unreachable, and the hosts are graded together. Verified certificates name their issuer, so an unexpected one such as a firewall vendor's is visible.
- **Captive portal:** a 2xx or 3xx other than the expected answer is a portal, as Android decides it, and so are 511 and 407. After a near-empty 200 or any other 4xx or 5xx, the check is unconfirmed. The page is read as raw bytes, because a sign-in page that is not valid UTF-8 used to fail the probe instead of being recognised. The response's `Date` is used only from a genuine Google 204.
- **Clock:** on Android, the clock rule needs every site that answered to reject its certificate. It also needs the device clock to be a day or more away from the time Google's connectivity check reports. The result is then Unconfirmed and names both explanations: a wrong clock, or a network faking the time and the certificates. A verified site proves the clock right, so the rule never applies then. It applies only to certificates met on the Wi-Fi's own path without a portal, because only a genuine Google 204 supplies the time. On iPhone the sign-in page check asks Apple's page, whose time is not used, so the rule does not apply there.
- **Latency:** no completed sample means unavailable, not failed. IPv4 is preferred.
- **HTTPS downgrade** ([#27](https://github.com/saty-a/checkmywifi/issues/27)): asks `github.com` and `pypi.org` over plain HTTP, without following redirects. Both only ever answer with a redirect to HTTPS on the same host. If every site that answered was answered by something else (a page, a redirect to plain HTTP or to another host), the check fails as a warning: an SSL stripping attack does that, and so does a content filter. One site replaced beside one untouched reads not measured. Behind a sign-in page the finding is set aside, because a portal answers plain HTTP by design. The check has no weight in the score and only moves the verdict to Caution. Both hosts are exempt from the cleartext ban on Android and iOS. It has not been run on a phone.
- Each network probe has a 14-second budget, the whole measurement 20 seconds inside the binding, and the scan 30 seconds overall. The quick reads have budgets too. The VPN interface list, the permission status and each address read behind the encryption check get 3 seconds, and the access-point scan gets 8. A read that runs over leaves that field empty or that check unavailable, and the probes that finished are kept. The permission status reads before the measurement get 3 seconds each as well, and the prompt waits for the user. When one runs over, the scan ends with the message for an unreadable permission state.

### Evil twin

- The connected access point is found by BSSID. When the scan lists its beacon, which carries no name, the network is known to be hidden, and a visible clone of it is caught: critical when the clone is open, a warning otherwise ([#15](https://github.com/saty-a/checkmywifi/issues/15) lists when this fails). The hidden-network rule skips radios with the connected access point's manufacturer prefix, or an address derived from it, and takes them for the network's own radios. An open one can still be critical under the rule below. When the scan shows the network is hidden, an extender or mesh node of another brand may appear with the name. The check then flags it with a warning.
- An open access point beside encrypted ones with the same name is critical. The two faces of an Enhanced Open network count as one network, including the 6 GHz radio that carries no transition marker, but only when they come from the same router or vendor. An attacker's own Enhanced Open radio does not excuse an open clone beside it.
- When the scan missed the connected access point, the security type the phone reports stands in for it. When several radios use the name but fewer than two can be read, the check is unavailable rather than passed.
- Locally administered BSSIDs (guest networks, extra bands) are left out of the manufacturer comparison. Unless the scan shows the network is hidden, differing manufacturers pass with a note, because extenders and mesh nodes of another brand do the same.
- A PMF downgrade is a warning, read only on Android 14 and later, and never against 6 GHz, Enhanced Open or open radios.

### VPN and proxy

- VPN status comes from the operating system: whether the default network is a VPN on Android, and whether the preferred interface is a tunnel on iOS. The interface-name heuristic is only a fallback and no longer counts `ipsec`. The text about what a VPN protects is conditional, because ad blockers and firewalls also use the VPN slot.
- A new informational Proxy check reports an HTTP proxy or a proxy auto-config file set for the network. On Android it is the Wi-Fi network's own proxy setting. When the Wi-Fi sets none and no VPN is the default network, a device-wide proxy (set by device management or `adb shell settings put global http_proxy`) is reported instead. A VPN's proxy is never used. iOS reports only the proxy of the connection it uses for internet, so on iPhone the check is "unknown" unless that is the Wi-Fi. A proxy is a warning: it turns a verdict that would otherwise be Secure into Caution.

### Permissions and flows

- The permission gate needs only precise location, on every Android version. After a request it reads the status again, because Android's request result reports approximate location as granted. On iPhone the gate still accepts approximate location ([#21](https://github.com/saty-a/checkmywifi/issues/21)).
- Onboarding uses the same gate, keeps a fresh denial on screen, and has its own state for location services being off. The dashboard no longer asks again on every cold start; only the permission notice's button asks.
- The Nearby page never prompts on iPhone, explains Android's scan throttling, and cannot spin forever. Each blocker has its own message and, where the app can help, a Grant, Open Settings or Retry button. iPhones and unsupported devices get no button.
- The scan bloc runs one scan at a time and survives a permission call that throws.
- When the app returns to the front, it scans again if the result is more than 30 seconds old, the last scan failed, or a permission changed meanwhile. It never prompts by itself.
- Home and Reports show the date and time of the measurement. A failed scan removes the old verdict from both.
- On iPhone, a missing security type now names Location Services when the device-wide switch is off, instead of blaming the app's own permission.
- The onboarding pages scroll when they do not fit, and the insight card's header no longer overflows on narrow phones.

### History

- Each entry stores the verdict. Entries from the oldest build are recognised by their schema and lose their invented scores; a real network named "Unknown Network" keeps its name.
- The duplicate filter includes the verdict and the score, and resets when history is cleared. A manual scan is skipped only within two minutes of an identical one on a network that has a name. A rescan the app starts by itself when it returns to the front is recorded only when it found something new. After each start the filter is filled from the newest stored entry, and the scan the dashboard starts counts as an automatic one, so a start that finds the same network, verdict and score as the newest entry adds nothing. Entries store the checks that gave no result by cause, so the detail sheet can name them. Older entries keep their single total.
- Future timestamps read "Just now". Dates always use Flutter's built-in US English format, such as "Dec 11, 2026", because the app adds no localizations. Only the detail sheet's clock follows the device's 12- or 24-hour setting.

## Limits that remain

These come from the platforms and from Wi-Fi itself, not from the app. What the app could still do is listed under [Not done](#not-done).

- **iOS reports only four security types.** WPA, WPA2 and WPA3 personal are indistinguishable, and there is no cipher or PMF information.
- **iOS has no scan list**, so there is no evil-twin check on iPhone.
- **iOS trusts certificate authorities the user installed and fully trusted** for dart:io connections. A network that requires installing its own root certificate can intercept TLS without SpotSafe noticing on iPhone. On Android, dart:io ignores user-installed authorities, so such interception is caught.
- **Android 7–11 do not report the negotiated security type.** Encryption then depends on finding the connected access point in the scan list, which needs precise location and location services. Android 9+ throttles scans to four per two minutes.
- **A shared Wi-Fi password protects you from outsiders, not from other people who know it.** On a WPA2-Personal network, anyone who knows the password and captures the four-way handshake when your phone joins can decrypt your traffic ([Wireshark: decrypting 802.11](https://wiki.wireshark.org/HowToDecrypt802.11)). SpotSafe cannot detect that, so "Secure" on such a network means the link is encrypted, not that it is private from everyone on it.
- **A hidden network can look visible** ([#15](https://github.com/saty-a/checkmywifi/issues/15)). On Android 12–13 the scan list may keep only the answer to the phone's own probe, and on any version the scan may miss the connected access point. An encrypted clone of the network is then not flagged. An open clone still is. On Android 7–11, when the scan misses the connected access point, an open clone can leave the evil-twin check unavailable instead.
- **A BSSID is not proof of anything.** Any device can broadcast any address, so the evil-twin check can show that something is wrong but never that nothing is.
- **The iOS Simulator always returns no Wi-Fi details.** `NEHotspotNetwork.fetchCurrent` needs a real device.

## Setup and manual steps

- **iOS signing.** No `DEVELOPMENT_TEAM` is set. Choose a team in Xcode. The *Access Wi-Fi Information* capability needs a paid Apple Developer Program team; a free personal team cannot sign the `wifi-info` entitlement and provisioning fails. Enable the capability on the App ID; Xcode does this automatically for managed profiles.
- **Precise location.** On iOS, the user must allow precise location for the network name and security type. On Android, precise location is needed for the scan list, the network name and the BSSID.
- **App name.** The home-screen name and the iOS permission prompt now say "SpotSafe" (`CFBundleDisplayName` and `android:label`). Revert these two values if the store name should differ.
- **Flutter version.** `pubspec.yaml` now requires Dart 3.13.7, which ships with Flutter 3.47.9. Earlier releases read an outdated certificate store on Android 14 and later and can report valid certificates as interception.
- **Build warnings** ([#19](https://github.com/saty-a/checkmywifi/issues/19)). Flutter warns that it will soon need Gradle 9.1.0, Android Gradle Plugin 9.0.1 and Kotlin 2.3.20; the project uses 8.14.0, 8.11.1 and 2.2.20. The Flutter tool also added `android.builtInKotlin=false` and `android.newDsl=false` to `android/gradle.properties`. Neither affects behaviour today.

## Testing

Run from the project root:

```sh
dart analyze lib test
flutter test
flutter build apk --debug
```

At the end of this work `dart analyze` reported no issues and `flutter test` passed 1,377 tests with none skipped. The Kotlin connection reader compiles (`./gradlew :app:compileDebugKotlin` from `android/`), the debug APK builds, and `AppDelegate.swift` type-checks (`swiftc -typecheck -target arm64-apple-ios15.0-simulator`) against the iOS 26.5 simulator SDK, the only one installed, with iOS 15.0 as the deployment target. A full iOS build was not run.

The tests cover the capability parser against real capability strings from Android 7 to 16, the security resolver, every check's pass, fail and unavailable paths, the probes' error classification (DNS error codes, TLS outcomes, portal responses, clock skew), the verdict rules, the score, history migration and duplicate filtering, the permission gate, rescans when the app returns to the front, and the screens' handling of old and failed results.

### Android emulator run

An earlier build of these changes was run on an emulator with API level 37, whose built-in network "AndroidWifi" is open. The changes made after that run, which are the handling of VPN and mobile-data paths, the later evil-twin rules and the rescans when the app returns to the front, are covered by automated tests only.

- With precise location, the dashboard said **Not secure** with the reason "Open network — no encryption" and a score of 70. The report showed the DNS canaries returning no address, `one.one.one.one` resolving to its published addresses, the issuer of the verified TLS certificates, and a genuine 204 from the portal check.
- With location revoked, the verdict was still Not secure, because Android 12 and later report the negotiated security type without location. The name read "Unknown network" and the evil-twin check was left out of the score (65 = 55 of 85 points). The app did not prompt on launch.
- With approximate location only, the app still asked for precise location.
- With Wi-Fi off, the scan reported "Not connected to a Wi-Fi network" and wrote nothing to History.
- Upgrading from approximate to precise location from the in-app notice rescanned and restored the name and the evil-twin check.

### Still to test on real devices

- A WPA2-Personal and a WPA3 network on Android 14 or later, Android 12–13 and Android 7–11, and on an iPhone signed by a paid team.
- A hotel or café network with a sign-in page, before and after signing in.
- A mesh system or a router with an extender, to confirm no false evil-twin warning.
- A VPN app, with and without its "block connections without VPN" setting, a proxy set on the Wi-Fi network, and Private DNS with a named provider.
- Joining another Wi-Fi in the system settings and returning to the app, to see the automatic rescan.
- A phone with its clock set wrong, to see the clock message.
- An iPhone that prefers mobile data while on weak Wi-Fi, to see the probe-path message.

## Research and audit notes

The `docs/` folder holds the evidence behind the changes. The audits describe the code as it stood when they ran, so their line numbers and some findings are out of date; this README is the current summary.

- [Android Wi-Fi platform facts](docs/android-wifi-platform-facts/README.md), with its [independent verification](docs/android-wifi-platform-facts/skeptic-review/README.md)
- [iOS Wi-Fi platform facts](docs/ios-wifi-platform-facts/README.md), with its [independent verification](docs/audits/2026-12-11-ios-wifi-platform-facts-verification/README.md)
- [Network probe facts](docs/network-probe-facts/README.md): DNS canaries, TLS errors, clock skew, captive portals, with its [independent verification](docs/network-probe-facts/skeptic-review/README.md), which corrects C1, C1b, C5b and C7
- [Logic audit](docs/audits/2026-12-10-wifi-scan-data-domain/README.md), with its [verification](docs/audits/2026-12-10-wifi-scan-data-domain/verification/README.md)
- [Presentation audit](docs/audits/2026-12-10-presentation/README.md), with its [verification](docs/audits/2026-12-11-presentation-audit-verification/README.md)

## Not done

- **SpotSafe's probes are not bound to the Wi-Fi on iOS** ([#12](https://github.com/saty-a/checkmywifi/issues/12)). They use dart:io sockets, which follow the default route; binding would need native networking code (`IP_BOUND_IF` or Network.framework). If the phone sends traffic over mobile data or a VPN, the probes say so and the verdict is Unconfirmed, unless the link is open or WEP, which makes it Not secure.
- **Attacks inside the local network** ([#13](https://github.com/saty-a/checkmywifi/issues/13)). SpotSafe does not look for attacks inside the local network that leave DNS and TLS alone, such as ARP spoofing: none of its probes looks at the local network.
- **DNS answers can come from Android's cache** ([#14](https://github.com/saty-a/checkmywifi/issues/14)). After the first scan, Android may answer `one.one.one.one` from its per-network cache, so a resolver that starts lying later is missed until the entry expires. A fix would look up a fresh random name under a domain whose answer is known, or use `DnsResolver` with `FLAG_NO_CACHE_LOOKUP`.
- **Enhanced Open networks that mix router brands are flagged as critical** ([#16](https://github.com/saty-a/checkmywifi/issues/16)). The open and the encrypted radio then share no manufacturer prefix and look like a clone.
- **A network change is not noticed until the next scan** ([#17](https://github.com/saty-a/checkmywifi/issues/17)). The app scans again when the user asks. On return to the front, it rescans if the result is more than 30 seconds old. It also rescans on return after a failed scan or a permission change. A switch to another Wi-Fi while the app stays open leaves the old verdict on screen. So does a switch after which the app returns within 30 seconds of the last scan, for example from quick settings.
- **On iPhone, approximate location counts as granted** ([#21](https://github.com/saty-a/checkmywifi/issues/21)). iOS then hides the network name and security type, and the app shows no permission notice for it.
- **A full iOS build** has not been made, and nothing has been tested on a real phone ([#18](https://github.com/saty-a/checkmywifi/issues/18)).

Open work and the findings above are tracked in the [GitHub issues](https://github.com/saty-a/checkmywifi/issues).
