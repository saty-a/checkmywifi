# Android Wi-Fi security: verified platform facts (API 24-36)

Research notes for the planned native Kotlin MethodChannel that reads the current Wi-Fi
connection directly instead of matching the BSSID against cached `ScanResult.capabilities`.

Verified on 2026-12-10 against developer.android.com reference pages and AOSP source on
android.googlesource.com. AOSP `main` for `packages/modules/Wifi` is frozen at the Android 15 QPR2
level, so Android 16 and 17 behaviour was checked on the `android16-*` and `android17-release`
branches and the `android-16.0.0_r1` and `android-17.0.0_r2` tags.

Nothing here was tested on a device. Every claim comes from source or reference docs.
Items marked "medium" or "low" confidence need a device check.

## Recommended read path

API 31-36:

1. Register a short-lived `ConnectivityManager.NetworkCallback(FLAG_INCLUDE_LOCATION_INFO)` with
   `registerNetworkCallback()` on `NetworkRequest.Builder().addTransportType(TRANSPORT_WIFI)`.
   The default request carries `NET_CAPABILITY_NOT_VPN`, so it matches the physical Wi-Fi network
   even while a VPN is the default network.
2. Take the first `onCapabilitiesChanged()`. `(WifiInfo) caps.getTransportInfo()` gives
   `getCurrentSecurityType()` always. It gives SSID and BSSID only when location services are on
   and `ACCESS_FINE_LOCATION` is granted.
3. Take the first `onLinkPropertiesChanged()` for DNS, Private DNS and proxy of the Wi-Fi network.
4. Unregister the callback. Apply a short timeout and treat "no callback" as "not on Wi-Fi".
5. Synchronous fallback: `WifiManager.getConnectionInfo()`. It is deprecated but still works
   through Android 17, and its security type is never redacted.

API 24-30:

- Use `WifiManager.getConnectionInfo()` for SSID, BSSID, RSSI, frequency and link speed.
- No API reports the security of the current connection. The only source is
  `ScanResult.capabilities` for the matching BSSID. Parse it with the version-aware rules in A7.
- For the Wi-Fi network under a VPN, call `getAllNetworks()` and keep the network where
  `hasTransport(TRANSPORT_WIFI) && !hasTransport(TRANSPORT_VPN)`.

## A1. `WifiInfo.getCurrentSecurityType()`

- Added in API 31. Returns `SECURITY_TYPE_UNKNOWN` when not connected.
- Constants (API 31 unless noted):

  | Constant | Value |
  |---|---|
  | `SECURITY_TYPE_UNKNOWN` | -1 |
  | `SECURITY_TYPE_OPEN` | 0 |
  | `SECURITY_TYPE_WEP` | 1 |
  | `SECURITY_TYPE_PSK` | 2 |
  | `SECURITY_TYPE_EAP` | 3 |
  | `SECURITY_TYPE_SAE` | 4 |
  | `SECURITY_TYPE_EAP_WPA3_ENTERPRISE_192_BIT` | 5 |
  | `SECURITY_TYPE_OWE` | 6 |
  | `SECURITY_TYPE_WAPI_PSK` | 7 |
  | `SECURITY_TYPE_WAPI_CERT` | 8 |
  | `SECURITY_TYPE_EAP_WPA3_ENTERPRISE` | 9 |
  | `SECURITY_TYPE_OSEN` | 10 |
  | `SECURITY_TYPE_PASSPOINT_R1_R2` | 11 |
  | `SECURITY_TYPE_PASSPOINT_R3` | 12 |
  | `SECURITY_TYPE_DPP` | 13 (API 33) |

  The list is unchanged on the Android 16 QPR2 and Android 17 branches.
  `SECURITY_TYPE_OSEN` is never returned: `convertWifiConfigurationSecurityType()` has no OSEN
  case, so an OSEN connection maps to `UNKNOWN`.
- It is not read from the beacon. It is the security type the framework used for the connection:
  - Android 12: the candidate security params chosen by network selection.
  - Android 13: the last-used security params of the saved network.
  - Android 14 and later: at `COMPLETED`, `ClientModeImpl.handleNetworkConnectionEventInfo()` maps
    the key-management mask reported by the supplicant AIDL HAL to a security type. If the HAL
    reports no mask, it falls back to the last-used params.

  So it reflects the AKM family (PSK vs SAE, EAP vs WPA3-Enterprise). It does not encode cipher
  (CCMP vs TKIP) or protocol (WPA vs RSN).
