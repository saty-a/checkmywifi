# Network probe facts: independent verification (C1-C7)

Second-pass check of the claims in `../README.md` (facts C1-C7). The goal was to refute each
claim from primary sources. Native code will be written from these facts.

- Date: 2026-12-11. Live network tests ran on 2026-12-10 at about 18:50 UTC.
- Method: every source was fetched again. Earlier downloads were not reused.
  - AOSP: git clones and gitiles `?format=TEXT` (DnsResolver on `main` and `android-17.0.0_r2`,
    bionic on `main` and `android-17.0.0_r2`, Connectivity, NetworkStack, Conscrypt, libcore,
    system/core).
  - Dart SDK raw files at tags 3.10.0, 3.12.0, 3.12.2, 3.13.0, 3.13.6, 3.13.7, 3.14.0, 3.14.3
    and `main`. Flutter engine sources on `master` and in the local Flutter 3.47.9 SDK.
  - BoringSSL `main`, Chromium `main`, mDNSResponder tags 2600.140.3 and 2881.120.11 (plus tree
    listings of 2881.0.25 and 2881.60.4), Apple Libinfo-600, Unbound `master` docs.
  - RFC text files, developer.android.com and developer.apple.com pages, GitHub issue data,
    Mozilla Bugzilla REST API.
  - Live: DoH JSON queries to dns.google and cloudflare-dns.com, `dig` against
    `elliott.ns.cloudflare.com`, HTTP headers of the two captive-portal URLs.
- Nothing was tested on a phone. OEM builds and Mainline module versions can differ from AOSP.

## Verdicts

| Fact | Verdict | Short reason |
|---|---|---|
| C1 Is `.invalid` answered locally? | Corrected | Core answer holds: neither stack answers `.invalid` locally. Apple details are mixed up between the two tags. Android 17 has one more name special case. |
| C1b Limits of a getaddrinfo probe | Corrected | On Android, every resolver failure reaches the app as `EAI_NODATA` (7), not only NXDOMAIN and NODATA. |
| C2 Rewriter behaviour and canaries | Confirmed | Paper quotes, ISP table, Netalyzr method, Chromium detector, Bugzilla entry and the live NXDOMAIN test all match. |
| C2b `example.com` subdomains | Confirmed | Re-run live: NOERROR with NXNAME (TYPE128) when DO is set, NXDOMAIN without DO. |
| C3 `dart:io` root store on Android | Confirmed | Source of 3.13.6, 3.13.7 and `main` matches. Note: all 3.14.x stable releases also use the exists-only check. |
| C3b `dart:io` trust on iOS | Confirmed | SecTrust calls and result handling match. |
| C4 Google and Cloudflare JSON APIs | Confirmed | Re-run live. Cloudflare's own doc example shows trailing dots, but live answers have none. |
| C5 `HandshakeException` text | Confirmed | Constants, texts, error path and line numbers match. The leaf certificate reaches the callback only since Dart 3.13.0. |
| C5b HTTP `Date` for clock skew | Corrected | Chromium does feed an HTTP `Date` header into its clock check (HTTPS variations seed only). |
| C6 Cleartext policy and ATS | Confirmed | Commits, embedder code, docs and issue state all match. |
| C7 Captive portal and TLS | Corrected | Android also decides "portal" from the Capport API, fallback HTTP probes and an HTTPS portal code. Empty or tiny 200 responses count as failed. |
| C7b Routing behind an unsigned portal | Confirmed | Ranking rule, constants and API levels match. Medium confidence: not tested on a device. |
| README location | Confirmed | `../README.md` exists with sections C1-C7 and open questions. It is untracked and not committed. |

## Corrections to apply

### C1.1 The Apple `localhost` code exists only in 2881.120.11

`AnswerNewQuestion()` in `mDNSCore/mDNS.c` of mDNSResponder-2881.120.11 (June 2026) returns a
negative answer for `localhost` when no LocalOnly record answered it. The comment cites RFC 6761
section 6.3. `mDNS_StartQuery_internal()` first rewrites subdomains of `localhost` to
`localhost`.

Neither piece is in mDNSResponder-2600.140.3 (August 2025). No file in that tree mentions RFC
6761. There, `localhost` is answered from LocalOnly A and AAAA records that
`mDNSMacOSX/mDNSMacOSX.c` registers from `/etc/hosts`.

### C1.2 `PRIVATE_DOMAIN_NAME` exists only in 2600.140.3

