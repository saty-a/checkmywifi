# iOS Wi-Fi security: verified platform facts (iOS 15-26)

Research notes for the planned native Swift MethodChannel that tells the user whether the Wi-Fi
network the device is connected to right now is secure.

Verified on 2026-12-10 against:

- the iOS 26.5 SDK headers shipped with Xcode 26.6 (`NEHotspotNetwork.h`, `NEHotspotHelper.h`,
  `CaptiveNetwork.h`, `CFProxySupport.h`, `SCSchemaDefinitions.h`, Network.framework `path.h`,
  `resolv.h`, `SecTrust.h`, `CLLocationManager.h`)
- developer.apple.com reference pages, technotes TN3125 and TN3179, and Developer Forums answers
  from Apple DTS
- Apple open source: configd, libresolv and Security (trustd)
- Dart SDK source at tag 3.13.7 (the version bundled with the local Flutter SDK)
- network_info_plus 5.0.3 source (pub cache copy and the GitHub tag)

One behaviour was tested on the iOS 26.5 Simulator (see "Simulator probe" below). Nothing was
tested on a physical device. Items marked "medium" or "low" confidence need a device check.

Apple's live documentation already reflects the OS 27 cycle in places (for example,
`CNCopyCurrentNetworkInfo` is shown as deprecated in iOS 27.0). The local SDK is iOS 26.5.

## Bottom line

- The current assumption that iOS cannot reveal any security information about the connected
  network is wrong for iOS 15 and later. `NEHotspotNetwork.fetchCurrent(completionHandler:)`
  returns `securityType` for the current network.
- The value is coarse: open, WEP, personal, enterprise or unknown. "Personal" covers WPA, WPA2 and
  WPA3 Personal without telling them apart. There is no cipher, no PMF flag and no WPA version.
- It only works when the `com.apple.developer.networking.wifi-info` entitlement is really embedded
  in the code signature, and the app has precise location authorization (or one of three other
  app-owned configurations). The entitlement needs a paid developer team.
- In this repository the entitlement is not embedded today. `ios/Runner/Runner.entitlements`
  exists, but no Runner build configuration sets `CODE_SIGN_ENTITLEMENTS`. The existing simulator
  build in `build/ios/Debug-iphonesimulator/Runner.app` embeds only `application-identifier`.
- Scanning nearby access points is still impossible for normal apps, so the evil-twin check stays
  unavailable on iOS.

## Recommended read path (iOS 15+)

1. Wire the entitlement. Set `CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements` on the Runner
   target for Debug, Release and Profile, or add the "Access WiFi Information" capability in
   Xcode > Signing & Capabilities, which writes that setting. Sign with a paid team.
2. Request When In Use location authorization. Then check
   `CLLocationManager.accuracyAuthorization`: `.fullAccuracy` (raw value 0) is required. If it is
   `.reducedAccuracy` (raw value 1), either call
   `requestTemporaryFullAccuracyAuthorization(withPurposeKey:)` (iOS 14+, needs the
   `NSLocationTemporaryUsageDescriptionDictionary` Info.plist key) or report the check as
   unavailable because of a permission.
3. Call `NEHotspotNetwork.fetchCurrent`. The completion handler runs on the main queue.
4. A nil result means "unavailable", never "insecure". The cause is one of: not on Wi-Fi, the
   entitlement is missing from the signature, location is not authorized or not precise, or the
   app runs in the Simulator.
5. Map `securityType.rawValue`:
   - 0 `open`: no Wi-Fi encryption.
   - 1 `WEP`: broken encryption.
   - 2 `personal`: WPA, WPA2 or WPA3 with a pre-shared key. Do not claim WPA3 or AES.
   - 3 `enterprise`: WPA, WPA2 or WPA3 Enterprise (802.1X).
   - 4 `unknown`: unavailable.
6. Ignore `isSecure` and `signalStrength`. `fetchCurrent` does not populate them.
7. Do not use `CNCopyCurrentNetworkInfo`. It returns NULL for apps linked against the iOS 26 SDK.

## B1. `NEHotspotNetwork.fetchCurrent(completionHandler:)`

- Availability: iOS 14.0, Mac Catalyst 14.0, watchOS 7.0, visionOS 1.0. Unavailable on macOS and
  tvOS. Swift also has `class func fetchCurrent() async -> NEHotspotNetwork?`.
- The app must have the `com.apple.developer.networking.wifi-info` entitlement. Without it the
  result is always nil.
