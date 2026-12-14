import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../domain/entities/security_check.dart';
import '../models/security_check_model.dart';

/// Captive-portal probes. Both MUST be plain http:// — a portal cannot MITM
/// https without raising a certificate error, so an https probe hides it.
const _kPortalUrlAndroid = 'http://connectivitycheck.gstatic.com/generate_204';
const _kPortalUrlIos = 'http://captive.apple.com/hotspot-detect.html';
const _kPortalExpectedBodyIos = 'Success';

/// The only responses whose `Date` header may stand in for real time.
/// Google's generate_204 endpoints answer every request themselves, with no
/// cache in front, so their `Date` was within a second of real time when
/// checked. captive.apple.com is left out on purpose: it is served from a CDN
/// cache, and its `Date` was seen almost five days old.
const _kTrustedDateHosts = <String>{
  'connectivitycheck.gstatic.com',
  'clients3.google.com',
};
const _kTrustedDatePath = '/generate_204';

/// Hosts whose certificates are inspected, in parallel. Two operators on two
/// certificate authorities: a proxy that intercepts only popular domains is
/// caught by the second, one that intercepts everything by both.
const _kTlsHosts = <String>['example.com', 'www.google.com'];
const _kTlsPort = 443;

/// Sites asked over plain HTTP by the downgrade check. Each answers
/// `http://<host>/` with nothing but a redirect to `https://<host>/`, which
/// is what the HSTS preload list requires of a listed site that listens on
/// port 80. Both answers were confirmed on 14 Dec 2026 (301, same host).
///
/// Two, so one site's outage or one blocked site is not read as a finding.
const _kDowngradeHosts = <String>['github.com', 'pypi.org'];

/// One host's whole budget: name lookup, TCP connect and TLS handshake
/// together. `SecureSocket.connect`'s timeout ends with the TCP connect, so a
/// server that accepts the connection and never answers the handshake would
/// otherwise hold the probe open until the operating system gave up.
const _kTlsBudgetMs = 6000;

/// A real name whose answer is known in advance. Cloudflare publishes these
/// four addresses for one.one.one.one and they are the service itself, so an
/// answer outside them is not CDN variance: the resolver is answering with
/// somewhere else.
const _kDnsPinnedHost = 'one.one.one.one';
const _kDnsPinnedAddresses = <String>[
  '1.1.1.1',
  '1.0.0.1',
  '2606:4700:4700::1111',
  '2606:4700:4700::1001',
];

/// getaddrinfo's "this name has no address" results: the only lookup failures
/// that say something about the name instead of about the resolver. Android
/// (bionic) and iOS (Darwin) number them EAI_NODATA 7 and EAI_NONAME 8; Linux
/// glibc numbers them EAI_NONAME -2 and EAI_NODATA -5, and the two numberings
/// do not collide. Android reports both NXDOMAIN and "no record of this type"
/// as 7, and a device with no working resolver can report these codes too,
/// which is why a canary's silence only counts next to a real name that did
/// resolve.
const _kNameNotFoundCodes = <int>{7, 8, -2, -5};

/// Length of the random label in each DNS canary. 36^16 names cannot be
/// guessed or registered in advance, and every run draws new ones so a cached
/// negative answer cannot stand in for a fresh one.
const _kCanaryLabelLength = 16;

/// Latency sampling. The first sample is discarded as DNS/ARP warm-up.
const _kLatencySamples = 6;
const _kLatencyHost = 'one.one.one.one';
const _kLatencyPort = 443;
const _kLatencyGoodMs = 200;

/// Total wall-clock budget for the whole latency loop. Six sequential
/// three-second connects could otherwise consume 18s on a dead path, which
/// alone would blow the scan deadline the repository puts around measure().
const _kLatencyBudgetMs = 8000;

const _kProbeTimeoutMs = 5000;
const _kConnectTimeoutMs = 3000;
const _kLookupTimeoutMs = 3000;

/// Interface-name prefixes used by VPN tunnels on Android and iOS.
///
/// `ipsec` is left out on purpose. Android's Wi-Fi calling (IWLAN) runs over
/// ipsec interfaces, and no interface name tells a carrier's tunnel from a
/// VPN. A false "VPN on" tells the user their traffic is protected when it is
/// not, while a missed VPN changes nothing in the verdict; the operating
/// system's own VPN report, which the caller prefers when it has one, is what
/// recognises an IPsec VPN.
const _kVpnPrefixes = <String>['tun', 'utun', 'ppp', 'tap', 'wg'];

/// The captive-portal verdict plus the server clock it saw.
///
/// The `Date` header lets the scan tell a network that rejects certificates
/// from a phone whose clock is so far off that every certificate looks
/// expired or not yet valid — the second is not interception, and saying so
/// would send the user after the wrong problem.
class PortalProbe {
  const PortalProbe(this.check, {this.serverDate});

  final SecurityCheckModel check;

  /// UTC time from a genuine generate_204 answer (see
  /// [NetworkProbeService.trustedServerDate]), null for every other response
  /// and therefore always null on iOS, whose probe page comes from a cache.
  /// It is still plain HTTP that anyone on the path could forge, so it may
  /// explain a certificate failure but must never vouch for a connection.
  final DateTime? serverDate;
}

/// How one lookup through the system resolver ended.
enum DnsLookupOutcome {
  /// The resolver returned at least one address.
  resolved,

  /// The resolver said the name has no address: one of getaddrinfo's
  /// name-not-found codes (see [NetworkProbeService.classifyLookupError]).
  notFound,

  /// No usable answer: a timeout, a server failure, no resolver at all. Says
  /// nothing about the name itself.
  failed,
}

/// One lookup through the system resolver, reduced to what the DNS check
/// reasons about.
class DnsLookup {
  const DnsLookup.resolved(this.name, this.addresses)
      : outcome = DnsLookupOutcome.resolved,
        why = null;

  const DnsLookup.notFound(this.name)
      : outcome = DnsLookupOutcome.notFound,
        addresses = const <String>[],
        why = null;

  const DnsLookup.failed(this.name, String this.why)
      : outcome = DnsLookupOutcome.failed,
        addresses = const <String>[];

  /// The name as shown to the user, without the trailing dot it was looked
  /// up with.
  final String name;

  final DnsLookupOutcome outcome;

  /// Every address the resolver returned, empty unless [outcome] is
  /// [DnsLookupOutcome.resolved].
  final List<String> addresses;

  /// Why the lookup [DnsLookupOutcome.failed], in the resolver's own words.
  final String? why;
}

/// What the system resolver's answer for one.one.one.one says about it.
enum PinnedAnswer {
  /// Every address is one Cloudflare publishes for the name.
  expected,

  /// Some addresses are not published ones, and every one of those is
  /// unspecified or loopback ([NetworkProbeService.isFilteringAddress]): an
  /// answer that leads to no other device, so the network filters the name.
  filtered,

  /// Some addresses are not published ones, every one of those is
  /// unspecified, loopback or local, and at least one is local
  /// ([NetworkProbeService.isLocalAddress]): the name points to a device on
  /// this network. That is usually a filter's block page, but a resolver
  /// handed out by a rogue DHCP server, or a device spoofing answers on the
  /// LAN, answers the same way to send connections to a device it controls.
  localDevice,

  /// At least one address is neither published, nor unspecified, loopback or
  /// local: the answer sends connections to a different server.
  redirected,
}

/// What inspecting one host's certificate found.
enum TlsHostOutcome {
  /// The handshake completed, so this device verified the certificate chain.
  verified,

  /// A certificate arrived and this device rejected it while its own clock
  /// was inside the certificate's validity dates.
  rejected,

  /// A certificate arrived and was rejected, and this device's clock is
  /// outside its validity dates. A wrong date on the phone looks exactly
  /// like this.
  clockSuspect,

