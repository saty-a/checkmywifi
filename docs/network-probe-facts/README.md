# Network probes from dart:io: verified measurement facts (C1-C7)

Research notes for the probes that decide whether the Wi-Fi network the user is on right now is
safe: the NXDOMAIN-hijack check, the TLS-interception check, the DNS cross-check over DoH, the
captive-portal probe and the device-clock check. All probes run from Dart (`dart:io`) on Android
and iOS.

Verified on 2026-12-10 against:

- Android: AOSP `packages/modules/DnsResolver` (public `main`, last updated 2025-03-24, and tag
  `android-17.0.0_r2`, August 2026), bionic `libc/dns/net/getaddrinfo.c`, `system/core`
  `rootdir/etc/hosts`, `packages/modules/NetworkStack` (`NetworkMonitor`,
  `CaptivePortalProbeResult`, `NetworkStackUtils`), `packages/modules/Connectivity`
  (`NetworkCapabilities`, `NetworkRanker`, `LinkProperties`), `external/conscrypt`
  (`TrustedCertificateStore`), `frameworks/base` (`NetworkSecurityPolicy`), and
  developer.android.com.
- Apple: mDNSResponder open source (tags `mDNSResponder-2600.140.3`, August 2025, the last drop
  that still contains the `mDNSMacOSX` platform layer, and `mDNSResponder-2881.120.11`, June 2026),
  developer.apple.com.
- Dart SDK source (`main`, plus tags `3.13.6` and `3.13.7`) and BoringSSL `main`.
- Flutter engine source (`flutter/flutter` `master`).
- Chromium source (`IntranetRedirectDetector`, `SSLErrorHandler`, `NetworkTimeTracker`).
- RFC 6761, 6585, 8952, 9110, 9111, 9824. Unbound `unbound.conf(5)`.
- Weaver, Kreibich, Paxson, "Redirecting DNS for Ads and Profit", USENIX FOCI 2011 (Netalyzr).
- Plieschnegger, "Public Wi-Fi Hotspots in the Wild", diploma thesis, TU Wien, 2018, and the EFF
  article "How Captive Portals Interfere With Wireless Security and Privacy" (2017).
- dart-lang/sdk and flutter/flutter issues and commits cited inline.
- Live tests from a desktop on 2026-12-10 (DoH JSON APIs, `dig`, HTTP headers of the probe URLs).

The local Flutter SDK is 3.47.9 (stable, 2026-10-29) with Dart 3.13.7. The project's
`pubspec.lock` requires Dart >= 3.11.0 and Flutter >= 3.38.4.

Nothing here was tested on a phone. Items marked "medium" or "low" confidence need a device check.

## Bottom line

- `.invalid` names are not answered locally by Android or by Apple's resolver. The query reaches
  the network's DNS server. It is still a weak canary, because rewriters usually match `www.` names
  under real TLDs (C1, C2).
- Use `www.<random>.com` as the main NXDOMAIN canary and `<random>.com` as the second one. Never use
  random subdomains of `example.com`: since the zone moved to Cloudflare, DNSSEC-aware resolvers
  return NOERROR with no answer (NODATA), not NXDOMAIN (C2).
- On Android, `dart:io` trusts only the system CA store. It ignores user-installed CAs, user-disabled
  CAs and `network_security_config.xml`. Dart 3.13.7 (the local SDK) is the first release that reads
  the updatable Android 14+ store at `/apex/com.android.conscrypt/cacerts` (C3).
- Google and Cloudflare DoH JSON use the same schema. Cloudflare returns HTTP 400 unless the request
  carries `accept: application/dns-json`. Owner names differ by a trailing dot (C4).
- On iOS every certificate failure, including a wrong device clock, produces the same message
  ("application verification failure"). Decide clock problems from the certificate dates in
  `badCertificateCallback`, not from the message text. The `Date` header of
  `captive.apple.com` is served from a CDN cache and was up to about 4.9 days old (C5).
- Neither Android's cleartext policy nor iOS App Transport Security applies to `dart:io` on current
  Flutter. Plain-HTTP probes work without manifest or Info.plist exceptions (C6).
- Behind a captive portal that is not signed in, HTTPS fails in many ways (timeout, refused, reset,
  certificate error, `WRONG_VERSION_NUMBER`). Treat any TLS failure there as "portal not signed in"
  (unavailable, network cause), never as "interception". On Android the probes may not even use the
  Wi-Fi network while the portal is unsigned, because a validated cellular network wins the default
  route (C7).

