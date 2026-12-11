# iOS Wi-Fi platform facts: independent verification (B1-B8)

Date: 2026-12-11. Second-opinion check of the iOS facts B1-B8 in
`docs/ios-wifi-platform-facts/README.md`. Every fact was checked again against primary sources
that were read or fetched for this check. No source file was changed.

## Method

- iOS 26.5 SDK headers shipped with Xcode 26.6 (build 17F113): `NEHotspotNetwork.h`,
  `NEHotspotHelper.h`, `CaptiveNetwork.h`, `CFProxySupport.h`, `SCSchemaDefinitions.h`,
  `CLLocationManager.h`, `SecTrust.h`, `resolv.h`, `libresolv.tbd`, Network.framework
  `interface.h` and `path.h`, plus the Network and NetworkExtension Swift interfaces.
- `swift-synthesize-interface` for the NetworkExtension Swift API, and `swiftc -typecheck` against
  the iOS SDK.
- developer.apple.com pages (read through their JSON form): API reference, TN3125, TN3179, the
  build settings reference, "Diagnosing Issues with Entitlements", "Adding capabilities to your
  app". Also Developer Account Help, Xcode Help, QA1814 and Apple Support articles 102390 and
  103769.
- Apple Developer Forums threads, read directly.
- Apple open source: configd (`proxy-configuration.c`, `SCSchemaDefinitionsPrivate.h`), libresolv
  (`res_init.c` on `main` and at tag `libresolv-64`), Security (`SecTrust.c`, `SecTrustServer.c`,
  `SecCertificateSource.c`).
- Dart SDK source at tag 3.13.7. This is the Dart version in the local Flutter 3.47.9.
- network_info_plus 5.0.3 from the pub cache, and the 5.0.1 and 5.0.3 GitHub tags.
- A probe on the iOS 26.5 Simulator: `CFNetworkCopySystemProxySettings`, `NWPathMonitor`,
  `res_ninit` / `res_getservers`. See "Simulator probe" below.
- Nothing was run on a physical device.

## Verdicts

| ID | Topic | Verdict |
|----|-------|---------|
| B1 | `NEHotspotNetwork.fetchCurrent` conditions | Confirmed |
| B2 | `securityType`, `isSecure`, `signalStrength` | Corrected: one attribution is wrong |
| B3 | `CNCopyCurrentNetworkInfo`, network_info_plus | Confirmed |
| B4 | Entitlement wiring, App ID, team type | Corrected: the repository has changed |
| B5 | `CFNetworkCopySystemProxySettings` | Confirmed |
| B6 | Local Network privacy, `NWPathMonitor` | Confirmed |
| B7 | dart:io TLS trust on iOS | Confirmed in source, not tested on a device |
| B8 | DNS servers through `res_ninit` | Confirmed |

## Corrections that matter for the code

1. **B4: the entitlement wiring has changed.** The research says `project.pbxproj` has no
   `CODE_SIGN_ENTITLEMENTS`. That is no longer true. The working tree sets
   `CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements` in the Runner Debug, Release and
   Profile configurations. The change is not committed: `HEAD` (4ddab13) has no such setting. The
   simulator build in `build/ios/Debug-iphonesimulator/Runner.app` was made at 23:26 on
   2026-12-10. `project.pbxproj` was last changed at 23:30. That is why the build still embeds
   only `application-identifier`. Rebuild before you draw conclusions from it.
2. **B4: the verification command does not work for simulator builds.**
   `codesign -d --entitlements - --xml Runner.app` prints no entitlements for the simulator
   build. Simulator builds keep their entitlements in the `__TEXT,__entitlements` section. Read
   that section with `otool -s __TEXT __entitlements`. Use `codesign` for device builds.