  /// No certificate was judged: a timeout, a refused or reset connection, a
  /// connection that ended during the handshake, or an answer that was not
  /// TLS at all.
  unreachable,
}

/// The facts of a certificate that failed verification.
///
/// They are copied out inside `onBadCertificate`, so nothing depends on the
/// platform's certificate object after the handshake has failed and the
/// connection has been torn down.
class PresentedCertificate {
  const PresentedCertificate({
    required this.subject,
    required this.issuer,
    this.notBefore,
    this.notAfter,
  });

  /// Reads [cert] without ever throwing: the callback that calls this runs
  /// inside the handshake, and a certificate that arrived must be recorded
  /// as having arrived even if one of its fields cannot be read.
  factory PresentedCertificate.read(X509Certificate cert) {
    String text(String Function() field) {
      try {
        return field();
      } catch (_) {
        return '';
      }
    }

    DateTime? date(DateTime Function() field) {
      try {
        return field();
      } catch (_) {
        return null;
      }
    }

    final subjectDn = text(() => cert.subject);
    final issuerDn = text(() => cert.issuer);
    return PresentedCertificate(
      subject: subjectDn.isEmpty
          ? 'an unreadable name'
          : _dnAttribute(subjectDn, 'CN') ?? subjectDn,
      issuer: issuerDn.isEmpty ? 'an unreadable issuer' : _issuerName(issuerDn),
      notBefore: date(() => cert.startValidity),
      notAfter: date(() => cert.endValidity),
    );
  }

  /// The name the certificate was issued for, as its common name.
  final String subject;

  /// Who issued it, as `common name (organisation)`.
  final String issuer;

  /// Start of the validity period, null when it could not be read.
  final DateTime? notBefore;

  /// End of the validity period, null when it could not be read.
  final DateTime? notAfter;
}

/// What came back when a site that only redirects to HTTPS was asked over
/// plain HTTP.
enum DowngradeOutcome {
  /// The site's own redirect to HTTPS on the same host arrived.
  redirected,

  /// Something else answered: a page, an error page, or a redirect anywhere
  /// but to HTTPS on the same host.
  answeredInPlace,

  /// No usable answer: no connection, a timeout, or a server-side error that
  /// the site itself could have sent.
  unreachable,
}

/// One host's answer to the downgrade check.
class DowngradeHostResult {
  const DowngradeHostResult(this.host, this.outcome, this.detail);

  final String host;
  final DowngradeOutcome outcome;

  /// What was observed, as one sentence that names the host.
  final String detail;
}

/// One host's certificate inspection.
class TlsHostResult {
  const TlsHostResult(this.host, this.outcome, this.detail);

  final String host;
  final TlsHostOutcome outcome;

  /// What was observed, as one sentence that names the host: the issuer of
  /// a verified certificate, the reason a certificate was rejected, or why
  /// none was judged.
  final String detail;
}

/// Runs the network-path measurements: captive portal, DNS integrity, TLS
/// certificate, latency/jitter and VPN tunnel.
///
/// Every method returns a [SecurityCheckModel] whose detail string states what
/// was actually observed, with the real numbers in it. A probe that could not
/// run returns [SecurityCheckStatus.unavailable] with the
/// [UnavailableCause] that stopped it — never a pass, and never an exclusion
/// from the score when the network itself was the obstacle.
///
/// The decisions themselves live in pure static functions ([summarisePortal],
/// [summariseDns], [summariseTls], [summariseLatency], [trustedServerDate]
/// and the classifiers they use), so every rule is unit-tested without a
/// network.
///
/// None of these probes touches the radio, the SSID or any permission-gated
/// API, which is why they still run when location permission was refused.
class NetworkProbeService {
  NetworkProbeService() : _random = Random.secure();

  final Random _random;

  // ---------------------------------------------------------------------
  // Captive portal
  // ---------------------------------------------------------------------

  /// Whether an unexpected answer from the connectivity check is a portal's.
  ///
  /// 2xx and 3xx follow Android's NetworkMonitor: a status other than the
  /// expected one is a portal's answer, except a 200 with an empty or
  /// near-empty body (four bytes or fewer), which is a broken path, not a
  /// sign-in page. 511 Network Authentication Required is the status RFC 6585
  /// section 6 gives captive portals, and 407 Proxy Authentication Required
  /// is a proxy on the path asking for credentials: both hold back access
  /// until someone signs in. Any other status (1xx, the rest of 4xx and 5xx)
  /// means the request was refused or failed, which says nothing about a
  /// portal either way: it neither shows a sign-in page nor proves there is
  /// none.
  ///
  /// [bodyLength] counts bytes, as NetworkMonitor does.
  static bool isPortalAnswer(int statusCode, int bodyLength) =>
      statusCode == 511 ||
      statusCode == 407 ||
      (statusCode >= 200 &&
          statusCode <= 399 &&
          !(statusCode == 200 && bodyLength <= 4));