- In addition, the app must meet at least one of these four criteria (header and docs wording):
  1. The app uses Core Location and has the user's authorization to access precise location.
  2. The app used the `NEHotspotConfiguration` API to configure the current Wi-Fi network.
  3. The app has active VPN configurations installed.
  4. The app has an active `NEDNSSettingsManager` configuration installed.
- The SDK header says "meets one of following 4 requirements". An older version of the web docs
  said "all four"; the current docs say "at least one".
- Precise location is required. Approximate location is not enough according to Apple's header
  and docs. A 2020 forum report says the SSID API returns nil when the user picks approximate
  location. No Apple statement confirms that report, so verify on a device.
- Apple DTS (May 2025) lists the practical criteria as: the device is on Wi-Fi, the app is signed
  with the entitlement, and the user authorized location.
- The completion handler "is executed on application's main queue".
- Simulator: returns nil. Tested on the iOS 26.5 Simulator with the entitlement embedded and
  location granted When In Use with full accuracy. Only that runtime was tested.

Confidence: high for availability and criteria (SDK header and docs). Medium for the Simulator
result (one runtime) and for "approximate location returns nil" (docs plus one forum report).

## B2. `securityType`, `isSecure`, `signalStrength`

`securityType` is available from iOS 15.0 (watchOS 8.0, Mac Catalyst 15.0, visionOS 1.0). It is
`NEHotspotNetworkSecurityType`, an `NS_ENUM(NSInteger)`:

| Constant (Objective-C) | Swift | Raw value | Header comment |
| --- | --- | --- | --- |
| `NEHotspotNetworkSecurityTypeOpen` | `.open` | 0 | Open security type |
| `NEHotspotNetworkSecurityTypeWEP` | `.WEP` | 1 | WEP security type |
| `NEHotspotNetworkSecurityTypePersonal` | `.personal` | 2 | WPA/WPA2/WPA3 using pre-shared secret |
| `NEHotspotNetworkSecurityTypeEnterprise` | `.enterprise` | 3 | WPA/WPA2/WPA3 using enterprise level security |
| `NEHotspotNetworkSecurityTypeUnknown` | `.unknown` | 4 | Unknown security type |

- `personal` does not distinguish WPA (TKIP), WPA2 and WPA3-SAE. `enterprise` does not
  distinguish versions either.
- Neither the header nor the docs say how OWE (Wi-Fi Enhanced Open) or WPA2/WPA3 transition mode
  are reported.
- The docs say `fetchCurrent` "doesn't populate other fields in the object". The header says the
  object "contains only valid SSID, BSSID and security type values".
- `isSecure` ("Indicates whether the network is secure", iOS 9) and `signalStrength` (0.0 to 1.0,
  iOS 9) are declared in the `NEHotspotNetwork (HotspotHelper)` category. Apple DTS: they are
  only populated in objects given to hotspot helper apps. Other apps get a dummy value (0.0).
- Hotspot helpers need the `com.apple.developer.networking.HotspotHelper` entitlement, which Apple
  grants only for hotspot integration. `NEHotspotHelper` is deprecated in iOS 26.0
  ("Use NEHotspotManager API").

Confidence: high.

## B3. `CNCopyCurrentNetworkInfo` and network_info_plus 5

- The iOS 26.5 SDK `CaptiveNetwork.h` says: "An application will receive NULL if it is linked
  against iOS 19.0 SDK (or newer) regardless of fulfillment of the above requirements." The header
  still uses the pre-rename number. iOS 26 directly follows iOS 18, so this means the iOS 26 SDK
  and newer.
- A developer reported in May 2026 that the call still worked on an iOS 26 device when archived
  with Xcode 16.2, and returned nothing after moving to Xcode 26.2. Apple DTS answered: switch to
  `fetchCurrent()`.
- Since 2026-04-28, App Store uploads must be built with Xcode 26 and the iOS 26 SDK. In
  practice, the function is dead for any new build running on iOS 26 and later.
- On iOS 17 and 18 it still works for apps linked against an older SDK that meet the requirements
  (entitlement, plus location, NEHotspotConfiguration, VPN or DNS settings). Its location
  requirement says "authorization to use location information", without "precise".
- It is undocumented whether an iOS 26 SDK build gets NULL on iOS 15-18 devices too.
- It only ever returned SSID, SSID data and BSSID. It never returned a security type.
- network_info_plus 5.x (checked in 5.0.1 and 5.0.3): on iOS 14+, `getWifiName` and
  `getWifiBSSID` go through `FPPHotspotNetworkInfoProvider`, which calls
  `[NEHotspotNetwork fetchCurrentWithCompletionHandler:]`. Only below iOS 14 does it use
  `CNCopySupportedInterfaces` and `CNCopyCurrentNetworkInfo`.