3. **B4: a free team fails at signing. It does not drop the entitlement.** Apple's capability
   table gives Access WiFi Information only to paid (ADP) and Enterprise (ADEP) memberships.
   With `CODE_SIGN_ENTITLEMENTS` set, a free personal team gets a provisioning error such as
   `Your development team, "XYZ", does not support the Network Extensions and Access WiFi
   Information capabilities.` (forum thread 651779). To build on a free team, remove the
   entitlement. Then `fetchCurrent` returns nil and the check must report "unavailable
   (platform)". The project sets no `DEVELOPMENT_TEAM`, so the team comes from Xcode or Flutter
   at build time.
4. **B2: Apple DTS did not talk about `isSecure`.** Forum thread 733598 covers only
   `signalStrength`. DTS said apps without the hotspot helper privilege get a dummy value
   ("0.0 IIRC"). The thread does not mention `isSecure`. The reason not to read `isSecure` is the
   `fetchCurrent` documentation: the call "doesn't populate other fields in the object".
   `isSecure` is a BOOL, so an unpopulated value reads as `false`, not 0.0. The rule does not
   change: never use `isSecure` or `signalStrength` from `fetchCurrent`.
5. **Info.plist gaps.** These are not fact errors, but the planned design needs them.
   `ios/Runner/Info.plist` has only `NSLocationWhenInUseUsageDescription`.
   - `requestTemporaryFullAccuracyAuthorization(withPurposeKey:)` needs
     `NSLocationTemporaryUsageDescriptionDictionary` with a matching purpose key. Without it, no
     prompt appears.
   - A probe of the router or any LAN device needs `NSLocalNetworkUsageDescription`.

## Details per fact

### B1. `NEHotspotNetwork.fetchCurrent(completionHandler:)`: confirmed

Verified:

- Header: `API_AVAILABLE(ios(14.0), watchos(7.0), macCatalyst(14.0)) API_UNAVAILABLE(macos,
  tvos)`. The documentation adds visionOS 1.0.
- Swift: `class func fetchCurrent(completionHandler: @escaping @Sendable (NEHotspotNetwork?) ->
  Void)` and `class func fetchCurrent() async -> NEHotspotNetwork?`. Both appear in the
  synthesized interface and in the documentation. A call outside an iOS 14 availability check
  does not compile.
- The result is nil unless the `com.apple.developer.networking.wifi-info` entitlement is present.
  The entitlement page says iOS 12.0+. One of four conditions must also hold: precise location
  authorization, NEHotspotConfiguration configured the current network, an active VPN
  configuration, or an active NEDNSSettingsManager configuration. The header says "one of
  following 4 requirements". The documentation says "at least one".
- The completion block runs on the main queue (header), or main thread (documentation).
- DTS, thread 784755 (May 2025): "The device must actually be on Wi-Fi."
- `kCLAuthorizationStatusAuthorizedAlways = 3`, `kCLAuthorizationStatusAuthorizedWhenInUse = 4`,
  `CLAccuracyAuthorizationFullAccuracy = 0`, `CLAccuracyAuthorizationReducedAccuracy = 1`.
  `requestTemporaryFullAccuracyAuthorization(withPurposeKey:)` is iOS 14+.
- Thread 662663 (Oct 2020): developers report that `CNCopyCurrentNetworkInfo` returns nil with
  approximate location. No Apple reply.
- The Simulator test was not repeated for `fetchCurrent`. DTS, thread 727710 (Apr 2023): "The
  simulator uses the macOS networking stack and so Network Extension technologies simply don't
  work in that environment."

Added notes:

- Temporary full accuracy needs `NSLocationTemporaryUsageDescriptionDictionary`. CoreLocation
  can also decline to show the prompt, for example when the app is in the background.
- Thread 805741 (Oct 2025): one developer says `fetchCurrent` stopped working after a move to
  Xcode 26. DTS knew of no Xcode 26 problem. This is not confirmed, but test an Xcode 26 build
  on a device.

### B2. `securityType`, `isSecure`, `signalStrength`: corrected

Verified:

- `securityType`: `API_AVAILABLE(ios(15.0), watchos(8.0), macCatalyst(15.0))`. The
  documentation adds visionOS 1.0.