## C1. Do Android and Apple resolvers answer `.invalid` locally?

**Answer: no, on both platforms.** RFC 6761 section 6.4 says name resolution libraries "SHOULD
recognize 'invalid' names as special and SHOULD always return immediate negative responses" and
"SHOULD NOT send queries for 'invalid' names to their configured caching DNS server(s)". Neither
Android's DnsResolver nor Apple's mDNSResponder implements this. A lookup of `<label>.invalid` is
sent to the configured DNS server like any other name. So the premise "the probe can never see a
hijacking resolver" is false at the device level.

Lookup path from Dart:

- `InternetAddress.lookup` calls `getaddrinfo()` on both platforms:
  `runtime/bin/socket_base_linux.cc` (used for Android since Dart commit `14f7622ef4`, 2024-02-09)
  and `runtime/bin/socket_base_macos.cc`. On Android, Dart sets `AI_ADDRCONFIG`, and on failure it
  retries once without `AI_ADDRCONFIG`. A failed canary lookup therefore costs two resolver calls.
- bionic `getaddrinfo()` sends every non-numeric host name to netd through
  `android_getaddrinfo_proxy()`.

Android DnsResolver (checked on `main` and on tag `android-17.0.0_r2`):

- `explore_fqdn()` calls `files_getaddrinfo()` (the hosts file and a per-network custom table), then
  `dns_getaddrinfo()`. The AOSP `/system/etc/hosts` contains only `127.0.0.1 localhost` and
  `::1 ip6-localhost`.
- The only name-based special case is mDNS: `setMdnsFlag()` in `gethnamaddr.cpp` sends names that
  end in `.local` over multicast DNS when `is_mdns_supported_network(netid)` is true and the
  experiment flag `mdns_resolution` is on.
- No code mentions `.invalid`, `.test`, `.onion` or RFC 6761.
- `herrnoToAiErrno()` maps both `HOST_NOT_FOUND` (NXDOMAIN) and `NO_DATA` to `EAI_NODATA` (7).
  `TRY_AGAIN` maps to `EAI_AGAIN` (2) and a timeout to `NETD_RESOLV_TIMEOUT` (255). The app cannot
  tell NXDOMAIN from NODATA through `getaddrinfo()` on Android. Dart reports it as
  `SocketException: Failed host lookup ... (OS Error: No address associated with hostname, errno = 7)`.

Apple mDNSResponder:

- `AnswerNewQuestion()` in `mDNSCore/mDNS.c` returns a local negative answer for `localhost`, with
  the comment "we never send a localhost query to DNS resolvers" and a link to RFC 6761 section 6.3.
  Subdomains of `localhost` are rewritten to `localhost` first.
- `DetermineUnicastQuerySuppression()` suppresses unicast queries only for: blocked by policy, no
  DNS server, `kDNSServiceFlagsDenyCellular`, `kDNSServiceFlagsDenyExpensive`,
  `kDNSServiceFlagsDenyConstrained`, or unusable A/AAAA records. Nothing is name-based.
- The only `.invalid` constant, `PRIVATE_DOMAIN_NAME` (`private.domain.name.invalid`), is used to
  redact names in logs.
- Limit: the `mDNSMacOSX` platform directory is absent from the 2881.x drops (2025-2026). The
  iOS 26-era platform layer could not be read. On-device testing would close this gap.