`PRIVATE_DOMAIN_NAME` (`private.domain.name.invalid`) is defined in `mDNSCore/mDNSEmbeddedAPI.h`
of 2600.140.3. `mDNSShared/uds_daemon.c` uses it to redact names in logs, as claimed. The
constant does not exist anywhere in 2881.120.11.

### C1.3 The 2881.x drops are missing more than `mDNSMacOSX`

The 2881.0.25, 2881.60.4 and 2881.120.11 drops have no `mDNSMacOSX` directory, as claimed. The
2881.120.11 tree also has every `MDNSRESPONDER_SUPPORTS(APPLE, ...)` block removed: it has 0 such
conditionals in total, against 523 in the `mDNSCore` of 2600.140.3 (301 of them in `mDNS.c`). The
Apple build of iOS 26 therefore cannot be reconstructed from public source, not even in
`mDNSCore`. The `.invalid` conclusion for iOS 26
rests on the generic code, on the iOS 18-era 2600.140.3 tree (which includes the Apple code
paths), and on Apple Libinfo-600.

### C1.4 Android 17 has a second name-based special case

On `android-17.0.0_r2`, `DnsProxyListener.cpp` hardcodes `localhost` for the `gethostbyname`
command with `AF_INET` ("Hardcode / fastpath 'localhost' resolution"). This is not on the
`getaddrinfo` path that Dart uses. Public `main` (2025-03-24) does not have it.

`files_getaddrinfo()` also checks per-network custom hosts (`getCustomHosts()`, filled from
`ResolverOptionsParcel.hosts`) after `/system/etc/hosts`. Neither case involves `.invalid`.

### C1b.1 Android apps always see `EAI_NODATA` (7) on failure

The `herrnoToAiErrno()` mapping is correct, but it stays inside netd. In bionic,
`android_getaddrinfo_proxy()` (`libc/dns/net/getaddrinfo.c`) reads netd's failure reply and
discards the error code. Every unsuccessful proxy reply ends in `return EAI_NODATA;`. The
function is identical on bionic `main` and `android-17.0.0_r2`, and `libc/Android.bp` builds
`dns/**/*.c*`.

So through `getaddrinfo()`, and therefore through Dart, all of these look the same: NXDOMAIN,
NODATA, SERVFAIL, REFUSED, a timeout, and no network at all. Each one surfaces as
`EAI_NODATA` = 7, "No address associated with hostname, errno = 7". `EAI_AGAIN` (2) and
`NETD_RESOLV_TIMEOUT` (255) never reach the app on this path.

Consequences for the probe:

- A "passed" verdict needs proof that DNS works in the same run, for example that a known name
  resolves. Otherwise a DNS outage looks like a clean NXDOMAIN.
- To read the real RCODE on Android, call `android.net.DnsResolver.query()` or `rawQuery()`
  (API 29) through a MethodChannel. `DnsResolver.Callback.onAnswer(T answer, int rcode)` (API 29)
  returns the response code.

### C5b.1 Chromium does use an HTTP `Date` header for its clock check

`components/variations/service/variations_service.cc` passes the `Date` header of the variations
seed response to `NetworkTimeTracker::UpdateNetworkTime()`. It skips the header when the seed
came over the plain-HTTP retry: "Ignore the Date header value from HTTP as it cannot be
trusted." `ssl_errors::GetClockState()` reads `NetworkTimeTracker::GetNetworkTime()`. The
signed time query to `http://clients2.google.com/time/1/current` (`kTimeServiceURL`) is a second
source, as claimed.

Correct statement: Chromium trusts a `Date` header only from its own HTTPS seed fetch, never from
plain HTTP. This supports the claim's implication: do not trust the plain-HTTP `Date` from
`generate_204` or `hotspot-detect.html` as proof of the time.

### C7.1 Android NetworkMonitor has more portal sources than the HTTP probe

Checked in NetworkStack `main` (`NetworkMonitor.java`, `CaptivePortalProbeResult.java`).

- Capport API (RFC 8908): when the network advertises it, `evaluateCapportResult()` waits for it
  and returns its result first ("Capport API saying it's a portal is authoritative"). The code
  comment dates this to Android 11 (R).
- Fallback HTTP probes: in the default path, a fallback URL that returns a portal code also ends
  the evaluation as portal.
- HTTPS probe: `isConclusiveResult()` accepts `result.isPortal()` from the HTTPS probe as well.
  The quoted comment continues: "isPortal() is not expected on the HTTPS probe, but treat the
  network as portal would make sense if the probe reports portal."