- `SECURITY_TYPE_PSK` covers WPA1 and WPA2. `SecurityParams.createWpaWpa2PersonalParams()` sets
  protocols RSN and WPA, and pairwise ciphers CCMP and TKIP. A WPA1-TKIP network and a WPA2-CCMP
  network both report 2.
- Not redacted. The redacting copy constructor `WifiInfo(WifiInfo source, long redactions)` (used by
  `makeCopy()`) copies `mSecurityType = source.mSecurityType` without any condition, and the field
  is always parceled. This holds on 12.0.0_r1, 13, 14, 15, 16.0.0_r1, 16-qpr2 and 17-release. An
  app with no location permission still gets it from `getConnectionInfo()` (needs
  `ACCESS_WIFI_STATE`) or from `getTransportInfo()` (needs `ACCESS_NETWORK_STATE`).

## A2. `getConnectionInfo()` vs `getNetworkCapabilities().getTransportInfo()`

- `WifiManager.getConnectionInfo()`: added in API 1, deprecated in API 31, still works through
  Android 17.
  - `WifiServiceImpl` returns `makeCopy(redactions)`. It removes the location redaction only if
    `WifiPermissionsUtil.enforceCanAccessScanResults()` passes. That check needs all of these:
    location services on, `ACCESS_FINE_LOCATION` (targetSdk 29 and later) with the FINE_LOCATION
    app-op, the `OPSTR_WIFI_SCAN` app-op, and a caller in the current user.
  - The security type is always present.
  - When Wi-Fi is not enabled it returns an empty `new WifiInfo()`.
  - On multi-STA devices it returns the internet-providing connection.
- `ConnectivityManager.getNetworkCapabilities(network)` (API 21, needs `ACCESS_NETWORK_STATE`)
  always redacts location fields. `ConnectivityService` passes
  `includeLocationSensitiveInfo = false`, whatever the permissions or target SDK are. The javadoc
  says the same.
- Only a `NetworkCallback` built with `FLAG_INCLUDE_LOCATION_INFO` (value 1, API 31; constructor
  `NetworkCallback(int)` is API 31) gets unredacted fields. Even then, the location permission check
  must pass: location services on, `ACCESS_FINE_LOCATION` and the FINE_LOCATION app-op.
- Fields cleared by `REDACT_FOR_ACCESS_FINE_LOCATION`:
  - BSSID becomes `"02:00:00:00:00:00"`.
  - SSID becomes null, so `getSSID()` returns `"<unknown ssid>"`.
  - `networkId` becomes -1.
  - AP MLD MAC and the AP MAC of each `MloLink` become null.
  - Device MAC becomes `"02:00:00:00:00:00"`.
  - Passpoint FQDN, provider friendly name and unique ID become null.
  - `getInformationElements()` returns null, and the network key becomes null.
- Never redacted: security type, RSSI, link speeds, frequency, Wi-Fi standard, IP address,
  supplicant state.
- `REDACT_FOR_NETWORK_SETTINGS` has two effects. The requesting package becomes null, and
  `isPrimary()` throws `SecurityException`.
- API 29-30: `getTransportInfo()` exists (API 29), but `WifiInfo` did not implement `TransportInfo`
  until API 31, so for Wi-Fi it returns null.

## A3. NetworkCapabilities constants

| Constant | Value | API | Public? |
|---|---|---|---|
| `NET_CAPABILITY_VALIDATED` | 16 | 23 | yes |
| `NET_CAPABILITY_CAPTIVE_PORTAL` | 17 | 23 | yes |
| `NET_CAPABILITY_PARTIAL_CONNECTIVITY` | 24 | system API 29 | no, `@SystemApi` up to the Android 17 branch |
| `TRANSPORT_WIFI` | 1 | 21 | yes |
| `TRANSPORT_VPN` | 4 | 21 | yes |
| `NET_CAPABILITY_NOT_VPN` | 15 | 21 | yes |
| `NET_CAPABILITY_INTERNET` | 12 | 21 | yes |

