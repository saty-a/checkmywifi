# Android Wi-Fi platform facts: independent verification (A1-A9)

Second-pass check of the claims in `../README.md` (facts A1-A9). The goal was to refute each
claim from primary sources. Native code will be written from these facts.

- Date: 2026-12-11.
- Method: every source was fetched again from android.googlesource.com (gitiles `?format=TEXT`)
  and developer.android.com. Earlier downloads were not reused. API levels come from
  `platform/prebuilts/sdk/<N>/public/api/android.txt` for N = 1, 20, 21-35, and from the
  Connectivity module `framework/api/*.txt` on `android17-release`.
- Nothing was tested on a device. All findings come from AOSP source. OEM builds can differ.
- Wi-Fi (`com.android.wifi`) and Connectivity are updatable Mainline modules (Wi-Fi APEX since
  Android 11, per source.android.com). The module version, not only the OS version, decides
  behaviour such as the exact `ScanResult.capabilities` tokens.

## Verdicts

| Fact | Verdict | Short reason |
|---|---|---|
| A1 `getCurrentSecurityType()` | Confirmed | API 31; values verified; not redacted; PSK covers WPA1 and WPA2. Small naming note. |
| A2 `getConnectionInfo()` and `getTransportInfo()` redaction | Confirmed | Redaction logic matches source on 12-17. Two small notes. |
| A3 Capability constants and permissions | Confirmed | Levels and values match the SDK API files. |
| A4 Private DNS, DNS, proxy | Confirmed | DnsManager logic and ProxyInfo defaults match. |
| A5 Underlying Wi-Fi network under a VPN | Confirmed | `build()` also adds `NOT_VCN_MANAGED`. Harmless for normal Wi-Fi. |
| A6 `getWifiStandard()` and link getters | Confirmed | `INVALID_RSSI` is `@SystemApi`, so use the literal -127. |
| A7 `ScanResult.capabilities` format history | Corrected | Core history is right. Three details are wrong or imprecise (see below). |
| A8 `[WPS]` token and WPS IE parsing | Confirmed | WSC TLV header layout is now verified too. |
| A9 Redaction literals and `NEARBY_WIFI_DEVICES` | Confirmed | Location is still required on 13-17. |

## Corrections to apply

### A7.1 FT/PSK-SHA384, EAP-FT-SHA384 and PASN appear in Android 15 QPR2, not first in 16

`keyManagementToString()` already returns `"FT/PSK-SHA384"`, `"EAP-FT-SHA384"` and `"PASN"` on
`android15-qpr2-release` and on AOSP `main`. They are absent on `android-15.0.0_r1` and
`android15-qpr1-release`. Android 16 keeps them. The cipher rename (`CCMP` to `CCMP-128`, new
`CCMP-256` and `GCMP-128`) is new in Android 16, as claimed.

### A7.2 FILS tokens appeared in Android 11

Android 11 added the AKM tokens `FILS-SHA256` and `FILS-SHA384`. Android 11 also added the AKM
tokens `OSEN`, `WAPI-PSK` and `WAPI-CERT`. Android 12 renamed the FILS tokens to
`EAP-FILS-SHA256` and `EAP-FILS-SHA384`, together with `EAP` to `EAP/SHA1` and `EAP-SHA256` to
`EAP/SHA256`.

### A7.3 The duplicate `[WPA2-...]` token depends on the first AKM

`generateWPA2CapabilitiesString()` is the same from android-10.0.0_r1 to android-17.0.0_r2:

```java
if (cap.contains("EAP_SUITE_B_192")
        || (!cap.contains("RSN-EAP") && !cap.contains("RSN-FT/EAP")
        && !cap.contains("RSN-PSK") && !cap.contains("RSN-FT/PSK"))) {
    return "";
}
...
    // WPA3/WPA2 transition mode
    if (cap.contains("SAE")) {
        break;
    }
```

- The match is on `"RSN-"` directly followed by the AKM name. So only the first AKM in the RSNE
  counts.