- In the multi-URL path (`evaluateCapportResult()`), HTTPS results only count as success or
  failure, and portal comes from the HTTP probes or the Capport API.

200 responses are not always "portal":

- 200 with no `Content-Length` and an empty body: `FAILED_CODE`.
- 200 with `Content-Length` of 4 or less: `FAILED_CODE`.
- 200 whose body matches the configurable failure or success regexp: `FAILED_CODE` or
  `SUCCESS_CODE`.
- `isPortalCode()` is `!isSuccessCode(code) && code >= 200 && code <= 399`, with
  `SUCCESS_CODE` = 204, `PORTAL_CODE` = 302, `FAILED_CODE` = 599 and `PARTIAL_CODE` = -1.

The PARTIAL rule is confirmed: all HTTPS probes failed and at least one HTTP probe succeeded.

## Notes on confirmed facts

### C1 confirmed parts

- RFC 6761 section 6.4 item 3 matches word for word.
- Dart `runtime/bin/socket_base_linux.cc` is built for `DART_HOST_OS_LINUX || DART_HOST_OS_ANDROID`.
  Commit 14f7622ef4 (2024-02-09) is "[vm] Remove bin/*_android{.cc,.h} and use Linux
  implementations." It sets `AI_ADDRCONFIG` and retries once with the flag cleared. The same file
  serves Linux too. `socket_base_macos.cc` (`DART_HOST_OS_MACOS`, which `platform/globals.h` also
  defines for iOS) calls `getaddrinfo()` with `ai_flags = 0`.
- bionic: a non-numeric name goes to `android_getaddrinfo_proxy()`. Local resolution runs only if
  the proxy returns `EAI_SYSTEM` (proxy socket unavailable). Names that contain a space, tab, CR,
  LF, `^`, `'` or `"` return `EAI_NODATA` without any query.
- DnsResolver `explore_fqdn()`: `if (!files_getaddrinfo(...)) error = dns_getaddrinfo(...)`.
  `_PATH_HOSTS` is `"/system/etc/hosts"` (bionic `netdb.h`). The AOSP hosts file holds only
  `127.0.0.1 localhost` and `::1 ip6-localhost`.
- `setMdnsFlag()`: `.local` suffix, `is_mdns_supported_network()`, and the experiment flag
  `mdns_resolution`, whose default value in code is 1 (on).
- No non-test DnsResolver code mentions `.invalid`, `.test`, `.onion` or RFC 6761.
- `DetermineUnicastQuerySuppression()` has the same six reasons in both mDNSResponder tags. None is
  name-based.
- Apple Libinfo-600 (`si_getaddrinfo.c`, October 2025) compares only `localhost`, `0.0.0.0`,
  `127.0.0.1`, `::` and `::1`, to skip NAT64 path checks. Nothing handles `.invalid`.
- Unbound: default zones include `onion`, `test` and `invalid`; `local-zone: "invalid." static`.

### C1b confirmed parts

- `getHerrnoFromRcode()`: NXDOMAIN to `HOST_NOT_FOUND`, NOERROR without answers to `NO_DATA`,
  SERVFAIL to `TRY_AGAIN`, others to `NO_RECOVERY` (then `EAI_FAIL`).
- `NETD_RESOLV_TIMEOUT` is 255 (`gethnamaddr.h`); `RCODE_TIMEOUT` is 255 (`stats.h`).
- bionic `netdb.h`: `EAI_AGAIN` 2, `EAI_FAIL` 4, `EAI_NODATA` 7, `EAI_NONAME` 8. The
  `gai_strerror()` text for 7 is "No address associated with hostname". Dart throws
  "Failed host lookup: '$host'".
- `PrivateDnsMode` is `OFF`, `OPPORTUNISTIC`, `STRICT` on both DnsResolver revisions.
- `LinkProperties.isPrivateDnsActive()` and `getPrivateDnsServerName()` carry
  `data-version-added="28"` on developer.android.com. `ConnectivityManager.getLinkProperties(Network)`
  (API 21) "Requires ACCESS_NETWORK_STATE".
- The Private Relay sentence matches Apple's page word for word. The Apple DNS Settings payload
  says: "If not set, the system always applies the DNS settings."

### C2 confirmed parts