- The plugin keeps only `SSID` and `BSSID` and drops `securityType`. A custom MethodChannel is
  needed to read the security type.

Confidence: high for the header text, the SDK rule and the plugin source. Low for the iOS 15-18
behaviour of iOS 26 SDK builds.

## B4. Xcode wiring, App ID capability, free teams

- `CODE_SIGN_ENTITLEMENTS` is "the path to a file specifying code-signing entitlements". Apple's
  "Diagnosing Issues with Entitlements" says to find a target's entitlements file through the
  Code Signing Entitlements build setting. A `.entitlements` file that no build setting
  references is not used.
- TN3125: profile entitlements are an allowlist. To claim an entitlement, it must be in the app's
  code signature. Every claimed entitlement must also be allowed by the profile.
- Project evidence: `ios/Runner.xcodeproj/project.pbxproj` has no `CODE_SIGN_ENTITLEMENTS`. The
  existing simulator build embeds only `application-identifier`, not `wifi-info`. So
  `fetchCurrent` would return nil today even with location granted.
- Check a device build with `codesign -d --entitlements - --xml Runner.app`.
- The App ID needs the "Access WiFi Information" capability, so the provisioning profile allows
  the entitlement.
- With automatic signing, Xcode Help says: "If needed, Xcode enables the app service for the
  associated App ID and regenerates provisioning profiles it manages."
- QA1814 (archived, Xcode 8 era): adding a capability makes Xcode update or create the
  entitlements file and set the code signing build settings.
- If you edit the App ID by hand in the developer portal, profiles that use it become invalid and
  must be regenerated.
- Free personal teams cannot use it. Apple's "Supported capabilities (iOS)" table marks "Access
  WiFi information" for ADP and ADEP only, not for the free "Apple Developer" membership. With a
  personal team, `fetchCurrent` cannot work on a device.

Confidence: high.

## B5. `CFNetworkCopySystemProxySettings()`

- Availability: iOS 2.0. It returns a dictionary of the current system-wide proxy settings, or
  NULL.

| Key string | iOS constant | Value |
| --- | --- | --- |
| `HTTPEnable` | `kCFNetworkProxiesHTTPEnable` (iOS 2.0) | CFNumber, enabled if present and non-zero |
| `HTTPProxy` | `kCFNetworkProxiesHTTPProxy` (iOS 2.0) | CFString host |
| `HTTPPort` | `kCFNetworkProxiesHTTPPort` (iOS 2.0) | CFNumber port |
| `HTTPSEnable`, `HTTPSProxy`, `HTTPSPort` | none: the constants are `CF_AVAILABLE(10_6, NA)`, macOS only | use string literals on iOS |
| `ProxyAutoConfigEnable` | `kCFNetworkProxiesProxyAutoConfigEnable` (iOS 2.0) | CFNumber |
| `ProxyAutoConfigURLString` | `kCFNetworkProxiesProxyAutoConfigURLString` (iOS 2.0) | CFString PAC URL |
| `ProxyAutoConfigJavaScript` | `kCFNetworkProxiesProxyAutoConfigJavaScript` (iOS 3.0) | CFString PAC source |
| `ExceptionsList`, `FTPPassive` | macOS only constants | seen on iOS in forum dumps and in the Simulator probe |

The key strings come from `SCSchemaDefinitions.h`. The `kSCPropNetProxies*` constants there are
unavailable on iOS.

The `__SCOPED__` key:

- It is configd's `kSCPropNetProxiesScoped` = `"__SCOPED__"`, declared as SPI on iOS
  (`SPI_AVAILABLE(ios(5.0))`), so it is not public.
- configd's `copy_scoped_proxies()` adds one entry per active network service that has a Proxies
  entity with an `InterfaceName` whose interface exists. The entry is keyed by BSD interface name,
  for example `en0`, `pdp_ip0`, `utun3`, `ipsec0` or `ppp0`.
- So a VPN tunnel appears when its service publishes proxy state. `__SERVICES__` holds app-layer
  (per-app VPN) proxies.
- System services also create `utun`/`ipsec` interfaces. Apple DTS confirmed that several `utun`
  interfaces can exist without any VPN. A developer reported `ipsec` without a VPN, possibly from
  Wi-Fi calling. Treat name matching as a weak signal.