On the network side, Unbound's default local zones include `invalid` (`local-zone: "invalid."
static`), so routers and hotspots that run Unbound answer `.invalid` themselves with NXDOMAIN.

What this means for the app:

- A `.invalid` query does reach the network resolver, but it is a weak hijack canary. Rewriters
  usually match only names that look like mistyped web addresses (see C2). A www-only rule never
  matches `<label>.invalid`. Use `.invalid` as an extra control, not as the main canary.
- The probe measures whichever resolver the system uses. With Android Private DNS in strict mode,
  or with iCloud Private Relay or an encrypted-DNS profile on iOS, that is not the Wi-Fi's resolver.
  `LinkProperties.isPrivateDnsActive()` and `getPrivateDnsServerName()` (API 28,
  `ACCESS_NETWORK_STATE`) show the Android state. Apple says Private Relay "protects users' web
  browsing in Safari, DNS resolution queries, and insecure http app traffic". In those cases report
  the check as unavailable rather than passed.
- Count a hijack only when a canary resolves to an address. "Did not resolve" cannot be split into
  NXDOMAIN and NODATA on Android.

Confidence: high for Android. Medium-high for Apple (open-source core checked, platform layer not
published).

## C2. How do NXDOMAIN rewriters behave, and which canary is sound?

Rewriter behaviour (Weaver, Kreibich, Paxson, FOCI 2011, from Netalyzr data):

- The rewriter turns a name error into an A record that points to a redirection web server.
- "The rule-set's coverage varies, and may trigger on all name errors, only on those for names
  beginning with a www subdomain, or exclude name errors only affecting the given subdomain."
- "The rewriting rule in practice either matches all name errors or only those whose names begin
  in www."
- Of the 15 most common rewriting ISPs in the data set, 9 rewrote only `www` names (Alice DSL,
  Brazil Telecom, Charter, Comcast, Optimum Online, Time Warner, UPC, Verizon, Virgin Media) and 6
  rewrote all names (Cox, Deutsche Telekom, Oi, Qwest, Rogers, Telecom Italia).
- OpenDNS (2011) also rewrote SERVFAIL and synthesized an IPv4 address for valid names that had no
  A record.
- These figures are from 2011. Current prevalence was not found in a primary source.

Canaries used by established tools:

- Netalyzr: "first uses the system's DNS library to check if a name of the form www.nonce.com is
  wildcarded. If so, it explores variations to determine the policy for non-Web names (nonce.com),
  alternative TLDs (nonce.org), common typos (www.yahoo.cmo), subdomains (nonce.example.com), and
  DNS server failures."
- Chromium `IntranetRedirectDetector`: three random single-label host names of 7-15 lowercase
  letters (a-z), each fetched with HTTP `HEAD http://<name>/`. If at least two end on the same
  domain or host, Chromium assumes the ISP hijacks NXDOMAIN. It runs at startup and when the IP
  address changes, and enterprise policy can turn it off.
- Mozilla: no built-in check. Bugzilla 728670 "Detect DNS hijack redirection, and allow users to
  block it" is NEW at priority P5 (opened 2012-02-19).

Is a random 16-hex-character label under `.com` sound?

- As a nonexistent name, yes. Live test: `<16 hex>.com` and `www.<16 hex>.com` both returned
  `Status: 3` (NXDOMAIN) with the `.com` SOA from both Google and Cloudflare. The chance of hitting a
  registered name is negligible.
- As the only canary, no. A www-only rewriter (9 of the 15 ISPs above) never fires on
  `<hex>.com`. Use `www.<random>.com` first, as Netalyzr does, then `<random>.com`. Use a fresh
  random label on every run, because resolvers cache negative answers.

Do random subdomains of `example.com` return NXDOMAIN? **No longer reliably.**

- `example.com` is now served by Cloudflare (`elliott.ns.cloudflare.com`, `hera.ns.cloudflare.com`).
  It uses RFC 9824 Compact Denial of Existence. With the DO bit set, the authoritative server
  answers NOERROR with an NSEC record whose type map is `RRSIG NSEC TYPE128` (TYPE128 is the NXNAME
  pseudo-type). Without the DO bit it answers NXDOMAIN.
- DNSSEC-aware recursive resolvers set the DO bit upstream. On 2026-12-10, Google, Cloudflare and the
  test machine's own ISP resolver all returned `Status: 0` with no `Answer` for
  `<random>.example.com`. Older non-DNSSEC resolvers may still return NXDOMAIN.
- There is no wildcard: no address is returned. But a rewriter that keys on RCODE 3 never sees an
  NXDOMAIN here, so an `example.com` canary would report "clean" on a hijacking network.

What this means for the app: query `www.<random>.com` and `<random>.com` (16 hex characters is fine)
through `InternetAddress.lookup`. Report "hijack" only when a canary resolves to a routable address.
Report "passed" only when every canary fails to resolve. Never use `example.com` subdomains.

Confidence: high for the tool behaviour and the live results. Medium for how common rewriting is
today.

## C3. Which root store does `dart:io` use on Android?