- Weaver, Kreibich, Paxson (FOCI 2011): both quotes match. Table 2 lists 9 `www` ISPs (Alice DSL,
  Brazil Telecom, Charter, Comcast, Optimum Online, Time Warner, UPC, Verizon, Virgin Media) and 6
  `all` ISPs (Cox, Deutsche Telekom, Oi, Qwest, Rogers Cablesystems, Telecom Italia). OpenDNS
  rewrote SERVFAIL and created IPv4 addresses for names without one. The Netalyzr sentence
  matches. Small caveat from the same paper: some Charter sessions showed Xerocole for `www`
  names and Paxfire for all others.
- Chromium `intranet_redirect_detector.cc`: three random hosts of 7-15 letters `a`-`z`, `HEAD`
  to `http://<name>/`, "If at least two redirect to the same hostname", start after 7 s, rerun on
  connection change and DNS config change. The `DNSInterceptionChecksEnabled` policy and the
  intranet redirect behaviour pref (`IntranetRedirectorBehavior` in code) can disable it.
- Bugzilla 728670: "Detect DNS hijack redirection, and allow users to block it", NEW, P5, created
  2012-02-19.
- Live test with a fresh 16-hex label: `<hex>.com` and `www.<hex>.com` returned `Status` 3 with the
  `.com` SOA from both Google and Cloudflare.

### C2b confirmed parts

- `example.com` NS: `hera.ns.cloudflare.com.` and `elliott.ns.cloudflare.com.`.
- `dig +norecurse +dnssec @elliott.ns.cloudflare.com <random>.example.com A`: `NOERROR`, flags
  `qr aa`, `NSEC \000.<name> RRSIG NSEC TYPE128`. Without DO, and with `+noedns`: `NXDOMAIN`.
- Google DoH, Cloudflare DoH and the local resolver all returned NOERROR without an Answer.
- RFC 9824 (September 2025): NXNAME is type 128. Section 6 and section 5.1 match the claim.

### C3 confirmed parts and notes

- 3.13.6 loads `/system/etc/security/cacerts`. 3.13.7 loads `/apex/com.android.conscrypt/cacerts`
  when `Directory::Exists()` says so. `main` adds `IsNonEmptyDirectory()` (commit 9707c439c0,
  2026-10-26; the message cites the internal test that loaded zero roots).
- The 3.13.7 CHANGELOG entry says "Released on: 2026-10-22" and links PR #64696. The PR is closed
  on GitHub because Dart lands changes through Gerrit. The local SDK is Flutter 3.47.9 with Dart
  3.13.7.
- Note: stable 3.14.0 to 3.14.3 (3.14.3 released 2026-12-08) also use the exists-only check. None
  has the non-empty check, so the empty-APEX edge case also applies to every 3.14.x release so
  far.
- Note: Dart checks neither the API level nor `system.certs.enabled`. Conscrypt's
  `shouldUseApex()` requires `VMRuntime.getSdkVersion() >= 34`, `system.certs.enabled` not
  `"true"`, and a non-empty directory. `VMRuntime.getSdkVersion()` returns `ro.build.version.sdk`
  (`@implNote`). Whether any Android 10-13 device has an APEX `cacerts` directory was not checked.
- Issues: #50435 (open, 2022-11-10), #48056 (open, 2022-01-04), #64713 (open, 2026-10-23). The
  #64713 quote matches; it continues "so OS policies apply through that path".
- flutter#140737: Android, `<certificates src="user" />`, error
  `CERTIFICATE_VERIFY_FAILED: self signed certificate in certificate chain(handshake.cc:393)`.

### C3b confirmed parts

`security_context_macos.cc` matches step by step. `MacOSTrustEvaluateTask::Evaluate()` treats only
`kSecTrustResultProceed` and `kSecTrustResultUnspecified` as trusted. On `main`, the async
platform verification also covers Windows (`DART_IO_SUPPORTS_ASYNC_TRUST_EVALUATION`). That does
not affect the app.

### C4 confirmed parts

- The Cloudflare sentence matches. The Google `ct` text matches.
- Live: Cloudflare returned HTTP 400 with no `accept` header, with `accept: application/json`,
  and with only `&ct=application/dns-json`. It returned 200 with `accept: application/dns-json`
  on both `cloudflare-dns.com` and `1.1.1.1`. Google returned 200 without a header.
- Content types: Google `application/json; charset=UTF-8`, Cloudflare `application/dns-json`.
- Owner names: Google with a trailing dot, Cloudflare without. CNAME `data` has a trailing dot in
  both. NODATA and NXDOMAIN answers have no `Answer` key. `www.apple.com` gave the CNAME chain
  first and different Akamai addresses from the two services.