Other caveats:

- Apple DTS calls `CFNetworkCopySystemProxySettings` "rarely useful". To learn whether a URL goes
  through a proxy, use `CFNetworkCopyProxiesForURL`, plus
  `CFNetworkExecuteProxyAutoConfigurationURL` for PAC.
- An MDM global HTTP proxy was reported missing from this dictionary since iOS 10.
- App Review: the function is public API. No primary source reports rejections for calling it or
  for reading `__SCOPED__`. No symbol is linked for `__SCOPED__`, but the key is undocumented and
  can change.
- Simulator probe (iOS 26.5): keys `ExceptionsList`, `FTPPassive`, `__SCOPED__`. `__SCOPED__`
  contained only `en0`.

Confidence: high for the API, keys and configd logic. Medium for which interfaces appear on real
devices. Low for App Review.

## B6. Local Network privacy (iOS 14+) and `NWPathMonitor`

From TN3179:

- A local network is an IP network on a broadcast-capable interface: Wi-Fi or Ethernet, not
  cellular or VPN. A local network address is one reached directly, not forwarded by a router. All
  multicast addresses (224.0.0.0/4, ff00::/8) and 255.255.255.255 also count.
- Operations that need local network access:
  - outgoing TCP connections
  - sending UDP unicast, multicast or broadcast
  - connecting a UDP socket
  - receiving multicast or broadcast
  - resolving `.local` names
  - every Bonjour register, browse or resolve
- Operations that do not:
  - listening for or accepting incoming TCP
  - receiving incoming UDP unicast
  - resolving non-local names with the system resolver
- Exceptions: traffic to the device's DNS server or proxy on the local network, and traffic from
  WKWebView, SFSafariViewController and Safari, does not need it.
- Multicast and broadcast on iOS also need the `com.apple.developer.networking.multicast`
  entitlement.
- Connections to public internet hosts do not trigger the prompt.
- Probing the router, for example an HTTP or TCP check against the gateway IP, does trigger it. It
  needs `NSLocalNetworkUsageDescription`.
- In the background with undetermined state, the operation is denied silently.
- The Simulator does not support local network privacy.
- There is no API to read the local network privilege state.

`NWPathMonitor`:

- It exposes nothing about Wi-Fi security: no encryption, captive state, DNS servers or proxy.
- What it does expose:
  - `status`
  - `unsatisfiedReason` (iOS 14.2; `.localNetworkDenied`; `.vpnInactive` from iOS 17)
  - `availableInterfaces` with types
  - `usesInterfaceType(_:)`
  - `isExpensive` ("Cellular or a Personal Hotspot", iOS 12)
  - `isConstrained` (Low Data Mode, iOS 13)
  - `gateways` (router IPs, iOS 13)
  - `supportsDNS`, `supportsIPv4`, `supportsIPv6`
  - from iOS 26: `isUltraConstrained` and `linkQuality`
- `NWInterface.InterfaceType.other` (C `nw_interface_type_other` = 0) is "virtual networks or
  networks of unknown types", which includes VPN tunnels. The other C values are wifi = 1,
  cellular = 2, wired = 3 and loopback = 4.
- Reading the path sends no traffic, so it should not trigger the prompt. That is an inference
  from TN3179's list.
- Simulator probe: `en0` typed `.wifi`, `gateways` empty.

Confidence: high for TN3179 and the API list. Medium for "monitoring alone never prompts".

## B7. dart:io `HttpClient` / `SecureSocket` certificate validation on iOS

- Dart's `runtime/platform/globals.h` defines `DART_HOST_OS_MACOS` for all Apple targets, so iOS
  uses `security_context_macos.cc`.
- That file turns the BoringSSL chain into `SecCertificate`s and builds a trust object with
  `SecPolicyCreateSSL(is_client, hostname)` and `SecTrustCreateWithCertificates`.
- It then calls `SecTrustSetAnchorCertificates` with the context's own trusted certs (often empty)
  and `SecTrustSetAnchorCertificatesOnly(trust, !trust_builtin)`.
- It accepts the chain when `SecTrustGetTrustResult` gives `kSecTrustResultProceed` (1) or
  `kSecTrustResultUnspecified` (4). Apple's `SecTrustGetTrustResult` evaluates on demand
  (`SecTrustEvaluateIfNecessary`).