  /// Probes a generate_204-style endpoint with redirects NOT followed, and
  /// grades the answer with [summarisePortal].
  ///
  /// `http.get()` cannot disable redirect following, and following them is
  /// exactly what hides a portal, so this builds an [http.Request] and sends it
  /// through a [http.Client].
  ///
  /// Both legs of the exchange carry the deadline. A portal that accepts the
  /// connection and then stalls the body is precisely the network this probe
  /// exists to catch, and an untimed body read would hang the whole scan on it.
  ///
  /// The body is read as raw bytes. A sign-in page in ISO-8859-1,
  /// Windows-1252, GBK or Shift_JIS is not valid UTF-8, so decoding it as
  /// UTF-8 would throw and report the very portal this probe looks for as a
  /// probe that could not run.
  Future<PortalProbe> checkCaptivePortal() async {
    final isIos = Platform.isIOS;
    final url = isIos ? _kPortalUrlIos : _kPortalUrlAndroid;
    final client = http.Client();
    final sw = Stopwatch()..start();
    const name = 'Captive Portal';

    try {
      final request = http.Request('GET', Uri.parse(url))
        ..followRedirects = false;
      const deadline = Duration(milliseconds: _kProbeTimeoutMs);
      final response = await client.send(request).timeout(deadline);
      // Always drain, or the connection leaks — but never without a deadline.
      final body = await response.stream.toBytes().timeout(deadline);
      sw.stop();
      return summarisePortal(
        isIos: isIos,
        statusCode: response.statusCode,
        body: body,
        headers: response.headers,
        elapsedMs: sw.elapsedMilliseconds,
      );
    } on TimeoutException {
      return const PortalProbe(SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.captivePortal,
        name: name,
        cause: UnavailableCause.network,
        detail: 'This network did not complete the probe within '
            '${_kProbeTimeoutMs ~/ 1000}s — a portal could not be ruled out.',
      ));
    } on SocketException catch (e) {
      return PortalProbe(SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.captivePortal,
        name: name,
        cause: UnavailableCause.network,
        detail: 'This network refused the probe: ${e.message} — a portal '
            'could not be ruled out.',
      ));
    } catch (e) {
      return PortalProbe(SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.captivePortal,
        name: name,
        cause: UnavailableCause.network,
        detail: 'Probe failed: $e — a portal could not be ruled out.',
      ));
    } finally {
      client.close();
    }
  }

  /// Decides the captive-portal check from one probe answer.
  ///
  /// - A `Location` header: a portal or proxy redirects plain HTTP. A
  ///   warning.
  /// - An unexpected status that [isPortalAnswer] accepts: a portal or proxy
  ///   answered instead of the probe server. A warning; 511 and 407 say
  ///   outright that access waits for a sign-in.
  /// - Any other unexpected status: unavailable, network cause. Whether a
  ///   sign-in page is in the way could not be determined.
  /// - The expected status with the wrong body (any body at all on Android,
  ///   no "Success" on iOS): something rewrites plain HTTP. A warning.
  /// - Otherwise passed, carrying the server time when [trustedServerDate]
  ///   vouches for it.
  ///
  /// A portal is a warning, not a verdict on its own: before sign-in it
  /// intercepts by design, and the verdict waits for the sign-in instead of
  /// reading the interception as an attack.
  ///
  /// [body] is the raw bytes, so every length compared or printed is a byte
  /// count whatever the page's encoding. [headers] use the lower-case names
  /// package:http gives them.
  static PortalProbe summarisePortal({
    required bool isIos,
    required int statusCode,
    required List<int> body,
    required Map<String, String> headers,
    required int elapsedMs,
  }) {
    const name = 'Captive Portal';
    final url = Uri.parse(isIos ? _kPortalUrlIos : _kPortalUrlAndroid);
    final expectedStatus = isIos ? 200 : 204;
    final code = statusCode;
    final bytes = body.length;
    final location = headers['location'];

    if (location != null && location.isNotEmpty) {
      final target = Uri.tryParse(location);
      // A relative Location has no host; print what was actually sent.
      final host =
          target != null && target.host.isNotEmpty ? target.host : location;
      return PortalProbe(
        SecurityCheckModel.failed(
          kind: SecurityCheckKind.captivePortal,
          name: name,
          severity: FindingSeverity.warning,
          detail: 'HTTP $code redirecting to $host — expected '
              '$expectedStatus from ${url.host}. A portal or proxy '
              'is intercepting plain HTTP.',
        ),
      );
    }

    if (code != expectedStatus) {
      final got = 'Expected HTTP $expectedStatus from ${url.host}, got $code';
      if (!isPortalAnswer(code, bytes)) {
        // No sign-in page arrived, but a refusal cannot prove there is none:
        // calling it a portal would send the user to sign in to something
        // that may not exist, and calling it clean would vouch for a path
        // that was never seen.
        return PortalProbe(
          SecurityCheckModel.unavailable(
            kind: SecurityCheckKind.captivePortal,
            name: name,
            cause: UnavailableCause.network,
            detail: '$got with $bytes bytes of body. Whether a sign-in page '
                'is in the way could not be determined, and open internet '
                'access could not be confirmed either.',
          ),
        );
      }
      return PortalProbe(
        SecurityCheckModel.failed(
          kind: SecurityCheckKind.captivePortal,
          name: name,
          severity: FindingSeverity.warning,
          detail: switch (code) {
            511 => '$got (Network Authentication Required) with $bytes bytes '
                'of body: this network requires a sign-in before it gives '
                'access.',
            407 => '$got (Proxy Authentication Required) with $bytes bytes '
                'of body: this network requires proxy authentication before '
                'it gives access.',
            _ => '$got with $bytes bytes of body — captive portal or proxy '
                'present.',
          },
        ),
      );
    }

    // Android: 204 must carry no body at all. iOS: Apple's page must say so.
    // Latin-1 turns each byte into exactly one character, so the ASCII marker
    // is found whatever encoding the rest of the page uses, and no byte can
    // make the search throw.
    final bodyOk = isIos
        ? latin1
            .decode(body, allowInvalid: true)
            .contains(_kPortalExpectedBodyIos)
        : body.isEmpty;
    if (!bodyOk) {
      return PortalProbe(
        SecurityCheckModel.failed(
          kind: SecurityCheckKind.captivePortal,
          name: name,
          severity: FindingSeverity.warning,
          detail: 'HTTP $code but the body was injected '
              '($bytes bytes, expected '
              '${isIos ? '"$_kPortalExpectedBodyIos"' : 'none'}) — '
              'something is rewriting plain HTTP.',
        ),
      );
    }

    return PortalProbe(
      SecurityCheckModel(
        kind: SecurityCheckKind.captivePortal,
        name: name,
        status: SecurityCheckStatus.passed,
        detail: 'HTTP $code with $bytes bytes from ${url.host} in '
            '${elapsedMs}ms, no Location header — no portal intercepting '
            'plain HTTP.',
      ),
      // Only a clean answer can carry a server time, and only Google's:
      // every earlier branch is a response trustedServerDate refuses.
      serverDate: trustedServerDate(
        url: url,
        statusCode: code,
        bodyLength: bytes,
        location: location,
        date: headers['date'],
        age: headers['age'],
      ),
    );
  }

  /// The server time a portal probe's response can vouch for, or null.
  ///
  /// Only a genuine answer from Google's generate_204 counts: [url] on one of
  /// the trusted hosts with that path, status 204, no body and no redirect.
  /// Those origins answer each request themselves, so their `Date` is real
  /// time to the second. Anything else — a portal's page, a redirect, Apple's
  /// cached probe page — may carry a `Date` that is days old or invented, and
  /// a stale date would turn real certificate interception into "fix your
  /// clock".
  ///
  /// When a cache did sit in between and says so with an `Age` header, its
  /// copy is that many seconds older than now, so `Date + Age` is the
  /// estimate. An `Age` that is not a non-negative integer leaves no honest
  /// estimate, so the date is not trusted at all. A list-valued `Age` uses
  /// its first member, as RFC 9111 tells caches to.
  static DateTime? trustedServerDate({
    required Uri url,
    required int statusCode,
    required int bodyLength,
    required String? location,
    required String? date,
    required String? age,
  }) {
    if (!_kTrustedDateHosts.contains(url.host.toLowerCase())) return null;
    if (url.path != _kTrustedDatePath) return null;
    if (statusCode != 204 || bodyLength != 0) return null;
    if (location != null && location.isNotEmpty) return null;

    final origin = _parseHttpDate(date);
    if (origin == null) return null;
    if (age == null) return origin;

    final seconds = int.tryParse(age.split(',').first.trim());
    if (seconds == null || seconds < 0) return null;
    return origin.add(Duration(seconds: seconds));
  }

  static DateTime? _parseHttpDate(String? value) {
    if (value == null || value.isEmpty) return null;
    try {
      return HttpDate.parse(value).toUtc();
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------
  // DNS integrity
  // ---------------------------------------------------------------------

  /// Two legs, run concurrently so a slow one cannot eat the scan budget:
  ///
  /// 1. Canaries: `www.<random>.com` and `<random>.com`, fresh on every run,
  ///    names that do not exist. Either one resolving means the resolver
  ///    invents answers. The `www.` name leads because most rewriters only
  ///    touch names that look like a mistyped web address; the bare name
  ///    catches the ones that rewrite everything.
  /// 2. A pinned comparison: the system resolver's answer for
  ///    one.one.one.one against the four addresses Cloudflare publishes for
  ///    it.
  ///
  /// Every name is looked up as an absolute name, with a trailing dot, so a
  /// search domain handed out by the network is never appended: a wildcard
  /// record under it would make a canary "resolve" and blame the resolver for
  /// the network's own naming.
  ///
  /// The comparison needs no second server. Asking DNS-over-HTTPS for the
  /// same name left the check unmeasured on every network that blocks DoH
  /// endpoints, often on purpose, even when its resolver behaved.
  ///
  /// [summariseDns] grades the result.
  Future<SecurityCheckModel> checkDnsIntegrity() async {
    final canaries = canaryNames(_random);
    final lookups = await Future.wait([
      _lookup(canaries.primary),
      _lookup(canaries.secondary),
      _lookup(_kDnsPinnedHost),
    ]);
    return summariseDns(canaries: lookups.sublist(0, 2), pinned: lookups[2]);
  }

  /// Two names under `.com` that do not exist, with independent random
  /// labels: `www.<label>.com` first, then `<label>.com`. Shown and returned
  /// without the trailing dot; the lookup adds it.
  static ({String primary, String secondary}) canaryNames(Random random) {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    String label() => List.generate(
          _kCanaryLabelLength,
          (_) => chars[random.nextInt(chars.length)],
        ).join();
    return (primary: 'www.${label()}.com', secondary: '${label()}.com');
  }

  /// Decides the DNS check from what the two legs saw.
  ///
  /// - A canary that resolved to any address: the resolver invents answers
  ///   for names that do not exist. A warning — typically a search or ad
  ///   page for a mistyped address, not an attack on real names.
  /// - The pinned name answered with unspecified or loopback addresses only,
  ///   next to or instead of its published ones: the network filters DNS. A
  ///   warning.
  /// - The pinned name answered with at least one local address and nothing
  ///   else but published, unspecified or loopback ones: the name points to
  ///   a device on this network. A warning, because filters commonly serve
  ///   their block page from a local address; the detail says that a device
  ///   intercepting lookups looks the same from here.
  /// - The pinned name answered with any other address: answers for a real
  ///   name lead to a different server. Critical. A content filter whose
  ///   block page sits on a public address looks the same from here.
  /// - Passed only when every canary returned "no such name" AND the pinned
  ///   name returned only published addresses. A resolver that answers
  ///   nothing can report "no such name" too, so the canaries' silence means
  ///   something only next to a real name that resolved.
  /// - Anything else could not be measured: unavailable, network cause.
  static SecurityCheckModel summariseDns({
    required List<DnsLookup> canaries,
    required DnsLookup pinned,
  }) {
    const name = 'DNS Integrity';

    final invented = canaries
        .where((c) =>
            c.outcome == DnsLookupOutcome.resolved && c.addresses.isNotEmpty)
        .toList(growable: false);
    final canariesClean = canaries.isNotEmpty &&
        canaries.every((c) => c.outcome == DnsLookupOutcome.notFound);
    final answer = classifyPinnedAnswer(pinned);
    final pinnedTampered = switch (answer) {
      PinnedAnswer.filtered ||
      PinnedAnswer.localDevice ||
      PinnedAnswer.redirected =>
        true,
      PinnedAnswer.expected || null => false,
    };

    final canaryText =
        _describeCanaries(canaries, invented, pinnedResolved: answer != null);
    final pinnedText = _describePinned(pinned, answer);

    if (invented.isNotEmpty || pinnedTampered) {
      return SecurityCheckModel.failed(
        kind: SecurityCheckKind.dns,
        name: name,
        severity: switch (answer) {
          PinnedAnswer.redirected => FindingSeverity.critical,
          // Block pages on local addresses are common, so a local answer is
          // not graded as an attack; its detail carries the interception
          // risk instead of the grade.
          PinnedAnswer.localDevice ||
          PinnedAnswer.filtered ||
          PinnedAnswer.expected ||
          null =>
            FindingSeverity.warning,
        },
        // The leg that found the problem leads.
        detail: pinnedTampered
            ? '$pinnedText $canaryText'
            : '$canaryText $pinnedText',
      );
    }

    if (canariesClean && answer == PinnedAnswer.expected) {
      return SecurityCheckModel(
        kind: SecurityCheckKind.dns,
        name: name,
        status: SecurityCheckStatus.passed,
        detail: '$canaryText $pinnedText',
      );
    }

    final gaps = <String>[
      if (!canariesClean)
        'Invented answers for names that do not exist could not be ruled out.',
      if (answer == null)
        'Whether answers for real names are genuine could not be checked.',
    ];
    return SecurityCheckModel.unavailable(
      kind: SecurityCheckKind.dns,
      name: name,
      cause: UnavailableCause.network,
      detail: '$canaryText $pinnedText ${gaps.join(' ')}',
    );
  }

  /// Whether a failed lookup says the name has no address
  /// ([DnsLookupOutcome.notFound]) or only that the resolver did not answer
  /// ([DnsLookupOutcome.failed]).
  ///
  /// Only getaddrinfo's name-not-found codes count as "does not resolve".
  /// A timeout, a server failure (EAI_FAIL), a temporary failure (EAI_AGAIN),
  /// Android's resolver timeout (255) or an exception without an OS error
  /// says nothing about the name, and treating it as "does not exist" would
  /// print a clean result that was never measured.
  static DnsLookupOutcome classifyLookupError(Object error) {
    if (error is SocketException) {
      final code = error.osError?.errorCode;
      if (code != null && _kNameNotFoundCodes.contains(code)) {
        return DnsLookupOutcome.notFound;
      }
    }
    return DnsLookupOutcome.failed;
  }

  /// What the resolver's answer for one.one.one.one says, or null when
  /// [lookup] produced no address to judge. Addresses are compared as bytes,
  /// so two spellings of one IPv6 address are the same address.
  static PinnedAnswer? classifyPinnedAnswer(DnsLookup lookup) {
    if (lookup.outcome != DnsLookupOutcome.resolved ||
        lookup.addresses.isEmpty) {
      return null;
    }
    final unexpected = _unexpectedAddresses(lookup.addresses);
    if (unexpected.isEmpty) return PinnedAnswer.expected;
    if (unexpected.every(isFilteringAddress)) return PinnedAnswer.filtered;
    // The check above failed, so passing this one means at least one address
    // is local.
    if (unexpected.every((a) => isFilteringAddress(a) || isLocalAddress(a))) {
      return PinnedAnswer.localDevice;
    }
    return PinnedAnswer.redirected;
  }

  /// True for an address a DNS filter answers with to block a name:
  /// unspecified (0.0.0.0/8, ::) or loopback (127/8, ::1), including their
  /// IPv4-mapped forms (::ffff:0.0.0.0, ::ffff:127.0.0.1). Neither leads to
  /// another device, so such an answer can only block the name. A private or
  /// other local address is not one of these: it can be a real device on
  /// this network, which is what [isLocalAddress] reports.
  static bool isFilteringAddress(String address) {
    final ip = InternetAddress.tryParse(address);
    if (ip == null) return false;
    if (ip.isLoopback) return true;
    final b = _unmapped(ip.rawAddress);
    return b.length == 16
        ? b.every((byte) => byte == 0)
        : b[0] == 0 || b[0] == 127;
  }

  /// True for an address inside a local network: private (10/8, 172.16/12,
  /// 192.168/16), carrier-grade NAT (100.64/10), link-local (169.254/16,
  /// fe80::/10) or unique-local (fc00::/7), including the IPv4-mapped forms
  /// of the IPv4 ranges (::ffff:192.168.1.1).
  ///
  /// Such an answer reaches a device on this network. A filter's block page
  /// often sits there, but so does a rogue DHCP server's resolver or a device
  /// spoofing answers on the LAN, so it is never read as plain filtering.
  ///
  /// The ranges are compared as bytes: dart:io's `isLinkLocal` masks the
  /// second IPv6 byte with 0xB0 instead of 0xC0, which misses fe90:: to
  /// febf:: and takes in fec0:: to fecf::.
  static bool isLocalAddress(String address) {
    final ip = InternetAddress.tryParse(address);
    if (ip == null) return false;
    final b = _unmapped(ip.rawAddress);
    if (b.length == 16) {
      final linkLocal = b[0] == 0xfe && (b[1] & 0xc0) == 0x80;
      final uniqueLocal = (b[0] & 0xfe) == 0xfc;
      return linkLocal || uniqueLocal;
    }
    return b[0] == 10 ||
        (b[0] == 100 && b[1] >= 64 && b[1] <= 127) ||
        (b[0] == 169 && b[1] == 254) ||
        (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
        (b[0] == 192 && b[1] == 168);
  }

  /// The four IPv4 bytes inside an IPv4-mapped IPv6 address
  /// (::ffff:a.b.c.d), else [raw] unchanged.
  ///
  /// A resolver can answer an AAAA query with a mapped address, and a
  /// connection to it reaches the IPv4 host inside, so it is judged as that
  /// host. dart:io types it as IPv6, and its `isLoopback` is true only for
  /// ::1, so without this ::ffff:127.0.0.1 would read as a stranger.
  static List<int> _unmapped(List<int> raw) {
    if (raw.length != 16) return raw;
    for (var i = 0; i < 10; i++) {
      if (raw[i] != 0) return raw;
    }
    if (raw[10] != 0xff || raw[11] != 0xff) return raw;
    return raw.sublist(12);
  }

  /// The addresses in [addresses] that are not published for
  /// one.one.one.one, in the order the resolver gave them.
  static List<String> _unexpectedAddresses(List<String> addresses) {
    final pinned = _kDnsPinnedAddresses
        .map((a) => InternetAddress.tryParse(a)!.rawAddress)
        .toList(growable: false);
    bool published(String address) {
      final raw = InternetAddress.tryParse(address)?.rawAddress;
      if (raw == null) return false;
      // ::ffff:1.1.1.1 reaches 1.1.1.1, a published address.
      final host = _unmapped(raw);
      return pinned.any((p) => _sameBytes(p, host));
    }

    return addresses.where((a) => !published(a)).toList(growable: false);
  }

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static String _describeCanaries(
    List<DnsLookup> canaries,
    List<DnsLookup> invented, {
    required bool pinnedResolved,
  }) {
    String state(DnsLookup c) => switch (c.outcome) {
          DnsLookupOutcome.notFound => '${c.name} returned no address',
          DnsLookupOutcome.failed => '${c.name} got no answer (${c.why})',
          DnsLookupOutcome.resolved => '${c.name} returned an empty answer',
        };

    if (canaries.isEmpty) return 'No name that does not exist was looked up.';
    if (invented.isNotEmpty) {
      final pairs = invented
          .map((c) => '${c.name} → ${c.addresses.join(', ')}')
          .join('; ');
      final rest = canaries.where((c) => !invented.contains(c)).map(state);
      return 'This network\'s resolver answered for names that do not exist '
          '($pairs): it invents answers, typically to show a search or ad '
          'page instead of an error for a mistyped address.'
          '${rest.isEmpty ? '' : ' ${rest.join(' and ')}.'}';
    }

    final names = canaries.map((c) => c.name).join(' and ');
    if (canaries.every((c) => c.outcome == DnsLookupOutcome.notFound)) {
      return pinnedResolved
          ? 'Names that do not exist ($names) returned no address, as they '
              'should.'
          : 'Names that do not exist ($names) returned no address, which on '
              'its own cannot be told apart from a resolver that answers '
              'nothing.';
    }

    return 'Of the names that do not exist, '
        '${canaries.map(state).join(' and ')}.';
  }

  static String _describePinned(DnsLookup pinned, PinnedAnswer? answer) {
    final published = _kDnsPinnedAddresses.join(', ');
    final got = pinned.addresses.join(', ');
    final unexpected = _unexpectedAddresses(pinned.addresses);
    final odd = unexpected.join(', ');
    final isAre = unexpected.length == 1 ? 'is' : 'are';

    switch (answer) {
      case PinnedAnswer.expected:
        return '${pinned.name} resolved to $got, all of them its published '
            'addresses.';
      case PinnedAnswer.filtered:
        return '${pinned.name} resolved to $got, and $odd $isAre not among its '
            'published addresses ($published) but unspecified or loopback, '
            'which lead nowhere: the network filters DNS for this name rather '
            'than pointing it at another device.';
      case PinnedAnswer.localDevice:
        return '${pinned.name} resolved to $got, and $odd $isAre not among its '
            'published addresses ($published): the name points to a device on '
            'this network. That is usually a filter\'s block page, but a '
            'device intercepting lookups looks the same from here.';
      case PinnedAnswer.redirected:
        return '${pinned.name} resolved to $got, and $odd $isAre not among its '
            'published addresses ($published): answers for real names on this '
            'network can lead to a different server. A content filter whose '
            'block page sits on a public address looks the same from here.';
      case null:
        return switch (pinned.outcome) {
          DnsLookupOutcome.notFound => '${pinned.name}, a real name with '
              'published addresses, was reported as not existing.',
          DnsLookupOutcome.failed => '${pinned.name}, a real name with '
              'published addresses, could not be resolved (${pinned.why}).',
          DnsLookupOutcome.resolved => '${pinned.name}, a real name with '
              'published addresses, returned an empty answer.',
        };
    }
  }

  /// Resolves [name] through the system resolver as an absolute name.
  Future<DnsLookup> _lookup(String name) async {
    try {
      // The trailing dot makes the name absolute: no search domain is tried.
      final answer = await InternetAddress.lookup('$name.')
          .timeout(const Duration(milliseconds: _kLookupTimeoutMs));
      if (answer.isEmpty) {
        return DnsLookup.failed(name, 'the resolver returned an empty answer');
      }
      return DnsLookup.resolved(
        name,
        answer.map((a) => a.address).toList(growable: false),
      );
    } on TimeoutException {
      return DnsLookup.failed(
        name,
        'no answer within ${_kLookupTimeoutMs ~/ 1000}s',
      );
    } catch (e) {
      return classifyLookupError(e) == DnsLookupOutcome.notFound
          ? DnsLookup.notFound(name)
          : DnsLookup.failed(name, _describeError(e));
    }
  }

  /// A socket or lookup error in the operating system's own words.
  static String _describeError(Object e) {
    if (e is SocketException) {
      final os = e.osError;
      if (os == null) return e.message;
      return '${os.message.trim()}, error ${os.errorCode}';
    }
    return '$e';
  }

  // ---------------------------------------------------------------------
  // HTTPS downgrade
  // ---------------------------------------------------------------------

  /// Asks [_kDowngradeHosts] over plain HTTP, in parallel, and grades the
  /// answers with [summariseDowngrade].
  ///
  /// An SSL stripping attack answers such a request itself and keeps the
  /// victim on unencrypted HTTP. No certificate is ever presented, so the
  /// TLS check passes on a network that does this.
  Future<SecurityCheckModel> checkHttpsDowngrade() async {
    final results = await Future.wait(_kDowngradeHosts.map(_askOverHttp));
    return summariseDowngrade(results);
  }

  Future<DowngradeHostResult> _askOverHttp(String host) async {
    final client = http.Client();
    try {
      return await askOverHttp(client, host);
    } finally {
      client.close();
    }
  }

  /// One plain-HTTP request to [host], redirects not followed. Only the
  /// status line and the headers are read: a page sent in the site's place
  /// can be large, and its content decides nothing.
  static Future<DowngradeHostResult> askOverHttp(
    http.Client client,
    String host,
  ) async {
    const deadline = Duration(milliseconds: _kProbeTimeoutMs);
    try {
      final request = http.Request('GET', Uri.parse('http://$host/'))
        ..followRedirects = false;
      final response = await client.send(request).timeout(deadline);
      // The body is not wanted; cancelling releases the connection.
      await response.stream.listen((_) {}).cancel();
      final location = response.headers['location'];
      final outcome = classifyDowngrade(host, response.statusCode, location);
      return DowngradeHostResult(
        host,
        outcome,
        switch (outcome) {
          DowngradeOutcome.redirected =>
            '$host sent its redirect to HTTPS (HTTP ${response.statusCode}).',
          DowngradeOutcome.answeredInPlace => location == null
              ? 'http://$host/ was answered with HTTP ${response.statusCode} '
                  'instead of the site\'s redirect to HTTPS.'
              : 'http://$host/ was redirected to $location instead of to '
                  'https://$host/.',
          DowngradeOutcome.unreachable =>
            '$host answered HTTP ${response.statusCode}, which the site '
                'itself can send.',
        },
      );
    } on TimeoutException {
      return DowngradeHostResult(
        host,
        DowngradeOutcome.unreachable,
        '$host did not answer over plain HTTP within '
            '${_kProbeTimeoutMs ~/ 1000}s.',
      );
    } catch (e) {
      return DowngradeHostResult(
        host,
        DowngradeOutcome.unreachable,
        '$host could not be asked over plain HTTP: '
            '${e is SocketException ? e.message : e}.',
      );
    }
  }

  /// Reads one answer to `http://<host>/`.
  ///
  /// Only a redirect to HTTPS on the same host is the site's own answer. A
  /// redirect to plain HTTP, to another host, or with no usable `Location`
  /// is not, and neither is any page. Server errors and rate limits (5xx,
  /// 429) decide nothing: the site's own front end can send them.
  static DowngradeOutcome classifyDowngrade(
    String host,
    int statusCode,
    String? location,
  ) {
    if (statusCode >= 500 || statusCode == 429) {
      return DowngradeOutcome.unreachable;
    }
    const redirects = <int>{301, 302, 303, 307, 308};
    if (!redirects.contains(statusCode) || location == null) {
      return DowngradeOutcome.answeredInPlace;
    }
    final target = Uri.tryParse(location.trim());
    final sameSiteOverHttps = target != null &&
        target.scheme.toLowerCase() == 'https' &&
        target.host.toLowerCase() == host.toLowerCase();
    return sameSiteOverHttps
        ? DowngradeOutcome.redirected
        : DowngradeOutcome.answeredInPlace;
  }

  /// Decides the downgrade check from every host's answer.
  ///
  /// - Every host that answered sent its own redirect: passed.
  /// - Every host that answered was answered in its place: failed, as a
  ///   warning. An attacker stripping HTTPS does this to every site; so does
  ///   a sign-in page, which the scan service sets aside, and a filter that
  ///   blocks every probe site.
  /// - Some of each: unavailable. One blocked site beside one untouched site
  ///   is what a content filter looks like, and is not evidence of stripping.
  /// - No host answered: unavailable.
  static SecurityCheckModel summariseDowngrade(
      List<DowngradeHostResult> results) {
    const name = 'HTTPS Downgrade';
    const kind = SecurityCheckKind.httpsDowngrade;
    final details = results.map((r) => r.detail).join(' ');
    final redirected = results
        .where((r) => r.outcome == DowngradeOutcome.redirected)
        .length;
    final inPlace = results
        .where((r) => r.outcome == DowngradeOutcome.answeredInPlace)
        .length;

    if (redirected == 0 && inPlace == 0) {
      return SecurityCheckModel.unavailable(
        kind: kind,
        name: name,
        cause: UnavailableCause.network,
        detail: 'No probe site answered over plain HTTP, so whether this '
            'network answers in their place could not be told. $details',
      );
    }
    if (inPlace == 0) {
      return SecurityCheckModel(
        kind: kind,
        name: name,
        status: SecurityCheckStatus.passed,
        detail: 'Plain-HTTP requests were answered by the sites\' own '
            'redirects to HTTPS, so nothing on this network answered in '
            'their place. $details',
      );
    }
    if (redirected == 0) {
      return SecurityCheckModel.failed(
        kind: kind,
        name: name,
        severity: FindingSeverity.warning,
        detail: 'Something on this network answered plain-HTTP requests in '
            'place of sites that only ever redirect to HTTPS. That is what '
            'an HTTPS downgrade (SSL stripping) attack does, and what a '
            'content filter\'s block page does. $details',
      );
    }
    return SecurityCheckModel.unavailable(
      kind: kind,
      name: name,
      cause: UnavailableCause.network,
      detail: 'One probe site was answered in its place while another sent '
          'its own redirect. A filter that blocks single sites does this; it '
          'is not evidence of a downgrade attack, and not a clean result '
          'either. $details',
    );
  }

  // ---------------------------------------------------------------------
  // TLS certificate
  // ---------------------------------------------------------------------

  /// Inspects the certificates actually served to this device by
  /// [_kTlsHosts], in parallel, and grades them with [summariseTls].
  ///
  /// dart:io exposes NO negotiated TLS version anywhere, so no version is
  /// claimed — `selectedProtocol` is the ALPN application protocol, not the
  /// TLS version.
  Future<SecurityCheckModel> checkTlsCertificate() async {
    final results = await Future.wait(_kTlsHosts.map(_inspectCertificate));
    return summariseTls(results, isIos: Platform.isIOS);
  }

  /// Connects to [host] and records what happened to its certificate.
  ///
  /// `onBadCertificate` captures the certificate that failed and still
  /// returns false, so the connection fails exactly as it would without it.
  /// The capture is what tells a certificate that arrived and was rejected
  /// from a connection that never got that far, and it supplies the issuer
  /// and validity dates the classification needs.
  ///
  /// The connect and the handshake share one deadline, and the raw socket is
  /// held so a stalled handshake can be torn down: cancelling a connection
  /// task stops only a connect that has not finished, and a server that
  /// accepts the connection but never answers the handshake would otherwise
  /// keep the socket open.
  Future<TlsHostResult> _inspectCertificate(String host) async {
    PresentedCertificate? presented;
    RawSocket? raw;
    RawSecureSocket? secure;
    const budget = Duration(milliseconds: _kTlsBudgetMs);
    final sw = Stopwatch()..start();
    try {
      raw = await RawSocket.connect(host, _kTlsPort, timeout: budget);
      final left = budget - sw.elapsed;
      secure = await RawSecureSocket.secure(
        raw,
        host: host,
        onBadCertificate: (cert) {
          presented ??= PresentedCertificate.read(cert);
          return false;
        },
      ).timeout(left.isNegative ? Duration.zero : left);
      sw.stop();
      return TlsHostResult(
        host,
        TlsHostOutcome.verified,
        _verifiedDetail(host, secure.peerCertificate, sw.elapsedMilliseconds),
      );
    } catch (e) {
      final now = DateTime.now();
      final outcome = classifyTlsFailure(presented, now);
      return TlsHostResult(
        host,
        outcome,
        _failureDetail(host, outcome, presented, now, e),
      );
    } finally {
      // Closing the raw socket is also what aborts a handshake that timed out.
      if (secure != null) {
        secure.close();
      } else {
        raw?.close();
      }
    }
  }

  /// Classifies a handshake that did not complete.
  ///
  /// Without a captured certificate nothing was ever judged — the connection
  /// was refused, reset, timed out, ended mid-handshake or was not TLS — so
  /// the host is unreachable, never "rejected". A captured certificate whose
  /// validity dates exclude [now] is what a wrong device clock produces, so
  /// it is kept apart from a rejection the clock cannot explain.
  static TlsHostOutcome classifyTlsFailure(
    PresentedCertificate? presented,
    DateTime now,
  ) {
    if (presented == null) return TlsHostOutcome.unreachable;
    final from = presented.notBefore;
    final until = presented.notAfter;
    if (from != null && now.isBefore(from)) return TlsHostOutcome.clockSuspect;
    if (until != null && now.isAfter(until)) return TlsHostOutcome.clockSuspect;
    return TlsHostOutcome.rejected;
  }

  /// Grades the hosts together.
  ///
  /// - Any clock-suspect host and none verified: unavailable, device cause.
  ///   No site proved the clock right, and a wrong date makes every
  ///   certificate look expired or not yet valid, so the network is not
  ///   blamed; the user is told to fix the date.
  /// - Every host that answered rejected its certificate: critical. A proxy
  ///   that intercepts everything looks like this.
  /// - Some verified and some rejected: a warning. Something intercepts some
  ///   connections, or serves an out-of-date certificate for them.
  /// - Every host that answered verified: passed, with the issuers named so
  ///   a user can spot an unexpected one.
  /// - No host answered: unavailable, network cause.
  ///
  /// On Android dart:io ignores certificate authorities the user installed,
  /// so a company or security certificate installed on purpose is rejected
  /// here; on iOS such a certificate, once trusted, passes. [isIos] adds
  /// the matching caveat to the detail.
  static SecurityCheckModel summariseTls(
    List<TlsHostResult> results, {
    required bool isIos,
  }) {
    const name = 'TLS Certificate';
    int count(TlsHostOutcome outcome) =>
        results.where((r) => r.outcome == outcome).length;
    final verified = count(TlsHostOutcome.verified);
    final rejected = count(TlsHostOutcome.rejected);
    final clockSuspect = count(TlsHostOutcome.clockSuspect);
    final observed = results.map((r) => r.detail).join(' ');
    final lead = observed.isEmpty ? '' : '$observed ';

    if (clockSuspect > 0 && verified == 0) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.tls,
        name: name,
        cause: UnavailableCause.device,
        // The certificate dates come from the network, so a network that
        // intercepts traffic could present expired fakes on purpose. The
        // answer is therefore "unconfirmed" with both explanations named,
        // never a pass.
        detail: '${lead}A certificate that is not yet valid or already '
            'expired by this device\'s clock is what a wrong date on the phone '
            'produces, and no site verified to show the clock is right — but '
            'a network presenting fake certificates can look the same. Set the '
            'date and time to automatic, then scan again; if they were already '
            'right, do not trust this network.',
      );
    }

    if (verified == 0 && rejected > 0) {
      return SecurityCheckModel.failed(
        kind: SecurityCheckKind.tls,
        name: name,
        severity: FindingSeverity.critical,
        detail: '${lead}Every site that answered presented a certificate this '
            'device does not trust: something on this network is likely '
            'intercepting encrypted connections.'
            '${isIos ? '' : ' This check ignores certificate authorities '
                'installed on the phone itself, so a company or security '
                'certificate installed on purpose ends up here too.'}',
      );
    }

    if (verified > 0 && rejected + clockSuspect > 0) {
      return SecurityCheckModel.failed(
        kind: SecurityCheckKind.tls,
        name: name,
        severity: FindingSeverity.warning,
        detail: '${lead}Some sites verified and others did not: something on '
            'this network intercepts some encrypted connections, or serves an '
            'out-of-date certificate for them.',
      );
    }

    if (verified > 0) {
      return SecurityCheckModel(
        kind: SecurityCheckKind.tls,
        name: name,
        status: SecurityCheckStatus.passed,
        detail: '${lead}Every certificate that arrived was verified by this '
            'device, so nothing on this network replaced them.'
            '${isIos ? ' On iPhone, a certificate authority you installed and '
                'trusted yourself would also pass this check.' : ''}',
      );
    }

    return SecurityCheckModel.unavailable(
      kind: SecurityCheckKind.tls,
      name: name,
      cause: UnavailableCause.network,
      detail: '${lead}No site completed a handshake, so no certificate could '
          'be checked on this network.',
    );
  }

  static String _verifiedDetail(String host, X509Certificate? cert, int ms) {
    if (cert == null) {
      return '$host: this device verified the certificate in ${ms}ms, but '
          'the platform did not expose it, so its issuer is unknown.';
    }
    return '$host: verified a certificate issued by '
        '${_issuerName(cert.issuer)}, valid '
        '${_date(cert.startValidity.toUtc())} to '
        '${_date(cert.endValidity.toUtc())}, in ${ms}ms.';
  }

  static String _failureDetail(
    String host,
    TlsHostOutcome outcome,
    PresentedCertificate? cert,
    DateTime now,
    Object error,
  ) {
    if (cert != null && outcome == TlsHostOutcome.clockSuspect) {
      final from = cert.notBefore;
      final until = cert.notAfter;
      final String when;
      if (until != null && now.isAfter(until)) {
        when = 'expired on ${_dateTime(until)}';
      } else if (from != null) {
        when = 'is not valid until ${_dateTime(from)}';
      } else {
        when = 'is outside its validity dates';
      }
      return '$host: the certificate presented for ${cert.subject}, issued '
          'by ${cert.issuer}, $when by this device\'s clock, which reads '
          '${_dateTime(now)}.';
    }
    if (cert != null) {
      final reason = error is TlsException ? ' (${_tlsReason(error)})' : '';
      return '$host: rejected the certificate presented for '
          '${cert.subject}, issued by ${cert.issuer}$reason.';
    }
    if (error is TimeoutException) {
      return '$host: no TLS handshake completed within '
          '${_kTlsBudgetMs ~/ 1000}s.';
    }
    if (error is SocketException) {
      return '$host: could not be reached on port $_kTlsPort '
          '(${_describeError(error)}).';
    }
    if (error is TlsException) {
      return '$host: the connection failed during the TLS handshake before '
          'any certificate was judged (${_tlsReason(error)}).';
    }
    return '$host: certificate inspection failed ($error).';
  }

  /// The reason inside a TLS exception without the BoringSSL source location
  /// (`(handshake.cc:393)`), which changes between builds and means nothing
  /// to a reader. Several errors are joined with "; ".
  static String _tlsReason(TlsException e) {
    final osMessage = e.osError?.message.trim();
    final text =
        osMessage == null || osMessage.isEmpty ? e.message : osMessage;
    final parts = text
        .split('\n')
        .map((line) =>
            line.trim().replaceFirst(RegExp(r'\([\w.]+:\d+\)$'), '').trim())
        .where((line) => line.isNotEmpty);
    return parts.join('; ');
  }

  // ---------------------------------------------------------------------
  // Latency and jitter
  // ---------------------------------------------------------------------

  /// Measures TCP-connect round trips, never "ping": dart:io has no raw-socket
  /// API, so ICMP is impossible on both platforms.
  ///
  /// DNS resolution happens once, before the stopwatch, so name-lookup time is
  /// not folded into the figure, and an IPv4 address is timed when there is
  /// one (see [preferIpv4]). The first sample is discarded as warm-up, and
  /// a sample that timed out is excluded from the jitter rather than counted as
  /// 0ms. The loop also stops at [_kLatencyBudgetMs] so a dead path cannot eat
  /// the whole scan deadline. [summariseLatency] turns the samples into the
  /// check.
  Future<SecurityCheckModel> checkLatency() async {
    const name = 'Latency';

    final InternetAddress target;
    try {
      final addrs = await InternetAddress.lookup(_kLatencyHost)
          .timeout(const Duration(milliseconds: _kLookupTimeoutMs));
      final preferred = preferIpv4(addrs);
      if (preferred == null) throw const SocketException('no addresses');
      target = preferred;
    } catch (e) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.latency,
        name: name,
        cause: UnavailableCause.network,
        detail: 'Could not resolve $_kLatencyHost on this network ($e) — '
            'latency not measured.',
      );
    }

    final budget = Stopwatch()..start();
    final samplesUs = <int>[];
    var measured = 0;
    for (var i = 0; i < _kLatencySamples; i++) {
      if (budget.elapsedMilliseconds >= _kLatencyBudgetMs) break;
      if (i > 0) measured++;
      final sw = Stopwatch()..start();
      Socket? socket;
      try {
        socket = await Socket.connect(
          target,
          _kLatencyPort,
          timeout: const Duration(milliseconds: _kConnectTimeoutMs),
        );
        sw.stop();
        // Discard the first sample: ARP/route warm-up, not path latency.
        if (i > 0) samplesUs.add(sw.elapsedMicroseconds);
      } catch (_) {
        sw.stop();
      } finally {
        socket?.destroy();
      }
    }
    budget.stop();

    return summariseLatency(
      target: target.address,
      samplesUs: samplesUs,
      measured: measured,
    );
  }

  /// The address to time: the first IPv4 one when the lookup returned any.
  ///
  /// A device with an IPv6 address but no working IPv6 route still receives
  /// AAAA records, and timing a path that cannot carry the packets would
  /// report a working network as unreachable. Null when [addresses] is empty.
  static InternetAddress? preferIpv4(List<InternetAddress> addresses) {
    for (final address in addresses) {
      if (address.type == InternetAddressType.IPv4) return address;
    }
    return addresses.isEmpty ? null : addresses.first;
  }

  /// Turns the timed samples to [target] into the latency check.
  ///
  /// [samplesUs] holds the completed samples after the warm-up, in
  /// microseconds; [measured] counts every attempt after the warm-up,
  /// completed or not.
  ///
  /// No completed sample means no figure exists: the address was refused,
  /// unreachable or timed out, which a firewall that blocks 1.1.1.1 does on
  /// a network that otherwise works. That is unavailable with the network
  /// cause, never a measured failure, and [SecurityCheckModel.latencyMs]
  /// stays null.
  static SecurityCheckModel summariseLatency({
    required String target,
    required List<int> samplesUs,
    required int measured,
  }) {
    const name = 'Latency';

    if (samplesUs.isEmpty) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.latency,
        name: name,
        cause: UnavailableCause.network,
        detail: measured == 0
            ? 'The ${_kLatencyBudgetMs ~/ 1000}s budget ran out during the '
                'warm-up connection to $target:$_kLatencyPort, so no timed '
                'sample was taken and no latency figure exists.'
            : 'None of the $measured timed connections to '
                '$target:$_kLatencyPort completed (each was refused, '
                'unreachable or timed out), so no latency figure exists. A '
                'network that blocks this address can still work for '
                'everything else.',
      );
    }

    final failedSamples = measured - samplesUs.length;
    final minUs = samplesUs.reduce(min);
    final avgUs = samplesUs.reduce((a, b) => a + b) / samplesUs.length;
    // Jitter here is the mean absolute difference between consecutive samples.
    var jitterUs = 0.0;
    if (samplesUs.length > 1) {
      var total = 0;
      for (var i = 1; i < samplesUs.length; i++) {
        total += (samplesUs[i] - samplesUs[i - 1]).abs();
      }
      jitterUs = total / (samplesUs.length - 1);
    }

    final avgMs = (avgUs / 1000).round();
    final minMs = (minUs / 1000).round();
    final jitterMs = (jitterUs / 1000).round();
    final passed = avgMs <= _kLatencyGoodMs;

    return SecurityCheckModel(
      kind: SecurityCheckKind.latency,
      name: name,
      status:
          passed ? SecurityCheckStatus.passed : SecurityCheckStatus.failed,
      // Slowness is worth knowing but exposes nothing, and the verdict never
      // reads latency; a failure still carries its severity like every other.
      severity: passed ? null : FindingSeverity.warning,
      detail: 'TCP handshake to $target:$_kLatencyPort over '
          '${samplesUs.length} samples (DNS excluded): min ${minMs}ms, '
          'avg ${avgMs}ms, jitter ${jitterMs}ms (mean consecutive '
          'difference)'
          '${failedSamples > 0 ? ', $failedSamples sample(s) timed out and '
              'were excluded' : ''}. '
          '${passed ? 'Within' : 'Above'} the ${_kLatencyGoodMs}ms threshold.',
      latencyMs: avgMs,
      minLatencyMs: minMs,
      jitterMs: jitterMs,
    );
  }

  // ---------------------------------------------------------------------
  // VPN tunnel
  // ---------------------------------------------------------------------

  /// Detects a live VPN tunnel from the real interface list.
  ///
  /// `includeLinkLocal` must be true or the tunnel interfaces come back with an
  /// empty address list. The mere existence of a `utun` device does not mean a
  /// VPN is carrying traffic — iOS and macOS keep idle `utun0..2` for AirDrop
  /// and Handoff — so an interface must also hold a routable (non-link-local,
  /// non-loopback) address before "VPN active" is claimed.
  ///
  /// This is a heuristic and stays conservative on purpose: an interface name
  /// can only suggest a VPN (see [_kVpnPrefixes]), and the operating
  /// system's own VPN report is the better source wherever the caller has it.
  ///
  /// The verdict is [SecurityCheckStatus.informational] either way. Not running
  /// a VPN is not a vulnerability in the network, and the scorer gives this
  /// check no weight; reporting its absence as a failure painted the normal
  /// case red and dragged the headline "n of m checks passed" figure down for
  /// a finding the arithmetic itself refuses to count.
  Future<SecurityCheckModel> checkVpnTunnel() async {
    const name = 'VPN Tunnel';
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        includeLinkLocal: true,
      );

      final tunnels = interfaces
          .where((i) => isTunnelInterfaceName(i.name))
          .toList(growable: false);

      final active = <NetworkInterface>[];
      for (final iface in tunnels) {
        final routable = iface.addresses.where(_isRoutable).toList();
        if (routable.isNotEmpty) active.add(iface);
      }

      if (active.isEmpty) {
        final idle = tunnels.map((i) => i.name).join(', ');
        return SecurityCheckModel.informational(
          kind: SecurityCheckKind.vpn,
          name: name,
          present: false,
          detail: tunnels.isEmpty
              ? 'No tunnel interface present among '
                  '${interfaces.length} interfaces — traffic is not going '
                  'through a VPN.'
              : 'Tunnel interfaces $idle exist but carry only link-local '
                  'addresses, so no VPN is carrying traffic.',
        );
      }

      final described = active
          .map((i) =>
              '${i.name} (${i.addresses.where(_isRoutable).map((a) => a.address).join(', ')})')
          .join('; ');
      return SecurityCheckModel.informational(
        kind: SecurityCheckKind.vpn,
        name: name,
        present: true,
        detail: 'VPN active on $described.',
      );
    } on SocketException catch (e) {
      return SecurityCheckModel.informational(
        kind: SecurityCheckKind.vpn,
        name: name,
        present: null,
        detail: 'Could not read the interface list (${e.message}) — VPN '
            'state unknown.',
      );
    } catch (e) {
      return SecurityCheckModel.informational(
        kind: SecurityCheckKind.vpn,
        name: name,
        present: null,
        detail: 'Could not read the interface list ($e) — VPN state unknown.',
      );
    }
  }

  /// True for an interface name a VPN tunnel uses: `tun`, `utun`, `ppp`,
  /// `tap` or `wg`, in any case. `ipsec` is not one — see [_kVpnPrefixes].
  static bool isTunnelInterfaceName(String name) {
    final lower = name.toLowerCase();
    return _kVpnPrefixes.any(lower.startsWith);
  }

  static bool _isRoutable(InternetAddress address) =>
      !address.isLoopback &&
      !address.isLinkLocal &&
      !address.address.toLowerCase().startsWith('fe80');
}

/// Pulls one attribute out of an OpenSSL one-line DN such as
/// `/C=US/O=Foo/CN=bar`. There is no structured accessor on
/// [X509Certificate].
String? _dnAttribute(String dn, String key) {
  for (final part in dn.split('/')) {
    if (part.startsWith('$key=')) return part.substring(key.length + 1);
  }
  return null;
}

/// An issuer as a person would recognise it: `WE2 (Google Trust Services)`.
/// The organisation is what gives an interception box away — a firewall
/// vendor's name where a public certificate authority should be — so it is
/// kept beside the common name.
String _issuerName(String dn) {
  final cn = _dnAttribute(dn, 'CN');
  final org = _dnAttribute(dn, 'O');
  if (cn != null && org != null && org != cn) return '$cn ($org)';
  return cn ?? org ?? dn;
}

String _date(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

/// Minute precision in UTC, for clock comparisons where a certificate issued
/// an hour ago and a clock an hour slow would print the same day.
String _dateTime(DateTime d) {
  final u = d.toUtc();
  return '${_date(u)} ${_two(u.hour)}:${_two(u.minute)} UTC';
}

String _two(int n) => n.toString().padLeft(2, '0');