- `NEHotspotNetworkSecurityType` is `NS_ENUM(NSInteger)`: Open = 0 (`.open`), WEP = 1 (`.WEP`),
  Personal = 2 (`.personal`, "WPA/WPA2/WPA3 using pre-shared secret"), Enterprise = 3
  (`.enterprise`, "WPA/WPA2/WPA3 using enterprise level security"), Unknown = 4 (`.unknown`).
- The iOS 26.5 SDK has no cipher, PMF, OWE or WPA version field. No other public
  NetworkExtension API returns a security type.
- `fetchCurrent` documentation: "This call doesn't populate other fields in the object." Header:
  the object "contains only valid SSID, BSSID and security type values".
- `isSecure` (getter of `secure`) and `signalStrength` (0.0 to 1.0) are in the
  `NEHotspotNetwork (HotspotHelper)` category, `API_AVAILABLE(ios(9.0))`.
- DTS, thread 733598 (Jul 2023), about `signalStrength`: "This property is only populated in
  NEHotspotNetwork objects returned to hotspot helper apps. Apps without the hotspot helper
  privilege always get back a dummy value (0.0 IIRC)."
- `NEHotspotHelper` is `API_DEPRECATED("Use NEHotspotManager API", ios(9.0, 26.0))`.
  Registration needs the `com.apple.developer.networking.HotspotHelper` entitlement.
  `NEHotspotManager` (iOS 26) is Swift-only. It only turns hotspot evaluation and authentication
  providers on or off.

Correction: see item 4 above.

### B3. `CNCopyCurrentNetworkInfo` and network_info_plus: confirmed

Verified:

- `CaptiveNetwork.h` (iOS 26.5 SDK): "An application will receive NULL if it is linked against
  iOS 19.0 SDK (or newer) regardless of fulfillment of the above requirements." Declaration:
  `API_DEPRECATED_WITH_REPLACEMENT("[NEHotspotNetwork fetchCurrentWithCompletionHandler:]",
  ios(4.1, API_TO_BE_DEPRECATED), macCatalyst(14.0, API_TO_BE_DEPRECATED))`.
- The live documentation shows it deprecated in iOS 27.0, iPadOS 27.0 and Mac Catalyst 27.0. Its
  location wording is "authorization to use location information", without "precise".
- The dictionary keys are SSIDData, SSID and BSSID only. There is no security type.
- Thread 826361 (May 2026): an app archived with Xcode 16.2 worked on iOS 26. After a move to
  Xcode 26.2 it got nothing. DTS: switch to `fetchCurrent()`.
- Since 2026-04-28, App Store uploads must be built with Xcode 26 or later and an iOS 26 SDK.
- network_info_plus 5.0.1 and 5.0.3: on iOS 14+ it uses `FPPHotspotNetworkInfoProvider`, which
  calls `fetchCurrentWithCompletionHandler:` and keeps only SSID and BSSID. Below iOS 14 it uses
  `CNCopySupportedInterfaces` / `CNCopyCurrentNetworkInfo`. The pub cache copy matches the
  5.0.3 tag.

Added notes:

- Do not rely on the missing "precise" in the wording. The 2020 reports (thread 662663) say
  approximate location gives nil.
- Thread 826804 (May 2026, no reply): the same code gets the SSID on iOS 18.6.2 and nil on
  iOS 26.4.2. The build SDK is not stated, so this does not settle the iOS 15-18 question.
- The project's deployment target is iOS 15.0, so the plugin always uses `fetchCurrent`.

### B4. Entitlement wiring, App ID and team type: corrected

Verified:

- Build settings reference: `CODE_SIGN_ENTITLEMENTS` is "The path to a file specifying
  code-signing entitlements."
- "Diagnosing Issues with Entitlements": find a target's entitlements file through the Code
  Signing Entitlements setting.