- `SecurityContext.defaultContext` sets `trust_builtin = true`. Dart docs: on macOS, iOS and
  Android the roots "come from the trusted certificates stores built into the platforms".
- Apple trustd source: with anchorsOnly false, anchor sources are, in order:
  1. client anchors
  2. Apple anchors
  3. `kSecUserAnchorSource` ("a user or admin trust setting")
  4. system anchors
- So a configuration-profile root that the user fully trusted (Settings > General > About >
  Certificate Trust Settings) is accepted by dart:io on iOS. A TLS-intercepting proxy with such a
  root passes a plain `HttpClient` handshake.
- The leaf certificate must still meet Apple's TLS rules: RSA 2048 bits or more, SHA-2, DNS name
  in SAN, `serverAuth` EKU, and 825 days or less.
- One September 2025 third-party patch note (Proxmox) claims dart:io did not honour a
  user-installed certificate on iOS. It gives no root cause; verify on a device.
- Detection needs pinning or issuer checks. `SecurityContext(withTrustedRoots: false)` plus
  `setTrustedCertificatesBytes` makes the trust object anchors-only, so user roots stop counting.
  Alternatively, compare `HttpClientResponse.certificate` (`issuer`, `subject`, `sha1`, `der`) for
  known hosts.

Confidence: high from source. Medium until checked on a device.

## B8. DNS servers of the connected network

- `res_ninit` and `res_getservers` are public. They are in the iOS SDK `usr/include/resolv.h`
  (macros for `res_9_ninit` / `res_9_getservers`) and `usr/lib/libresolv.tbd`. Link
  `libresolv.tbd`.
- Apple's libresolv `res_ninit` fills servers from `dns_configuration_copy()->resolver[0]` (the
  default resolver), capped at `MAXNS` = 3. If that fails, it falls back to `/etc/resolv.conf`.
  This has been the case since at least libresolv-64.
- Limits:
  - Only the default resolver is returned, not per-interface or scoped resolvers.
  - With a VPN or a DNS settings profile active, the result may not be the Wi-Fi network's DHCP
    DNS.
  - Apple DTS: "There is no API that will get you a full view of the device's DNS setup"
    (2018). "the concept of 'a list of DNS servers' doesn't make sense on our Apple systems" and
    the SC dynamic store APIs "aren't available on iOS" (2024).
  - `NEDNSProxyProvider.systemDNSSettings` exists, but only for DNS proxy providers.
- App Store: it is public SDK API, not a private API. No primary source says Apple rejects it.
- Sending DNS queries to the device's own DNS server on the LAN does not need local network access
  (TN3179 exception).

Confidence: high for the API and implementation. Medium for App Store safety.

## Simulator probe (method)

- A minimal UIKit app was built with `swiftc` for `arm64-apple-ios15.0-simulator`.
- `com.apple.developer.networking.wifi-info` was embedded in the `__TEXT,__entitlements` section,
  the same way Xcode does for simulator builds.
- The app was ad-hoc signed without entitlements in the signature. Putting a restricted
  entitlement into an ad-hoc signature makes the host refuse to spawn the process: launchd error
  163, "Security policy issue".
- Location was granted with `xcrun simctl privacy <udid> grant location <bundle id>`.
- On the iOS 26.5 runtime, the app logged:
  - authorization 4 (`kCLAuthorizationStatusAuthorizedWhenInUse`)
  - accuracy 0 (full)
  - `fetchCurrent` nil, on the main thread
  - proxy keys `ExceptionsList`, `FTPPassive`, `__SCOPED__` (`en0`)
  - NWPath satisfied, `en0` as `.wifi`, no gateways
- The temporary simulator was deleted afterwards. An iOS 18.6 run failed because the disk was full.

## Repository notes

- `ios/Runner.xcodeproj/project.pbxproj` sets `IPHONEOS_DEPLOYMENT_TARGET = 15.0`, so
  `securityType` exists on every supported OS. If the target ever drops to 13 or 14, guard with
  `if #available(iOS 15, *)`.
- `ios/Runner/Runner.entitlements` already contains `com.apple.developer.networking.wifi-info`,
  but nothing references it (see B4).

## Open questions (need a device)