- `[RSN-PSK+SAE-CCMP]` gives `[WPA2-PSK-CCMP][RSN-PSK+SAE-CCMP]`. An AP that lists SAE first
  gives `[RSN-SAE+PSK-CCMP]` and no WPA2 token at all.
- When SAE is present, only the first AKM is copied into the WPA2 token.
- Any `EAP_SUITE_B_192` in the entry suppresses the WPA2 token.
- Substring matching means `RSN-EAP/SHA1`, `RSN-EAP/SHA256`, `RSN-EAP-FILS-*`,
  `RSN-PSK-SHA256` and `RSN-FT/PSK-SHA384` also get a WPA2 token.

Impact: never require a `[WPA2-` token to classify a network as RSN on Android 10 and later.
The rule in the A7 implication ("`[WPA2-` or `[RSN-` means RSN") is still correct.

### A7.4 Caveat: module version, not OS version

The Wi-Fi module is an updatable APEX on Android 11 and later. A device on an older OS can run a
newer Wi-Fi module and then emit the newer tokens, such as `CCMP-128`. Parse by prefix and do not
branch on `SDK_INT` to choose a token format.

## Notes on confirmed facts

### A1 `WifiInfo.getCurrentSecurityType()`

- API 31. `SECURITY_TYPE_*` constants are public from API 31, and `SECURITY_TYPE_DPP = 13` from
  API 33 (prebuilts/sdk API files).
- Values: UNKNOWN -1, OPEN 0, WEP 1, PSK 2, EAP 3, SAE 4, EAP_WPA3_ENTERPRISE_192_BIT 5, OWE 6,
  WAPI_PSK 7, WAPI_CERT 8, EAP_WPA3_ENTERPRISE 9, OSEN 10, PASSPOINT_R1_R2 11, PASSPOINT_R3 12,
  DPP 13. They are identical on android16-qpr2-release and android17-release.
- OSEN is never returned: the converter has no OSEN case, and `WifiAnnotations.SecurityType`
  leaves it out. The developer.android.com "Value is one of" list also leaves it out.
  Naming note: on Android 12 the converter is the private `convertSecurityTypeToWifiInfo()`.
  `convertWifiConfigurationSecurityType()` exists from Android 13. Behaviour is the same.
- Source of the value:
  - Android 12: `getCandidateSecurityParams()`.
  - Android 13: `getLastUsedSecurityParams()`.
  - Android 14 and later: `handleNetworkConnectionEventInfo()` uses the `keyMgmtMask` that
    `SupplicantStaIfaceCallbackAidlImpl` sends only on `COMPLETED`. Without a mask it keeps the
    last-used params.
- `createWpaWpa2PersonalParams()` sets PSK with protocols RSN and WPA and ciphers CCMP and TKIP.
- Redaction copy constructor: `mSecurityType = source.mSecurityType` with no condition on
  12, 13, 14, 15, 16, 16-qpr2 and 17. `writeToParcel()` always writes it.
- The Wi-Fi network agent attaches `new WifiInfo(mWifiInfo)` as TransportInfo on 12 and 17.

### A2 `getConnectionInfo()` and `getTransportInfo()`

- `getConnectionInfo()` exists from API 1, is deprecated in API 31, and still works on
  android17-release. It returns `wifiInfo.makeCopy(redactions)`.
- Fine-location redaction is lifted only when `enforceCanAccessScanResults()` passes. That needs
  location on, `ACCESS_FINE_LOCATION` (coarse only for targetSdk < 29), the noted FINE_LOCATION
  app-op, the WIFI_SCAN app-op, and the current user.
- `getNetworkCapabilities()` passes `includeLocationSensitiveInfo = false` on 12 and 17. No
  targetSdk exception exists for TransportInfo; the targetSdk < S exception is only for owner UID.
- Callbacks include location fields only with `FLAG_INCLUDE_LOCATION_INFO` (value 1, API 31) and
  a passing `LocationPermissionChecker`. Registering with the flag but without permission does not
  throw. The fields are only redacted.