| Dart version | Root store loaded on Android |
| --- | --- |
| up to 3.13.6 | `/system/etc/security/cacerts` only |
| 3.13.7 (released 2026-10-22, in Flutter 3.47.9) | `/apex/com.android.conscrypt/cacerts` if the directory exists, else `/system/etc/security/cacerts` |
| `main` after commit `9707c439c0` (2026-10-26), not yet in a stable release | the APEX directory only if it exists and is non-empty, else the system directory |

- Code: `SSLCertContext::TrustBuiltinRoots()` in `runtime/bin/security_context_linux.cc`. The change
  came from dart-lang/sdk PR #64696 "[dart:io] Use Conscrypt APEX root store on Android 14+" and is
  listed in the 3.13.7 CHANGELOG. The non-empty check followed because an empty APEX directory made
  an internal test load zero roots.
- The Android platform stack (Conscrypt `TrustedCertificateStore`) uses the APEX directory only when
  the device runs API 34 or higher (`VMRuntime.getSdkVersion()`, which returns
  `ro.build.version.sdk`), the system property `system.certs.enabled` is not `true`, and the
  directory exists and is non-empty. Otherwise it uses `/system/etc/security/cacerts`. Dart up to
  3.13.6 therefore trusted a different root set than Java/OkHttp in the same app on Android 14+.
  Dart 3.13.7 still differs in two edge cases: it skips the non-empty check and ignores
  `system.certs.enabled`.
- User-installed CAs are not trusted. Dart reads neither the user store (`cacerts-added`) nor the
  list of system CAs the user disabled (`cacerts-removed`). Open issues: dart-lang/sdk#50435
  "HttpClient should honor user-installed certificates on Android", dart-lang/sdk#48056 "Disabled CA
  certificates on android are trusted by Dart", and dart-lang/sdk#64713 "OS certificate blocklist
  updates are not honored on Android and Windows".
- `network_security_config.xml` has no effect on `dart:io`: trust anchors, pins, cleartext and
  certificate transparency are all ignored. Dart verifies with BoringSSL and its own X509 store. In
  flutter/flutter#140737, a config with `<certificates src="user"/>` still failed with
  `CERTIFICATE_VERIFY_FAILED: self signed certificate in certificate chain`.
- On iOS, Dart hands chain verification to Apple's `SecTrust`, so the system trust settings apply,
  including user-installed roots that the user marked as trusted.

Can a missing root store make every handshake fail? Unlikely. On Android 14+,
`/system/etc/security/cacerts` remains the fallback (Conscrypt keeps it), and Dart up to 3.13.6
used only that directory. No report of a device without either store was found. The real risks are
narrower:

- stale roots: Dart up to 3.13.6 never saw roots added or removed through Google Play system
  updates;
- Dart 3.13.7 on a device where the APEX directory exists but is empty (zero roots, every handshake
  fails with "unable to get local issuer certificate"); only seen in a test environment so far.

What this means for the app: a single certificate failure on Android is not proof of interception.
It can also come from a corporate or antivirus root that the user installed on purpose, or from a
stale store. Before calling it interception, require the failure on more than one well-known host,
and check the clock (C5) and the portal state (C7).

Confidence: high.

## C4. Google and Cloudflare DoH JSON APIs

Same schema. Cloudflare's documentation says "Cloudflare has chosen to follow the same schema as
Google's DNS over HTTPS resolver."

- Fields in both: `Status` (integer RCODE: 0 NOERROR, 2 SERVFAIL, 3 NXDOMAIN), `TC`, `RD`, `RA`, `AD`,
  `CD` (booleans), `Question` (`name`, `type`), `Answer` (`name`, `type`, `TTL`, `data`), and
  `Authority` (the SOA on negative answers). Google adds `Comment` and, when used,
  `edns_client_subnet`.
- `type`: both accept a mnemonic (`A`, case-insensitive) or a number (`1`). The default is A.
- Required headers: Cloudflare (`https://cloudflare-dns.com/dns-query`, also
  `https://1.1.1.1/dns-query`) needs `accept: application/dns-json`. Without it, or with
  `accept: application/json`, it returned HTTP 400. Adding `ct=application/dns-json` to the URL did
  not help (still 400). Google (`https://dns.google/resolve`) needs no header. Its `ct` parameter
  selects the format (`application/x-javascript` for JSON, `application/dns-message` for binary).

Differences seen in live responses:

- Google owner names end with a dot (`example.com.`). Cloudflare owner names do not (`example.com`).
  CNAME targets in `data` end with a dot in both.