- Does `fetchCurrent` return nil on a real device with reduced (approximate) accuracy?
- How are OWE (Enhanced Open) and WPA2/WPA3 transition networks reported by `securityType`?
- Does an iOS 26 SDK build get NULL from `CNCopyCurrentNetworkInfo` on iOS 15-18?
- Does iOS write `HTTPSEnable`/`HTTPSProxy`/`HTTPSPort` for a manual Wi-Fi proxy?
- Which system services create `utun`/`ipsec` entries in `__SCOPED__` with no VPN?
- Does `res_ninit` reflect encrypted DNS (DoH/DoT profiles, `NEDNSSettingsManager`) or VPN DNS?
- Does a fully trusted profile root really pass dart:io on a current iOS device (Proxmox report)?

## Sources

- https://developer.apple.com/documentation/networkextension/nehotspotnetwork/fetchcurrent(completionhandler:)
- https://developer.apple.com/documentation/networkextension/nehotspotnetwork/securitytype
- https://developer.apple.com/documentation/networkextension/nehotspotnetworksecuritytype
- https://developer.apple.com/documentation/networkextension/nehotspotnetwork/issecure
- https://developer.apple.com/documentation/networkextension/nehotspotnetwork/signalstrength
- https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.networking.wifi-info
- https://developer.apple.com/documentation/systemconfiguration/cncopycurrentnetworkinfo
- https://developer.apple.com/forums/thread/733598 (signalStrength dummy value, DTS)
- https://developer.apple.com/forums/thread/784755 (fetchCurrent criteria, DTS)
- https://developer.apple.com/forums/thread/662663 (approximate location returns nil)
- https://developer.apple.com/forums/thread/826361 (CNCopyCurrentNetworkInfo after Xcode 26, DTS)
- https://developer.apple.com/forums/thread/826804
- https://developer.apple.com/news/upcoming-requirements/?id=04282026a
- https://github.com/fluttercommunity/plus_plugins/blob/network_info_plus-v5.0.3/packages/network_info_plus/network_info_plus/ios/Classes/FPPNetworkInfoPlusPlugin.m
- https://github.com/fluttercommunity/plus_plugins/blob/network_info_plus-v5.0.3/packages/network_info_plus/network_info_plus/ios/Classes/FPPHotspotNetworkInfoProvider.m
- https://developer.apple.com/documentation/xcode/build-settings-reference
- https://developer.apple.com/documentation/bundleresources/diagnosing-issues-with-entitlements
- https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles
- https://help.apple.com/xcode/mac/current/en.lproj/dev60b6fbbc7.html
- https://developer.apple.com/library/ios/qa/qa1814/_index.html
- https://developer.apple.com/help/account/reference/supported-capabilities-ios
- https://developer.apple.com/help/account/identifiers/enable-app-capabilities/
- https://developer.apple.com/documentation/cfnetwork/cfnetworkcopysystemproxysettings()
- https://github.com/apple-oss-distributions/configd/blob/main/Plugins/IPMonitor/proxy-configuration.c
- https://github.com/apple-oss-distributions/configd/blob/main/SystemConfiguration.fproj/SCSchemaDefinitionsPrivate.h
- https://developer.apple.com/forums/thread/65416 (proxy dictionary dumps, DTS)
- https://developer.apple.com/forums/thread/696533 (__SCOPED__ and per-app VPN, DTS)
- https://developer.apple.com/forums/thread/671678 (utun without VPN, DTS)
- https://developer.apple.com/forums/thread/684007 (ipsec without VPN)
- https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy
- https://developer.apple.com/documentation/network/nwpath/gateways
- https://developer.apple.com/documentation/network/nwpath/isexpensive
- https://developer.apple.com/documentation/network/nwinterface/interfacetype/other
- https://github.com/dart-lang/sdk/blob/3.13.7/runtime/bin/security_context_macos.cc
- https://github.com/dart-lang/sdk/blob/3.13.7/runtime/platform/globals.h
- https://api.dart.dev/stable/dart-io/SecurityContext/defaultContext.html
- https://github.com/apple-oss-distributions/Security/blob/main/OSX/sec/Security/SecTrust.c
- https://github.com/apple-oss-distributions/Security/blob/main/trust/trustd/SecTrustServer.c
- https://support.apple.com/en-us/102390 (Certificate Trust Settings)
- https://support.apple.com/en-us/103769 (TLS certificate requirements)
- https://github.com/dart-lang/sdk/issues/35462
- https://lore.proxmox.com/pve-devel/20250924130547.19071-2-s.shaji@proxmox.com
- https://github.com/apple-oss-distributions/libresolv/blob/main/res_init.c
- https://developer.apple.com/forums/thread/95613 (no full DNS view, DTS)
- https://developer.apple.com/forums/thread/768025 (no DNS server list on iOS, DTS)