- Note: Cloudflare's documentation example shows `"name": "example.com."` with a dot. Strip
  trailing dots either way.

### C5 confirmed parts and notes

- `FetchErrorString()` matches. All eight BoringSSL constants and texts match `x509.h` and
  `x509_txt.cc`.
- `handshake.cc` on BoringSSL `main`: `custom_verify_callback` returning `ssl_verify_invalid` sets
  `X509_V_ERR_APPLICATION_VERIFICATION`; `OPENSSL_PUT_ERROR(SSL, SSL_R_CERTIFICATE_VERIFY_FAILED)`
  is on line 319.
- Error code: `CheckStatusSSL()` passes the `SSL_do_handshake()` return value. It is replaced by
  the packed BoringSSL error only when it is 0. `OSError.noErrorCode` is -1, and `toString()`
  omits ", errno =" for it. This is consistent with -1.
- Note: the leaf certificate reaches `badCertificateCallback` on both platforms only since Dart
  3.13.0 (commit 9eeefc7b38, 2026-06-23, "[vm/io] leaf cert in badCertificateCallback"). Dart
  3.12.x and earlier passed `X509_STORE_CTX_get_current_cert()` on Android (often an intermediate
  or the root) and the root CA on iOS. The local 3.13.7 passes the leaf.
- flutter#91195 has `certificate has expired(handshake.cc:359)`. #127914 has
  `application verification failure(handshake.cc:393)`. #87717 has
  `application verification failure(handshake.cc:359)`. Neither of the last two states the
  platform; the iOS attribution rests on the code.

### C5b confirmed parts

- RFC 9110 section 6.6.1 and RFC 9111 section 5.1 match.
- Live, 18:50:39 UTC: `generate_204` returned `HTTP/1.1 204`, `Content-Length: 0` and a current
  `Date`. `hotspot-detect.html` returned `Cache-Control: max-age=31536000`, `X-Cache: hit-fresh`,
  `Date: Tue, 08 Dec 2026 14:48:20 GMT` and `Age: 187339`; Date + Age equals the real time. With
  `Cache-Control: no-cache` it still returned a cached copy (`Age: 27864`).

### C6 confirmed parts

- NetworkSecurityPolicy says "there's no expectation that the Socket API will honor this flag".
  The security-config page says cleartext is disabled by default from Android 9 (API 28).