- Response `Content-Type`: Google `application/json; charset=UTF-8`, Cloudflare
  `application/dns-json`.
- On NXDOMAIN and NODATA the `Answer` key is absent, not an empty list.
- `Answer` contains the whole CNAME chain (type 5) before the address records (type 1).
- The same CDN name (`www.apple.com`) resolved to different Akamai addresses through Google and
  Cloudflare in the same minute.

What this means for the app: one parser can serve both. Send the `accept` header to both (Google
ignores it). Strip trailing dots, treat a missing `Answer` as empty, and keep only records with
`type == 1`. Do not flag DNS spoofing just because the system resolver and DoH return different
addresses for a CDN-hosted name. Compare names with stable answers, or compare the owning network
instead of exact addresses.

Confidence: high.

## C5. TLS errors from a wrong device clock, and the HTTP `Date` header

Exception text (Dart builds the message in `SecureSocketUtils::FetchErrorString()`: each BoringSSL
error, then for `CERTIFICATE_VERIFY_FAILED` the X509 verify reason, then `(file:line)`):

Android (BoringSSL's own chain verification):

```
HandshakeException: Handshake error in client (OS Error:
	CERTIFICATE_VERIFY_FAILED: certificate has expired(handshake.cc:359))
```

| BoringSSL constant | Value | Reason text |
| --- | --- | --- |
| `X509_V_ERR_CERT_NOT_YET_VALID` | 9 | `certificate is not yet valid` |
| `X509_V_ERR_CERT_HAS_EXPIRED` | 10 | `certificate has expired` |
| `X509_V_ERR_DEPTH_ZERO_SELF_SIGNED_CERT` | 18 | `self signed certificate` |
| `X509_V_ERR_SELF_SIGNED_CERT_IN_CHAIN` | 19 | `self signed certificate in certificate chain` |
| `X509_V_ERR_UNABLE_TO_GET_ISSUER_CERT_LOCALLY` | 20 | `unable to get local issuer certificate` |
| `X509_V_ERR_UNABLE_TO_VERIFY_LEAF_SIGNATURE` | 21 | `unable to verify the first certificate` |
| `X509_V_ERR_APPLICATION_VERIFICATION` | 50 | `application verification failure` |
| `X509_V_ERR_HOSTNAME_MISMATCH` | 62 | `Hostname mismatch` |

The expired example above is real (flutter/flutter#91195, Android 7.0 and lower after the DST Root
CA X3 expiry). The line number depends on the BoringSSL revision (359 and 393 appear in Flutter
issues; BoringSSL `main` raises the error at `handshake.cc:319`). Match on the reason text, never on
the line number.

iOS: Dart runs `SecTrust` in a custom verify callback (`security_context_macos.cc`) that returns
only "trusted" or "not trusted". BoringSSL then records `X509_V_ERR_APPLICATION_VERIFICATION`, so
every failure reads the same, whatever the cause (clock, unknown CA, wrong host):

```
HandshakeException: Handshake error in client (OS Error: CERTIFICATE_VERIFY_FAILED: application verification failure(handshake.cc:393))
```

(seen in flutter/flutter#127914 and #87717).

`OSError.errorCode` is normally -1 for handshake failures, because Dart passes the
`SSL_do_handshake()` status, not the BoringSSL error code. The messages above carry no `errno =`
part, which is consistent with that (medium confidence).

Reliable clock check: `HttpClient.badCertificateCallback` receives the leaf `X509Certificate` on both
platforms (Android from the BoringSSL verify callback, iOS after `SecTrust` rejects the chain). It
exposes `startValidity` and `endValidity`. If `DateTime.now()` is before `startValidity` or after
`endValidity` for a host whose certificate is valid when checked from a correct clock, the device
clock is the likely cause. Return `false` so the connection still fails.

HTTP `Date` header (RFC 9110 section 6.6.1: the time the message was originated, one-second
resolution):

- `http://connectivitycheck.gstatic.com/generate_204` returned `HTTP/1.1 204` with a fresh `Date`,
  within one second of the local UTC clock, and no cache headers. Usable as a coarse time source
  when the response really is a 204 with an empty body.
- `http://captive.apple.com/hotspot-detect.html` is served from Apple's CDN cache with
  `Cache-Control: max-age=31536000`, `X-Cache: hit-fresh` and an `Age` header. Its `Date` is the
  time the origin generated the cached copy. Observed at 2026-12-10 18:08 UTC: `Date: Sat, 05 Dec
  2026 21:24:10 GMT` with `Age: 420241`, so `Date` alone was about 4.9 days old. A request with
  `Cache-Control: no-cache` got the same cached copy. `Date` plus `Age` matched real time within 1-2
  seconds, but `Age` is only the cache's estimate (RFC 9111 section 5.1).
- Both URLs are plain HTTP. A captive portal or any on-path device can answer instead of the origin
  and set any `Date`.
- Chromium does not use `Date` for its clock warning. It uses a signed time service at
  `http://clients2.google.com/time/1/current` (`NetworkTimeTracker`). That endpoint is
  undocumented.

What this means for the app: estimate skew only from the gstatic 204 (or `Date + Age` from Apple),
only when the status and body match the expected success, and only flag skew above several
minutes. A clock problem turns a TLS failure into "unavailable (device clock)", not "intercepted".

Confidence: high for the messages and the observed headers. Medium for the `errorCode` value.

## C6. Do Android's cleartext policy and iOS ATS apply to `dart:io`?

**No, on both platforms, on current Flutter.**

Android:

- From API 28 (Android 9), `cleartextTrafficPermitted` defaults to `false` for apps that target
  API 28 or higher. Platform components enforce it. The `NetworkSecurityPolicy` reference says:
  "there's no expectation that the `java.net.Socket` API will honor this flag because it cannot
  determine whether its traffic is in cleartext." `dart:io` uses its own native sockets.
- Dart once had an embedder hook for this: per-domain policy, commit `d878cfbf20` (2020-07-28).
  It was reverted in `d968304570` (2021-04-16) because it broke valid local-network HTTP
  (flutter/flutter#72723). The mechanism was removed in `f51149eba3` (2022-06-29). Today
  `_EmbedderConfig` in `sdk/lib/io/embedder_config.dart` only holds `_mayExit`.
- The Flutter Android embedder hardcodes `FlutterApplicationInfo.domainNetworkPolicy = ""`.
  flutter/flutter#106678 ("Flutter doesn't respect Android's `android:usesCleartextTraffic="false"`
  settings") was closed as not planned on 2026-02-27.
- Flutter's breaking-change page "network-policy-ios-android" lists: landed 1.23, stable 2.0.0,
  reverted 2.2.0.
- The only remaining block is Flutter's own hook `_getHttpConnectionHookClosure` in
  `lib/ui/hooks.dart`. It throws for non-https URLs only when the engine runs with
  `--disallow-insecure-connections` or the zone value `#flutter.io.allow_http` is `false`.
  Loopback hosts are always allowed. Neither is set by default.

iOS:

- Apple, "Preventing Insecure Network Connections": "ATS doesn't apply to calls your app makes to
  lower-level networking interfaces like the Network framework or CFNetwork." ATS covers the URL
  Loading System (`URLSession`). `dart:io` uses BSD sockets, which are lower still.
- The iOS embedder (`FlutterDartProject.mm`) sets `may_insecurely_connect_to_all_domains = true`
  and `domain_network_policy = ""`, with the comment "Disabled in
  https://github.com/flutter/flutter/issues/72723. Re-enable in
  https://github.com/flutter/flutter/issues/54448."

What this means for the app: the plain-HTTP captive-portal probes work through `dart:io` without
`network_security_config.xml` or `NSAppTransportSecurity` exceptions. If the app ever moves to
`cronet_http` or `cupertino_http`, the platform rules apply again and exceptions for
`connectivitycheck.gstatic.com` and `captive.apple.com` become necessary.

Confidence: high.

## C7. What does HTTPS see behind a captive portal that is not signed in?

It depends on the portal. All of these happen:

| Portal behaviour | What `dart:io` reports |
| --- | --- |
| Drops port 443 | `SocketException` with `ETIMEDOUT` (110 on Android, 60 on iOS), or the `HttpClient.connectionTimeout` you set |
| Rejects port 443 with a TCP reset | `ECONNREFUSED` (111 Android, 61 iOS) or `ECONNRESET` (104 Android, 54 iOS) |
| Sends 443 to its own web server (often after forging DNS) | `CERTIFICATE_VERIFY_FAILED`. On Android the reason names the cause, for example `Hostname mismatch`, `unable to get local issuer certificate` or `self signed certificate`. On iOS it is always `application verification failure`. |
| Answers the TLS ClientHello with plain HTTP | `WRONG_VERSION_NUMBER` (BoringSSL `tls_record.cc`: the record version's first byte is not 0x03) |

Sources:

- RFC 6585 section 6.1: unknown clients "have all traffic blocked, except for that on TCP port 80".
  Section 7.4: portals that use status 511 on a TLS connection "(commonly, port 443) will generate a
  certificate error on the client."
- RFC 8952 section 1: "Current captive portal solutions typically implement some variations of
  forging DNS or HTTP responses. Some attempt man-in-the-middle (MITM) proxy of HTTPS in order to
  forge responses."
- EFF, "How Captive Portals Interfere With Wireless Security and Privacy" (2017): portals cause
  certificate warnings. The EFF asks networks to refuse port 443 connections instead.
- Android `NetworkMonitor` decides "portal" only from the HTTP probe
  (`http://connectivitycheck.gstatic.com/generate_204`). 204 means success, and any other code from
  200 to 399 means portal (`CaptivePortalProbeResult.isPortalCode`). If the HTTPS probe
  (`https://www.google.com/generate_204`) fails while HTTP succeeds, the result is "partial
  connectivity". The source comment says "isPortal() is not expected on the HTTPS probe".
- Chromium `SSLErrorHandler` holds a certificate error for up to 3000 ms while it checks for a
  captive portal. If it finds one, it shows the captive-portal page instead of the certificate
  error. It also keeps a list of known captive-portal certificates.
- Field study: S. Plieschnegger, "Public Wi-Fi Hotspots in the Wild", diploma thesis, TU Wien,
  2018. Of 384 captive-portal networks in seven countries, tested before login: "every fourth
  captive-portal-protected Wi-Fi network tampered with HTTPS connections before a successful
  authentication and thereby triggered certificate errors" (27%: 54 untrusted chains, 48 host name
  mismatches, 3 expired portal certificates, among others). 8% let HTTPS through to some
  allow-listed sites. For the remaining 65% no connection was established, and the author could not
  separate portal blocking from other network failures. No newer primary data was found.

Android routing: while the portal is not signed in, the Wi-Fi network is not validated.
`NetworkRanker` keeps a validated network as default ("If any network is validated (or should be
accepted even if it's not validated), then don't choose one that isn't"). A captive Wi-Fi that never
validated is not a "preferred bad WiFi". So with mobile data on, the default network is cellular,
and `dart:io` sockets (which follow the process default network) do not touch the Wi-Fi at all. Only
a native `ConnectivityManager.bindProcessToNetwork()` (API 23) to the Wi-Fi `Network` changes that.
`NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL` (17) and `NET_CAPABILITY_VALIDATED` (16), both
API 23, need only `ACCESS_NETWORK_STATE`.

What this means for the app:

- Run the portal check first: the gstatic 204 probe, the Apple probe (body must be the "Success"
  page), and on Android the network capabilities.
- If a portal is detected, or the network is not validated, report every TLS failure as "portal not
  signed in" (unavailable, network cause). Never report "interception" in that state.
- Report interception only when the network is validated, the clock is plausible (C5), and
  certificate verification fails on more than one well-known host.

Confidence: high for the mechanisms and the Android logic. Medium for how often each portal
behaviour occurs.

## Open questions

- Apple's platform layer of mDNSResponder (`mDNSMacOSX`) is not in the 2881.x source drops. Test a
  `.invalid` lookup on an iOS 26 device behind a resolver you control.
- Which iOS `getaddrinfo` codes appear for NXDOMAIN and for NODATA (`EAI_NONAME` 8 and `EAI_NODATA`
  7 exist in the Darwin headers). Not verified.
- Whether `dart:io` lookups go through iCloud Private Relay's DNS on iOS, and whether Private Relay
  covers plain HTTP sent over BSD sockets.
- How common NXDOMAIN rewriting is today, and whether current rewriters skip hex-looking labels or
  undelegated TLDs. The best primary data found is from 2011.
- Whether iOS keeps routing over an unsigned captive Wi-Fi or moves traffic to cellular.
- Whether `OSError.errorCode` is always -1 for `HandshakeException`.
- Whether real Android 14+ devices can have an empty `/apex/com.android.conscrypt/cacerts`, which
  would make Dart 3.13.7 load zero roots.