- Fields redacted under `REDACT_FOR_ACCESS_FINE_LOCATION`: BSSID, SSID, networkId, AP MLD MAC,
  MloLink AP MAC, device MAC, Passpoint FQDN, friendly name and unique id, information elements,
  networkKey.
  - Device MAC is redacted when either `REDACT_FOR_LOCAL_MAC_ADDRESS` or
    `REDACT_FOR_ACCESS_FINE_LOCATION` is set. Normal apps always get `02:00:00:00:00:00`.
- Never redacted: security type, RSSI, link speeds, frequency, Wi-Fi standard, IP address,
  supplicant state.
- Note: the owner UID reset is done by ConnectivityService when the caller is not the network
  owner. It is not part of `REDACT_FOR_NETWORK_SETTINGS`.
- Note: the `new WifiInfo()` early return when Wi-Fi is off exists from android-15.0.0_r1. It is
  not in 14.0.0_r1.
- WifiInfo implements TransportInfo only from API 31. In the public API files for 29 and 30 it
  implements only Parcelable, and so does the android-11.0.0_r1 source.

### A3 Capability constants

- Public API files give: `NET_CAPABILITY_VALIDATED = 16` and `CAPTIVE_PORTAL = 17` from API 23.
  `INTERNET = 12`, `NOT_VPN = 15`, `TRANSPORT_WIFI = 1`, `TRANSPORT_VPN = 4`, `hasCapability()`
  and `hasTransport()` are from API 21.
- `NET_CAPABILITY_PARTIAL_CONNECTIVITY = 24` is `@hide @SystemApi`. It is in the system API file
  from API 29, absent from public API 21-35, and only in `system-current.txt` on android17.
- `ACCESS_NETWORK_STATE` has protection level `normal|instant`.
- ConnectivityService strips no capability bits. `hasCapability()` checks only
  `0 <= cap <= MAX_NET_CAPABILITY`.
- Note: the partial-connectivity bit does not exist before API 29, so `hasCapability(24)` is
  always false there.

### A4 Private DNS, DNS and proxy

- `updatePrivateDnsStatus()`: `usingPrivateDns = strictMode || validated` and
  `privateDnsServerName = strictMode ? hostname : null`. The three-state reading is correct.
- LinkProperties parcels DNS servers, Private DNS flag and name, and proxy. Only the captive
  portal API URL and data are sanitized.
- PAC proxy: host `"localhost"`, port `LOCAL_PORT = -1` until the local proxy binds. Direct proxy:
  `getPacFileUrl()` returns `Uri.EMPTY`, although its javadoc says null.
- `getDefaultProxy()` (API 23) maps to `getProxyForNetwork()`, which enforces no permission. The
  order is: global proxy, then bound network, then the caller's default network (the VPN when one
  applies).
- `Settings.Global.PRIVATE_DNS_MODE`, `PRIVATE_DNS_SPECIFIER` and `PRIVATE_DNS_DEFAULT_MODE` are
  `@hide @Readable` on 12 and 17. An unknown or empty value maps to opportunistic.

### A5 Underlying Wi-Fi network under a VPN

- Android 9 `Vpn.updateCapabilities()` adds the transports of declared underlying networks. With
  null underlying networks it adds only `TRANSPORT_VPN`.
- Current ConnectivityService uses `underlyingNetworksOrDefault()` (null means the default
  network). `getUnderlyingNetworks()` is cleared for callers without NETWORK_FACTORY or
  NETWORK_SETTINGS.
- `getAllNetworks()` enforces only `ACCESS_NETWORK_STATE` and filters nothing on android17.
- Default capabilities: NOT_RESTRICTED, TRUSTED and NOT_VPN, plus NOT_BANDWIDTH_CONSTRAINED when
  `SdkLevel.isAtLeastV()`. `NET_CAPABILITY_NOT_BANDWIDTH_CONSTRAINED = 37` is a `@FlaggedApi`
  public field on android17, and is absent from public API 35.
- Note: `NetworkRequest.Builder.build()` also deduces `NOT_VCN_MANAGED` (API 31 and later)
  because all default capabilities are VCN-supported. Normal Wi-Fi has it.