- `hasCapability()` and `hasTransport()` are API 21.
- `ACCESS_NETWORK_STATE` (normal permission) is the only permission needed for
  `getNetworkCapabilities()`, `getActiveNetwork()` and `registerNetworkCallback()`.
- `ConnectivityService` does not strip capability bits for normal apps. It redacts only UIDs, SSID,
  specifier, admin and allowed UIDs, underlying networks, owner UID and the transport info.
- `hasCapability(24)` with the literal value therefore works. It still relies on a non-SDK
  constant (medium confidence).

## A4. LinkProperties, Private DNS, proxy

- `LinkProperties.isPrivateDnsActive()` and `getPrivateDnsServerName()`: API 28.
  `getDnsServers()` and `getHttpProxy()`: API 21. All come from `getLinkProperties(Network)` (needs
  `ACCESS_NETWORK_STATE`) or from `onLinkPropertiesChanged()`. All are parceled to apps.
- `ProxyInfo.getHost()`, `getPort()`, `getPacFileUrl()` and `getExclusionList()`: API 21.
  - For a PAC proxy, host is `"localhost"` and port is -1 until the local PAC proxy binds a port.
  - For a direct proxy, `getPacFileUrl()` returns `Uri.EMPTY`, not null.
- `ConnectivityManager.getDefaultProxy()`: API 23, no permission. The service-side
  `getProxyForNetwork()` enforces no permission. It returns the global proxy first, then the proxy
  of the process-bound network, then the proxy of the default network. When a VPN is the default
  network, that is the VPN's proxy.
- `DnsManager.updatePrivateDnsStatus()` sets these two values:
  - `usingPrivateDns = strictMode || hasValidatedServer`
  - `privateDnsServerName = strictMode ? hostname : null`
- How to read the mode:

  | `isPrivateDnsActive()` | `getPrivateDnsServerName()` | Meaning |
  |---|---|---|
  | true | non-null | Strict mode |
  | true | null | Opportunistic mode with a validated DoT server |
  | false | (any) | Off, or opportunistic with no validated server |

  The last row cannot be split using LinkProperties alone.
- The configured mode is also stored in the hidden key `Settings.Global` `"private_dns_mode"`.
  - Values: `"off"`, `"opportunistic"`, `"hostname"`. An empty value falls back to
    `"private_dns_default_mode"`, then to opportunistic.
  - The key is `@hide` but annotated `@Readable`, so `Settings.Global.getString()` should work.
  - This is non-SDK and was not tested on a device (medium confidence).

## A5. Wi-Fi network under an active VPN

- `getActiveNetwork()` (API 23) returns the VPN network.
- The VPN's `NetworkCapabilities` include the transports of its underlying networks
  (`applyUnderlyingCapabilities()`). Android 9 already did this when the VPN declared its
  underlying networks. Current AOSP treats null underlying networks as "the default network". So a
  VPN network can report `TRANSPORT_WIFI`. Check `TRANSPORT_VPN` first.
- Underlying networks (`getUnderlyingNetworks()`) are `@SystemApi` and redacted for normal apps.
- API 21 and later: call `getAllNetworks()`, then keep the network where
  `getNetworkCapabilities(n).hasTransport(TRANSPORT_WIFI) && !hasTransport(TRANSPORT_VPN)`. Then call
  `getLinkProperties(n)` on it.
- `getAllNetworks()` is deprecated in API 31 but still works on 31-36 and on the Android 17 branch.
  It returns every network in `mNetworkForNetId` and only enforces `ACCESS_NETWORK_STATE`.
- Preferred on API 31 and later: a `registerNetworkCallback()` listen on a `TRANSPORT_WIFI` request,
  as described in "Recommended read path".
  - `NetworkRequest.Builder()` defaults to `NOT_RESTRICTED`, `TRUSTED`, `NOT_VPN` (plus
    `NOT_BANDWIDTH_CONSTRAINED` on Android 15 and later), with a single UID equal to the app's UID.
  - Wi-Fi networks have no UID ranges, so they match. `setIncludeOtherUidNetworks()` (API 31) is
    not needed.
  - Starting with API 26, `onAvailable()` is immediately followed by `onCapabilitiesChanged()` and
    then `onLinkPropertiesChanged()`.

## A6. Link details