- TN3125: profile entitlements "act as an allowlist". "To actually claim an entitlement, include
  the entitlement in the app's code signature." "Every entitlement claimed by the app must be in
  the profile's allowlist."
- Supported capabilities (iOS): Access WiFi information has a tick for ADP and ADEP. The free
  "Apple Developer" column is empty.
- Xcode Help ("Signing & Capabilities workflow"): "If needed, Xcode enables the app service for
  the associated App ID and regenerates provisioning profiles it manages." QA1814 (2017, no longer
  updated): Xcode "updates (or creates) a supporting entitlements file as needed ... and sets your
  code signing build settings for you."
- Developer Account Help: "Provisioning profiles that contain a modified App ID become invalid."
- `ios/Runner/Runner.entitlements` contains `com.apple.developer.networking.wifi-info = true`.

Corrections: see items 1 to 3 above.

### B5. `CFNetworkCopySystemProxySettings()`: confirmed

Verified:

- `CF_AVAILABLE(10_6, 2_0)`. It returns a dictionary that the caller releases, or NULL. In Swift
  it returns `Unmanaged<CFDictionary>?`, so call `takeRetainedValue()`.
- iOS constants: `kCFNetworkProxiesHTTPEnable`, `HTTPPort`, `HTTPProxy`,
  `ProxyAutoConfigEnable` and `ProxyAutoConfigURLString` are `CF_AVAILABLE(10_6, 2_0)`.
  `ProxyAutoConfigJavaScript` is `CF_AVAILABLE(10_7, 3_0)`. `kCFNetworkProxiesHTTPS*`,
  `ExceptionsList` and `FTPPassive` are `CF_AVAILABLE(10_6, NA)` (macOS only), so use string
  literals on iOS. Header: a proxy "is enabled if the key is present and has a non-zero value".
- `kSCPropNetProxies*` are `API_UNAVAILABLE(ios, ...)`. Their string values ("HTTPEnable",
  "HTTPSEnable", "ProxyAutoConfigEnable", ...) match.
- configd: `kSCPropNetProxiesScoped = "__SCOPED__"` is `SPI_AVAILABLE(ios(5.0))`, and
  `kSCPropNetProxiesServices = "__SERVICES__"` is `SPI_AVAILABLE(ios(7.0))`.
  `copy_scoped_proxies()` adds one entry per service whose Proxies entity has an `InterfaceName`
  with a non-zero `if_nametoindex`, keyed by that name. `copy_app_layer_vpn_proxies()` fills
  `__SERVICES__`.
- DTS, thread 65416 (Oct 2016): "The proxy configuration can change by URL and, as such,
  CFNetworkCopySystemProxySettings is rarely useful." DTS recommends `CFNetworkCopyProxiesForURL`
  and `CFNetworkExecuteProxyAutoConfigurationURL`, here and in thread 696533.
- The Simulator probe gave the same result: keys `ExceptionsList`, `FTPPassive` and
  `__SCOPED__`, with only `en0` in `__SCOPED__`.

Added notes:

- The DTS statement that several `utun` interfaces can exist without a VPN is from thread 671678
  (Matt Eaton, Jan 2021). That thread is about macOS. Thread 696533 does not say it.
- The report of `ipsec` without a VPN (thread 684007) includes the developer's own guess about
  Wi-Fi calling. No Apple reply confirms it.
- The MDM global proxy problem (thread 65416) is a developer report from iOS 10.1. DTS asked for
  a bug report. The thread has no fix statement.

### B6. Local Network privacy and `NWPathMonitor`: confirmed

Verified against TN3179 (revised 2026-10-06):

- A local network is an IP network on a broadcast-capable interface: Wi-Fi or Ethernet, not
  cellular or VPN. A local address is reached directly, not through a router. All multicast
  addresses and 255.255.255.255 also count.
- The operation table, the DNS and Bonjour rules and the three exceptions match. The exceptions
  are the device's DNS server on the LAN, a proxy on the LAN, and WKWebView /
  SFSafariViewController / Safari traffic.