- Dart commits: d878cfbf20 (2020-07-28), d968304570 (2021-04-16, reland of the revert, bug
  flutter#72723), f51149eba3 (2022-06-29, addresses flutter#54448). `_EmbedderConfig` holds only
  `_mayExit`.
- Flutter: `FlutterApplicationInfo.domainNetworkPolicy = ""`; `FlutterLoader` passes
  `--domain-network-policy=` and never `--disallow-insecure-connections`;
  `may_insecurely_connect_to_all_domains = !HasOption(kDisallowInsecureConnections)`; iOS
  `FlutterDartProject.mm` sets it to `true` with the quoted comment. `hooks.dart` matches, also
  in the local SDK.
- flutter#106678 closed as not planned on 2026-02-27. The breaking-change page says "Reverted in
  version: 2.2.0 (proposed)".
- Apple's ATS sentence matches word for word.

### C7 confirmed parts

- errno values: Linux and bionic `ETIMEDOUT` 110, `ECONNREFUSED` 111, `ECONNRESET` 104; Darwin 60,
  61, 54.
- BoringSSL `tls_record.cc`: with the null cipher, only the first version byte is checked
  against `SSL3_VERSION_MAJOR` (0x03). `SSL_R_WRONG_VERSION_NUMBER` is on line 127 on `main`, the
  same line as in dart-lang/sdk#64085.
- RFC 6585 section 6.1 and section 7.4 quotes match. RFC 8952 section 1 quote matches.
- EFF (2017): "The captive portal should reject connections on port 443 for hostnames it does
  not recognize."
- Chromium `ssl_error_handler.cc`: `kInterstitialDelayInMilliseconds = 3000` and
  `IsKnownCaptivePortalCertificate()`.
- Plieschnegger (TU Wien, 2018, section 8.4.3 and figure 8.5): 384 networks tested for HTTPS
  before login, in seven countries. 27% raised certificate errors: 54 untrusted chains
  (excluding AKH-Hotspot and attwifi), 48 hostname mismatches, 3 expired certificates, plus 3
  networks that allowed google.com but broke www.microsoft.com. 8% allowed HTTPS, and 65% gave no
  connection that could be told apart from network failure. The abstract has the "every fourth"
  sentence word for word. The tests used Java TLS on Android devices.

### C7b confirmed parts

- `NetworkRanker.java` quote matches. `isPreferredBadWiFi()` returns `false` for a captive-portal
  Wi-Fi unless it was validated before.
- developer.android.com: `NET_CAPABILITY_VALIDATED` = 16 and `NET_CAPABILITY_CAPTIVE_PORTAL` = 17,
  both added in API 23. `bindProcessToNetwork()` added in API 23.
  `getNetworkCapabilities(Network)` (API 21) requires `ACCESS_NETWORK_STATE`.
- `NET_CAPABILITY_PARTIAL_CONNECTIVITY` = 24 is `@SystemApi` and `@hide`.

## Primary sources

- AOSP: `platform/packages/modules/DnsResolver` (`main` 4d70e9efa5, `android-17.0.0_r2`),
  `platform/bionic` (`libc/dns/net/getaddrinfo.c`, `libc/include/netdb.h`, `libc/Android.bp`),
  `platform/system/core/rootdir/etc/hosts`, `platform/packages/modules/Connectivity`
  (`NetworkRanker.java`, `NetworkCapabilities.java`, `LinkProperties.java`),
  `platform/packages/modules/NetworkStack` (`NetworkMonitor.java`,
  `CaptivePortalProbeResult.java`, `res/values/config.xml`), `platform/external/conscrypt`
  (`TrustedCertificateStore.java`), `platform/libcore` (`VMRuntime.java`).
- Dart SDK: https://github.com/dart-lang/sdk (files under `runtime/bin/` and `sdk/lib/io/`,
  `CHANGELOG.md`, commits 14f7622ef4, 9707c439c0, 9eeefc7b38, d878cfbf20, d968304570,
  f51149eba3; issues #48056, #50435, #64085, #64696, #64713).
- Flutter: https://github.com/flutter/flutter (`engine/src/flutter/lib/ui/hooks.dart`,
  `FlutterDartProject.mm`, `FlutterApplicationInfo.java`, `FlutterLoader.java`,
  `shell/common/switches.cc`; issues #87717, #91195, #106678, #127914, #140737).
- BoringSSL: https://boringssl.googlesource.com/boringssl (`ssl/handshake.cc`,
  `ssl/tls_record.cc`, `crypto/x509/x509_txt.cc`, `include/openssl/x509.h`).
- Chromium: https://chromium.googlesource.com/chromium/src (`intranet_redirect_detector.cc`,
  `network_time_tracker.cc`, `variations_service.cc`, `error_classification.cc`,
  `ssl_error_handler.cc`).
- Apple: https://github.com/apple-oss-distributions/mDNSResponder (tags above),
  https://github.com/apple-oss-distributions/Libinfo (Libinfo-600),
  https://developer.apple.com/documentation/security/preventing-insecure-network-connections,
  https://developer.apple.com/support/prepare-your-network-for-icloud-private-relay/,
  https://developer.apple.com/documentation/devicemanagement/dnssettings.
- Android docs: https://developer.android.com/reference/android/net/LinkProperties,
  https://developer.android.com/reference/android/net/ConnectivityManager,
  https://developer.android.com/reference/android/net/NetworkCapabilities,
  https://developer.android.com/reference/android/net/DnsResolver,
  https://developer.android.com/reference/android/security/NetworkSecurityPolicy,
  https://developer.android.com/privacy-and-security/security-config.
- RFCs 6585, 6761, 8952, 9110, 9111, 9824 (https://www.rfc-editor.org/).
- Others: https://www.usenix.org/legacy/event/foci11/tech/final_files/Weaver.pdf,
  https://bugzilla.mozilla.org/show_bug.cgi?id=728670,
  https://github.com/NLnetLabs/unbound/blob/master/doc/unbound.conf.5.in,
  https://developers.google.com/speed/public-dns/docs/doh/json,
  https://developers.cloudflare.com/1.1.1.1/encryption/dns-over-https/make-api-requests/dns-json/,
  https://docs.flutter.dev/release/breaking-changes/network-policy-ios-android,
  https://www.eff.org/deeplinks/2017/08/how-captive-portals-interfere-wireless-security-and-privacy,
  https://repositum.tuwien.at/handle/20.500.12708/7945.