- `WifiInfo.getWifiStandard()`: API 30. Values are in `ScanResult`:

  | Constant | Value | API |
  |---|---|---|
  | `WIFI_STANDARD_UNKNOWN` | 0 | 30 |
  | `WIFI_STANDARD_LEGACY` | 1 | 30 |
  | `WIFI_STANDARD_11N` | 4 | 30 |
  | `WIFI_STANDARD_11AC` | 5 | 30 |
  | `WIFI_STANDARD_11AX` | 6 | 30 |
  | `WIFI_STANDARD_11AD` | 7 | 31 |
  | `WIFI_STANDARD_11BE` | 8 | 33 |

  Values 2 and 3 are unused. There are no new values on the Android 17 branch.
- `getFrequency()` is API 21. `getRssi()` and `getLinkSpeed()` are API 1.
  `getTx/RxLinkSpeedMbps()` are API 29. `getMaxSupportedTx/RxLinkSpeedMbps()` are API 30.
  None of these is location-gated.
- `getHiddenSSID()` (API 1) is unreliable:
  - Android 13 and later: `mIsHiddenSsid` is neither copied in `makeCopy()` nor parceled, so apps
    always get false.
  - Android 12 and earlier: it returned `WifiSsid.isHidden()`, which is true for all-zero or empty
    SSID octets. On 9-11, a location-redacted SSID (`createFromHex(null)`) makes it true.

## A7. `ScanResult.capabilities` format history

- Android 7.0-7.1 (API 24-25): `getScanResults()` comes from the wpa_supplicant `BSS ... flags=`
  text. `HalWifiScannerImpl` delegates single scans to `SupplicantWifiScannerImpl`.
  - wpa_supplicant `ctrl_iface.c` labels the RSN IE `WPA2`, the WPA IE `WPA` and OSEN `OSEN`.
    There is no `RSN` token.
  - The WPS token comes before `[ESS]`.
  - Example: `[WPA2-PSK-CCMP][WPS][ESS]`.
  - Results from the gscan HAL use `InformationElementUtil.Capabilities.buildCapabilities()`,
    which also uses `WPA2` but omits the cipher (`[WPA2-PSK][ESS]`).
- Android 8.0-9 (API 26-28): the framework `InformationElementUtil.generateCapabilitiesString()`
  produces `protocolToString(PROTOCOL_WPA2) = "WPA2"`. Example: `[WPA2-PSK-CCMP][ESS]`.
  - `[WPS]` comes after `[ESS]` (commit f7364b4ba, 2017-05-25).
  - Unknown AKMs (SAE, OWE, Suite-B) are dropped, and an empty AKM list defaults to EAP. A WPA3-SAE
    only AP therefore shows as `[WPA2-EAP-CCMP][ESS]`.