- iOS multicast and broadcast need `com.apple.developer.networking.multicast`.
- In the background with an undetermined state, the operation is denied without an alert, and
  the decision is not recorded.
- "The simulator doesn't support local network privacy." "There's no general API that returns
  whether the current process has local network access."

Verified in the Network.framework headers (iOS 26.5 SDK):

- `nw_interface_type_other = 0`, `wifi = 1`, `cellular = 2`, `wired = 3`, `loopback = 4`. The
  `nw_interface_get_type` comment says a VPN interface that forwards over Wi-Fi reports `other`.
- `unsatisfiedReason` is iOS 14.2 (`local_network_denied = 3`, `vpn_inactive = 4` from iOS 17).
  `isExpensive` is iOS 12 ("such as Cellular or a Personal Hotspot"). `isConstrained` is iOS 13
  (Low Data Mode). `gateways` is iOS 13. `isUltraConstrained` and `linkQuality` are iOS 26.
- The path has no security type, encryption, DNS server list or proxy. It has only the
  `supportsDNS` Boolean.
- The Simulator probe gave the same result: `en0` typed `.wifi` and an empty `gateways`. It also
  reported `supportsDNS = false`.

Added notes:

- If the router is also the device's DNS server, DNS queries to it are exempt. Other traffic to
  the router IP (TCP connect, HTTP, UDP) needs local network access.
- TN3179 gives two ways to detect a denial: an `NWConnection` that is waiting with
  `unsatisfiedReason == .localNetworkDenied`, and Bonjour `kDNSServiceErr_PolicyDenied` (-65570).
- TN3179: the alert can appear even when the device is off Wi-Fi.
- TN3179: do not hard-code `en0` as the Wi-Fi interface.

### B7. dart:io TLS trust on iOS: confirmed in source

Verified:

- Dart 3.13.7 `globals.h`: `__APPLE__` defines `DART_HOST_OS_MACOS`, and also
  `DART_HOST_OS_IOS` when `TARGET_OS_IPHONE`. `security_context_macos.cc` is compiled under
  `DART_HOST_OS_MACOS`.
- That file builds a `SecTrust` with `SecPolicyCreateSSL(is_client, hostname)`, then calls
  `SecTrustSetAnchorCertificates(trust, user certificates)` and
  `SecTrustSetAnchorCertificatesOnly(trust, !trust_builtin)`. It accepts only
  `kSecTrustResultProceed` (1) or `kSecTrustResultUnspecified` (4) from
  `SecTrustGetTrustResult`. The values match `SecTrust.h`.
- `SecurityContext.defaultContext` is `_SecurityContext(true)`. That calls
  `TrustBuiltinRoots()`, which sets `trust_builtin` to true.
- Security `SecTrust.c`: `SecTrustGetTrustResult` calls `SecTrustEvaluateIfNecessary`. trustd
  `SecTrustServer.c`: when `anchorsOnly` is false, the anchor sources are client anchors, Apple
  anchors, `kSecUserAnchorSource` (the user trust store), then system anchors. Source comment:
  the order "allows a client-provided anchor to overrule a user or admin trust setting which can
  overrule the system anchors".
- Apple Support 102390: a manually installed root needs Settings > General > About > Certificate
  Trust Settings. Certificates installed by MDM or Apple Configurator are trusted for SSL
  automatically.
- Apple Support 103769: RSA keys of 2048 bits or more, SHA-2 signatures, the DNS name in the SAN.
  The serverAuth EKU and the 825-day limit apply to certificates issued after 2019-07-01.
- Counter-evidence (Proxmox patch, 2025-09-24): `IOClient` from package:http, which wraps
  dart:io, did not honour a user-trusted certificate on iOS. No root cause is given.

Added notes:

- The Dart API documentation still says, for iOS, "Some methods to add, remove, and inspect
  certificates are not yet implemented." The 3.13.7 source does pass certificates from
  `setTrustedCertificatesBytes` to the SecTrust anchors, so the note looks out of date. Test
  pinning on a device before you rely on it.