- UID matching: `satisfiedByUids()` returns true when the network has no UID ranges.
- `onAvailable` javadoc: from O (API 26) it is followed by `onCapabilitiesChanged`, then
  `onLinkPropertiesChanged` and `onBlockedStatusChanged`.
- Design note: `getAllNetworks()` can return more than one Wi-Fi network (STA+STA, restricted).
  Also check `NET_CAPABILITY_INTERNET` and `NOT_RESTRICTED`.

### A6 Wi-Fi standard and link getters

- `getWifiStandard()` is API 30. WIFI_STANDARD values: UNKNOWN 0, LEGACY 1, 11N 4, 11AC 5 and
  11AX 6 (API 30); 11AD 7 (API 31); 11BE 8 (API 33). Values 2 and 3 do not exist.
- `getFrequency()` is API 21; `getRssi()`, `getLinkSpeed()` and `getHiddenSSID()` are API 1.
  Tx/Rx link speed getters are API 29; max supported Tx/Rx are API 30.
- `INVALID_RSSI = -127` is `@SystemApi`. `LINK_SPEED_UNKNOWN = -1` is public from API 29.
- `getHiddenSSID()`:
  - 13-17: `mIsHiddenSsid` is not copied and not parceled, so apps always get false.
  - 9-11: the redacted SSID is `WifiSsid.createFromHex(null)`. Its empty octets make
    `isHidden()` true.

### A7 Confirmed parts

- 7.0-7.1: `getScanResults()` returns wpa_supplicant `flags=`. The RSN IE prints as `WPA2`, and
  as `RSN` only for mesh. WPS is printed before `[ESS]`. HalWifiScannerImpl delegates single scans
  to SupplicantWifiScannerImpl. gscan `buildCapabilities()` omits the cipher.
- 8.0-9: wificond, then `generateCapabilitiesString()`. The token is `"WPA2"`. Unknown AKMs are
  dropped and an empty list defaults to EAP. `[WPS]` comes after `[ESS]`.
- Commit f7364b4 is dated 2017-05-25 (bug 62034562).
- Commit 4a1a151 is dated 2018-10-15. It changed `PROTOCOL_WPA2` to `PROTOCOL_RSN` and the
  token `"WPA2"` to `"RSN"`.
- Commit b55924f is dated 2019-06-21 (bug 135733338). It adds the WPA2 duplicate token.
- Android 11 added `[IBSS]`.
- `[MFPR]` and `[MFPC]` appear from 12. On 12-13 they need a group management cipher; from 14
  they are always emitted.
- Other first appearances: DPP 13, SAE_EXT_KEY 14, `[RSNO]` 15 QPR1, `CCMP-128` 16 and
  17.0.0_r2.
- AOSP `main` InformationElementUtil is byte-identical to android15-qpr2-release.

### A8 WPS

- Android 8+: `isWpsElement()` compares the first 4 bytes, little-endian, to `0x04f25000`
  (00 50 F2 04). `[WPS]` comes after `[ESS]` and `[IBSS]`, and before `[MFPR]`, `[MFPC]` and
  `[RSNO]`.
- The `TODO(b/62134557)` comment is gone in android-17.0.0_r2. Behaviour is unchanged: `[WPS]` is
  still only a flag.
- Android 7: wpa_supplicant emits one of `[WPS-PBC]`, `[WPS-AUTH]`, `[WPS-PIN]` or `[WPS]`.
- `ScanResult.InformationElement` EID constants are `@hide` (`EID_VSA = 221`). `bytes` excludes
  the element ID and length, and also the extension ID.
- `WifiInfo.getInformationElements()` comes from `ScanRequestProxy.getScanResult(bssid)`.
- WSC attributes: 0x1044 WPS State (1 = not configured, 2 = configured), 0x1057 AP Setup Locked,
  0x1041 Selected Registrar, 0x1012 Device Password ID (0x0000 = PIN, 0x0004 = push button),
  0x1053 Selected Registrar Config Methods, 0x1008 Config Methods, 0x104A Version.
- Newly verified: `wps_attr_parse.c` reads each TLV as a 2-byte big-endian type, then a 2-byte
  big-endian length.

### A9 Redaction literals and NEARBY_WIFI_DEVICES