- Android 10 (API 29) and later:
  - Commit `4a1a1513fcd2846f914f3134eb8db81e59073a2c` (2018-10-15, "opt/net/wifi: Add support for
    WPA3 and OWE") changed the token to `RSN`.
  - Commit `b55924f05bde1a901aa0ef45368b47cd06816658` (2019-06-21, bug 135733338, "add WPA2
    symbol") adds a duplicate `WPA2` token. It is added only for RSN entries containing PSK, EAP,
    FT/PSK or FT/EAP, and never for Suite-B.

  Both commits ship in android-10.0.0_r1. Examples:

  | Network | `capabilities` |
  |---|---|
  | WPA2-PSK | `[WPA2-PSK-CCMP][RSN-PSK-CCMP][ESS]` |
  | WPA2/WPA3 transition | `[WPA2-PSK-CCMP][RSN-PSK+SAE-CCMP][ESS]` |
  | WPA3-SAE only | `[RSN-SAE-CCMP][ESS]` |
  | OWE | `[RSN-OWE-CCMP][ESS]` |

- Later changes:
  - Android 11: `[IBSS]`, OSEN and WAPI protocols, the SMS4 cipher.
  - Android 12: `EAP` renamed `EAP/SHA1`, `EAP-SHA256` renamed `EAP/SHA256`, and `EAP-FILS-*`
    names. Adds `[MFPR]` and `[MFPC]`. On 12-13 they appear only when a group management cipher is
    present; on 14 and later they always appear.
  - Android 13: `DPP`.
  - Android 14: `SAE_EXT_KEY` and `FT/SAE_EXT_KEY`.
  - Android 15 QPR1: `[RSNO]` (RSN Override element; the override RSNE adds another RSN entry).
  - Android 16: `FT/PSK-SHA384`, `EAP-FT-SHA384` and `PASN`. Cipher tokens renamed: `CCMP` becomes
    `CCMP-128`; new `CCMP-256` and `GCMP-128`; `GCMP-256` is unchanged. Example:
    `[WPA2-PSK-CCMP-128][RSN-PSK-CCMP-128][ESS]`. Android 17 is the same.
- Parser rules:
  - Treat any `[WPA2-` or `[RSN-` token as RSN, which means WPA2 or WPA3.
  - Treat `[WPA-` as WPA1. Both present means mixed mode.
  - The rule "PSK without RSN means WPA1" misgrades every WPA2 network on Android 7-9.
  - Match ciphers by prefix (`CCMP*`, `GCMP*`, `TKIP`). An exact `-CCMP]` match breaks on
    Android 16.
  - On API 26-28, `[WPA2-EAP-...]` may really be SAE or OWE.
  - On API 33 and later, prefer `ScanResult.getSecurityTypes()`. It returns `WifiInfo.SECURITY_TYPE_*`
    values for the first matching security family.

## A8. WPS

- Android 8.0 and later: `[WPS]` appears when the beacon or probe response contains the WPS vendor
  IE (OUI 00:50:F2, type 0x04).
- The framework does not parse that IE further (TODO b/62134557). `[WPS]` therefore means "WPS
  advertised". It does not say whether WPS is configured, locked, or in active PIN or PBC mode.
- Android 7: wpa_supplicant emits one of `[WPS]`, `[WPS-PBC]`, `[WPS-AUTH]`, `[WPS-PIN]`. Match the
  `[WPS` prefix.
- Other app-readable sources (both need location, like scans):
  - `ScanResult.getInformationElements()` (API 30).
  - `WifiInfo.getInformationElements()` (API 31). It is filled from the framework scan cache at the
    last supplicant state change, and is null if the BSSID was not in the cache.
- The `ScanResult.InformationElement` EID constants are `@hide`, so use the literal 221 (vendor
  specific).
- `getBytes()` excludes the element ID and length. It starts with `00 50 F2 04`, followed by
  WPS TLV attributes (2-byte type, 2-byte length; big-endian per the WSC format, medium confidence).
  Attribute IDs from wpa_supplicant `wps_defs.h`:

  | ID | Attribute | Values |
  |---|---|---|
  | 0x1044 | Wi-Fi Protected Setup State | 1 = not configured, 2 = configured |
  | 0x1057 | AP Setup Locked | |
  | 0x1041 | Selected Registrar | |
  | 0x1012 | Device Password ID | 0x0000 = PIN, 0x0004 = push button |
  | 0x1053 | Selected Registrar Config Methods | |
  | 0x1008 | Config Methods | |
  | 0x104A | Version | |

  Concatenate multiple WPS vendor IEs before parsing. No public API exposes the AP's WPS state
  directly.

## A9. Redaction literals and NEARBY_WIFI_DEVICES

- The redacted BSSID is still `"02:00:00:00:00:00"` (`WifiInfo.DEFAULT_MAC_ADDRESS`,
  `@SystemApi`). The unknown SSID is still `WifiManager.UNKNOWN_SSID = "<unknown ssid>"`
  (public since API 30). Both are unchanged on 13, 14, 15, 16 and the 17 branch.
- These literals are ambiguous:
  - A redacted copy reports BSSID `02:00:00:00:00:00` even when disconnected. An unredacted copy
    reports null when disconnected.
  - `"<unknown ssid>"` means either "not connected" or "no permission".
  - Use the supplicant state or ConnectivityManager to tell the two apart.
- `NEARBY_WIFI_DEVICES` (API 33, dangerous) does not replace location for
  `getConnectionInfo()` SSID/BSSID. It does not replace location for `getScanResults()` or
  `startScan()` either. All three call `enforceCanAccessScanResults()`, which needs location
  services on, `ACCESS_FINE_LOCATION` and the WIFI_SCAN app-op.
- The developer guide lists the APIs that need `NEARBY_WIFI_DEVICES`: local-only hotspot, Wi-Fi
  Aware, Wi-Fi P2P and RTT. It says `getScanResults()` and `startScan()` still need
  `ACCESS_FINE_LOCATION` when targeting 13 and later.
- Keep `ACCESS_FINE_LOCATION` without `maxSdkVersion="32"` if SSID, BSSID or scans are needed on
  API 33 and later.
- History of SSID/BSSID gating:
  - API 24-26: visible with `ACCESS_WIFI_STATE` only.
  - API 27 (8.1): gated by `canAccessFullConnectionInfo()`.
  - API 28: gated by `enforceCanAccessScanResults()` (coarse or fine location, plus location
    services on).
  - API 29 and later: fine location required for targetSdk 29 and later.

## Open questions

- Wi-Fi is an updatable mainline module, so capability tokens such as `CCMP-128` may follow the
  module version rather than the OS version. This was not verified.
- Whether a given device's supplicant HAL reports the key-management mask on Android 14 and later
  depends on the vendor.
- These need a device check: `getHiddenSSID()` always returning false on 13 and later, the
  runtime readability of `Settings.Global "private_dns_mode"` for targetSdk 36, and how often
  `WifiInfo.getInformationElements()` is null.

## Primary sources

- https://developer.android.com/reference/android/net/wifi/WifiInfo
- https://developer.android.com/reference/android/net/wifi/WifiManager
- https://developer.android.com/reference/android/net/wifi/ScanResult
- https://developer.android.com/reference/android/net/NetworkCapabilities
- https://developer.android.com/reference/android/net/ConnectivityManager
- https://developer.android.com/reference/android/net/ConnectivityManager.NetworkCallback
- https://developer.android.com/reference/android/net/LinkProperties
- https://developer.android.com/reference/android/net/ProxyInfo
- https://developer.android.com/develop/connectivity/wifi/wifi-permissions
- https://android.googlesource.com/platform/packages/modules/Wifi/+/refs/heads/android17-release/framework/java/android/net/wifi/WifiInfo.java
- https://android.googlesource.com/platform/packages/modules/Wifi/+/refs/heads/android17-release/service/java/com/android/server/wifi/WifiServiceImpl.java
- https://android.googlesource.com/platform/packages/modules/Wifi/+/refs/heads/android17-release/service/java/com/android/server/wifi/util/WifiPermissionsUtil.java
- https://android.googlesource.com/platform/packages/modules/Wifi/+/refs/heads/main/service/java/com/android/server/wifi/ClientModeImpl.java
- https://android.googlesource.com/platform/packages/modules/Wifi/+/refs/heads/main/framework/java/android/net/wifi/SecurityParams.java
- https://android.googlesource.com/platform/packages/modules/Wifi/+/refs/tags/android-16.0.0_r1/service/java/com/android/server/wifi/util/InformationElementUtil.java
- https://android.googlesource.com/platform/frameworks/opt/net/wifi/+/refs/tags/android-9.0.0_r1/service/java/com/android/server/wifi/util/InformationElementUtil.java
- https://android.googlesource.com/platform/frameworks/opt/net/wifi/+/refs/tags/android-10.0.0_r1/service/java/com/android/server/wifi/util/InformationElementUtil.java
- https://android.googlesource.com/platform/frameworks/opt/net/wifi/+/4a1a1513fcd2846f914f3134eb8db81e59073a2c
- https://android.googlesource.com/platform/frameworks/opt/net/wifi/+/b55924f05bde1a901aa0ef45368b47cd06816658
- https://android.googlesource.com/platform/external/wpa_supplicant_8/+/refs/tags/android-7.0.0_r1/wpa_supplicant/ctrl_iface.c
- https://android.googlesource.com/platform/external/wpa_supplicant_8/+/refs/heads/main/src/wps/wps_defs.h
- https://android.googlesource.com/platform/packages/modules/Connectivity/+/refs/heads/android17-release/service/src/com/android/server/ConnectivityService.java
- https://android.googlesource.com/platform/packages/modules/Connectivity/+/refs/heads/android17-release/service/src/com/android/server/connectivity/DnsManager.java
- https://android.googlesource.com/platform/packages/modules/Connectivity/+/refs/heads/android17-release/framework/api/system-current.txt
- https://android.googlesource.com/platform/frameworks/base/+/refs/heads/main/core/java/android/provider/Settings.java