- The conclusion does not change: a successful handshake does not prove there is no
  interception.

### B8. DNS servers through `res_ninit`: confirmed

Verified:

- iOS 26.5 SDK `resolv.h`: `res_ninit` maps to `res_9_ninit`, `res_getservers` to
  `res_9_getservers` and `res_ndestroy` to `res_9_ndestroy`. `MAXNS = 3`. There are no
  availability annotations. `usr/lib/libresolv.tbd` links to `libresolv.9.tbd`, which exports
  `_res_9_ninit`, `_res_9_getservers` and `_res_9_ndestroy`.
- libresolv `res_init.c` (`main` and `libresolv-64`): `res_ninit` calls `__res_vinit`, which
  calls `__res_vinit_from_dns`. That reads `dns_configuration_copy()->resolver[0]`, keeps at
  most `MAXNS` servers, IPv4 and IPv6. If it fails, `/etc/resolv.conf` is used.
  `res_build_start` allocates memory, so call `res_ndestroy`.
- DTS, thread 95613 (Jan 2018): "There is no API that will get you a full view of the device's
  DNS setup. The legacy `<resolv.h>` API doesn't suffice because it can only return a single list
  of DNS servers". DTS, thread 768025 (Nov 2024): "the concept of 'a list of DNS servers' doesn't
  make sense on our Apple systems", and the SC preferences and dynamic store APIs "aren't
  available on iOS".
- TN3179: traffic to the device's own DNS server on the LAN needs no local network access.
- Simulator probe: `res_ninit` returned 0. `res_getservers` returned 2 servers (one IPv6, one
  IPv4) from the host Mac's resolver.

Added notes:

- DTS (thread 696533) advises against a custom resolver that sends UDP to port 53, because it is
  "incompatible with various iOS networking scenarios". A DNS-hijack probe that does this is
  allowed by local network privacy, but label its result with care.
- Not verified: whether `resolver[0]` reflects an encrypted DNS configuration (DoH or DoT through
  `NEDNSSettingsManager` or a profile). Test on a device.

## Simulator probe

- Device: iPhone 17 Pro simulator, iOS 26.5 (23F77). It was booted for the probe and shut down
  afterwards.
- Build: `xcrun --sdk iphonesimulator swiftc` (or `clang ... -lresolv`) with
  `-target arm64-apple-ios26.0-simulator`. Run with `xcrun simctl spawn <device> <binary>`.
- Output (DNS addresses left out):

```
PROXY_KEYS: ["ExceptionsList", "FTPPassive", "__SCOPED__"]
SCOPED_IFACES: ["en0"]
KEY HTTPEnable absent
KEY HTTPSEnable absent
KEY ProxyAutoConfigEnable absent
PATH status=satisfied expensive=false constrained=false dns=false
PATH ifaces= ["en0:wifi"]
PATH gateways= []
res_ninit=0 MAXNS=3
res_getservers=2   (one AF_INET6, one AF_INET)
```

## Open items (need a physical device)

- `fetchCurrent` with precise and with reduced accuracy, from an Xcode 26 build signed by a paid
  team.
- Whether an iOS 26 SDK build gets NULL from `CNCopyCurrentNetworkInfo` on iOS 15-18. This only
  matters if some code still calls it.
- How `.personal` reports WPA3 transition mode, and how OWE networks are reported.
- dart:io against a MITM proxy whose root the user trusted, on iOS 26.
- The proxy dictionary with a manual proxy, a PAC URL and a VPN on a real device.

## Sources