- `DEFAULT_MAC_ADDRESS = "02:00:00:00:00:00"` (`@SystemApi`) is the same on 13, 14, 15, 16,
  16-qpr2 and 17. `WifiManager.UNKNOWN_SSID = "<unknown ssid>"` is public from API 30.
- `getConnectionInfo()`, `getScanResults()` and `startScan()` all call
  `enforceCanAccessScanResults()` on 13, 16 and 17. `NEARBY_WIFI_DEVICES` (API 33, dangerous) does
  not replace location here. The developer guide agrees.
- Gating history:
  - 7.0 and 8.0: only the device MAC is hidden.
  - 8.1: `canAccessFullConnectionInfo()`.
  - 9: coarse or fine location, plus location on.
  - 10 and later: fine location for targetSdk 29 and later.
- The guide suggests `maxSdkVersion="32"` for `ACCESS_FINE_LOCATION`. That would break SSID,
  BSSID and scans on API 33 and later. Do not use it if those are needed.

## Primary sources

AOSP (android.googlesource.com):

- packages/modules/Wifi: `framework/java/android/net/wifi/{WifiInfo,WifiManager,ScanResult,SecurityParams,MloLink,WifiAnnotations}.java`
  on `android-12.0.0_r1` .. `android-16.0.0_r1`, `android16-qpr2-release`, `android17-release`.
- packages/modules/Wifi: `service/java/com/android/server/wifi/{ClientModeImpl,WifiServiceImpl,SupplicantStaIfaceCallbackAidlImpl}.java`
  and `service/.../util/{WifiPermissionsUtil,InformationElementUtil}.java`, including tags
  `android-17.0.0_r1` and `android-17.0.0_r2`, branches `android15-qpr1-release`,
  `android15-qpr2-release`, `android16-release`, `android16-qpr1-release` and `main`.
- frameworks/opt/net/wifi at `android-7.0.0_r1` .. `android-11.0.0_r1`:
  `InformationElementUtil`, `WifiNative`, `HalWifiScannerImpl`, `SupplicantWifiScannerImpl`,
  `WifiStateMachine`, `WificondControl`, `WifiServiceImpl`, `WifiPermissionsUtil`.
- frameworks/opt/net/wifi commits `f7364b4baea06722022b7c6519ace0556481cc06`,
  `4a1a1513fcd2846f914f3134eb8db81e59073a2c` and
  `b55924f05bde1a901aa0ef45368b47cd06816658`.
- packages/modules/Connectivity on `android17-release` and `android-12.0.0_r1`:
  - `ConnectivityService`, `DnsManager`.
  - `ConnectivityManager`, `NetworkCapabilities`, `NetworkRequest`, `LinkProperties`,
    `ProxyInfo`.
  - `staticlibs/.../LocationPermissionChecker`, `ConnectivitySettingsUtils`.
  - `framework/api/{current,system-current,module-lib-current}.txt`.
- frameworks/base:
  - `core/java/android/provider/Settings.java` on `android-12.0.0_r1` and `android17-release`.
  - `core/res/AndroidManifest.xml` on `android17-release`.
  - `wifi/java/android/net/wifi/{WifiInfo,WifiSsid}.java` on `android-11.0.0_r1`.
  - `services/core/java/com/android/server/connectivity/Vpn.java` on `android-9.0.0_r1`.
- external/wpa_supplicant_8:
  - `wpa_supplicant/ctrl_iface.c` on `android-7.0.0_r1`.
  - `src/wps/wps_defs.h` and `src/wps/wps_attr_parse.c` on `main`.
- prebuilts/sdk on `main`: `<N>/public/api/android.txt` for N = 1, 20, 21-35, and
  `28/system/api/android.txt` and `29/system/api/android.txt`.

Developer documentation:

- https://developer.android.com/reference/android/net/wifi/WifiInfo
- https://developer.android.com/sdk/api_diff/31/changes/android.net.wifi.WifiInfo
- https://developer.android.com/develop/connectivity/wifi/wifi-permissions
- https://source.android.com/docs/core/ota/modular-system/wifi