- https://developer.apple.com/documentation/networkextension/nehotspotnetwork/fetchcurrent(completionhandler:)
- https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.networking.wifi-info
- https://developer.apple.com/documentation/networkextension/nehotspotnetwork/securitytype
- https://developer.apple.com/documentation/networkextension/nehotspotnetworksecuritytype
- https://developer.apple.com/documentation/networkextension/nehotspotnetwork/issecure
- https://developer.apple.com/documentation/networkextension/nehotspotnetwork/signalstrength
- https://developer.apple.com/documentation/systemconfiguration/cncopycurrentnetworkinfo
- https://developer.apple.com/documentation/cfnetwork/cfnetworkcopysystemproxysettings()
- https://developer.apple.com/documentation/xcode/build-settings-reference
- https://developer.apple.com/documentation/bundleresources/diagnosing-issues-with-entitlements
- https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles
- https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy
- https://developer.apple.com/documentation/xcode/adding-capabilities-to-your-app
- https://developer.apple.com/documentation/network/nwinterface/interfacetype/other
- https://developer.apple.com/documentation/network/nwpath/isexpensive
- https://developer.apple.com/documentation/network/nwpath/isconstrained
- https://developer.apple.com/documentation/network/nwpath/gateways
- https://developer.apple.com/help/account/reference/supported-capabilities-ios
- https://developer.apple.com/help/account/identifiers/enable-app-capabilities/
- https://help.apple.com/xcode/mac/current/en.lproj/dev60b6fbbc7.html
- https://developer.apple.com/library/archive/qa/qa1814/_index.html
- https://developer.apple.com/news/upcoming-requirements/?id=04282026a
- Forums: https://developer.apple.com/forums/thread/784755,
  https://developer.apple.com/forums/thread/662663,
  https://developer.apple.com/forums/thread/727710,
  https://developer.apple.com/forums/thread/805741,
  https://developer.apple.com/forums/thread/733598,
  https://developer.apple.com/forums/thread/826361,
  https://developer.apple.com/forums/thread/826804,
  https://developer.apple.com/forums/thread/651779,
  https://developer.apple.com/forums/thread/65416,
  https://developer.apple.com/forums/thread/696533,
  https://developer.apple.com/forums/thread/671678,
  https://developer.apple.com/forums/thread/684007,
  https://developer.apple.com/forums/thread/95613,
  https://developer.apple.com/forums/thread/768025
- https://github.com/apple-oss-distributions/configd/blob/main/Plugins/IPMonitor/proxy-configuration.c
- https://github.com/apple-oss-distributions/configd/blob/main/SystemConfiguration.fproj/SCSchemaDefinitionsPrivate.h
- https://github.com/apple-oss-distributions/libresolv/blob/main/res_init.c
- https://github.com/apple-oss-distributions/libresolv/blob/libresolv-64/res_init.c
- https://github.com/apple-oss-distributions/Security/blob/main/OSX/sec/Security/SecTrust.c
- https://github.com/apple-oss-distributions/Security/blob/main/trust/trustd/SecTrustServer.c
- https://github.com/apple-oss-distributions/Security/blob/main/trust/trustd/SecCertificateSource.c
- https://github.com/dart-lang/sdk/blob/3.13.7/runtime/bin/security_context_macos.cc
- https://github.com/dart-lang/sdk/blob/3.13.7/runtime/platform/globals.h
- https://github.com/dart-lang/sdk/blob/3.13.7/sdk/lib/io/security_context.dart
- https://github.com/dart-lang/sdk/blob/3.13.7/sdk/lib/_internal/vm/bin/secure_socket_patch.dart
- https://github.com/dart-lang/sdk/issues/35462
- https://support.apple.com/en-us/102390
- https://support.apple.com/en-us/103769
- https://lore.proxmox.com/pve-devel/20250924130547.19071-2-s.shaji@proxmox.com
- https://github.com/fluttercommunity/plus_plugins/blob/network_info_plus-v5.0.3/packages/network_info_plus/network_info_plus/ios/Classes/FPPHotspotNetworkInfoProvider.m
- https://github.com/fluttercommunity/plus_plugins/blob/network_info_plus-v5.0.1/packages/network_info_plus/network_info_plus/ios/Classes/FPPNetworkInfoPlusPlugin.m
