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

/// Host whose certificate is inspected. Chosen because its answer set and
/// certificate chain are stable enough to quote in a detail string.
const _kTlsHost = 'example.com';
const _kTlsPort = 443;

/// DNS canary with stable A records on every honest resolver (1.1.1.1 /
/// 1.0.0.1), so a disjoint answer set is meaningful rather than CDN variance.
const _kDnsCanaryHost = 'one.one.one.one';
const _kDohUrl = 'https://cloudflare-dns.com/dns-query';

/// RFC 6761 reserves `.invalid`, so it can never legitimately resolve.
const _kNxDomainSuffix = '.invalid';

/// DNS-over-HTTPS response codes used here. 0 is NOERROR, 3 is NXDOMAIN.
const _kDnsRcodeNoError = 0;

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
const _kVpnPrefixes = <String>['tun', 'utun', 'ppp', 'ipsec', 'tap', 'wg'];

/// What the NXDOMAIN canary actually did. A probe that never answered is its
/// own outcome: reporting it as "correctly returned NXDOMAIN" would print a
/// measurement that was never taken.
enum _NxOutcome { nxdomain, hijacked, unknown }

class _NxProbe {
  const _NxProbe(this.outcome, {this.addresses = const <String>[], this.why});

  final _NxOutcome outcome;
  final List<String> addresses;

  /// Why the outcome is [_NxOutcome.unknown], in the resolver's own words.
  final String? why;
}

/// One DNS-over-HTTPS answer, kept whole so an empty answer section can be
/// told apart from a successful cross-check that found no A records.
class _DohAnswer {
  const _DohAnswer({required this.status, required this.addresses});

  /// The DNS RCODE Cloudflare reported: 0 NOERROR, 3 NXDOMAIN.
  final int status;

  /// Type-1 (A) records only — a CNAME's `data` is a hostname, not an address.
  final Set<String> addresses;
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
/// None of these probes touches the radio, the SSID or any permission-gated
/// API, which is why they still run when location permission was refused.
class NetworkProbeService {
  NetworkProbeService() : _random = Random();

  final Random _random;

  // ---------------------------------------------------------------------
  // Captive portal
  // ---------------------------------------------------------------------

  /// Probes a generate_204-style endpoint with redirects NOT followed.
  ///
  /// `http.get()` cannot disable redirect following, and following them is
  /// exactly what hides a portal, so this builds an [http.Request] and sends it
  /// through a [http.Client].
  ///
  /// Both legs of the exchange carry the deadline. A portal that accepts the
  /// connection and then stalls the body is precisely the network this probe
  /// exists to catch, and an untimed body read would hang the whole scan on it.
  Future<SecurityCheckModel> checkCaptivePortal() async {
    final isIos = Platform.isIOS;
    final url = isIos ? _kPortalUrlIos : _kPortalUrlAndroid;
    final expectedStatus = isIos ? 200 : 204;
    final client = http.Client();
    final sw = Stopwatch()..start();

    try {
      final request = http.Request('GET', Uri.parse(url))
        ..followRedirects = false;
      const deadline = Duration(milliseconds: _kProbeTimeoutMs);
      final response = await client.send(request).timeout(deadline);
      // Always drain, or the connection leaks — but never without a deadline.
      final body = await response.stream.bytesToString().timeout(deadline);
      sw.stop();

      final code = response.statusCode;
      final location = response.headers['location'];
      final ms = sw.elapsedMilliseconds;

      if (location != null && location.isNotEmpty) {
        final host = Uri.tryParse(location)?.host ?? location;
        return SecurityCheckModel(
          kind: SecurityCheckKind.captivePortal,
          name: 'Captive Portal',
          status: SecurityCheckStatus.failed,
          detail: 'HTTP $code redirecting to $host — expected '
              '$expectedStatus from ${Uri.parse(url).host}. A portal or proxy '
              'is intercepting plain HTTP.',
        );
      }

      if (code != expectedStatus) {
        return SecurityCheckModel(
          kind: SecurityCheckKind.captivePortal,
          name: 'Captive Portal',
          status: SecurityCheckStatus.failed,
          detail: 'Expected HTTP $expectedStatus, got $code with '
              '${body.length} bytes of body — captive portal or proxy present.',
        );
      }

      // Android: 204 must carry no body at all. iOS: Apple's page must say so.
      final bodyOk = isIos
          ? body.contains(_kPortalExpectedBodyIos)
          : body.isEmpty;
      if (!bodyOk) {
        return SecurityCheckModel(
          kind: SecurityCheckKind.captivePortal,
          name: 'Captive Portal',
          status: SecurityCheckStatus.failed,
          detail: 'HTTP $code but the body was injected '
              '(${body.length} bytes, expected '
              '${isIos ? '"$_kPortalExpectedBodyIos"' : 'none'}) — '
              'something is rewriting plain HTTP.',
        );
      }

      return SecurityCheckModel(
        kind: SecurityCheckKind.captivePortal,
        name: 'Captive Portal',
        status: SecurityCheckStatus.passed,
        detail: 'HTTP $code with ${body.length} bytes from '
            '${Uri.parse(url).host} in ${ms}ms, no Location header — '
            'no portal intercepting plain HTTP.',
      );
    } on TimeoutException {
      return const SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.captivePortal,
        name: 'Captive Portal',
        cause: UnavailableCause.network,
        detail: 'This network did not complete the probe within '
            '${_kProbeTimeoutMs ~/ 1000}s — a portal could not be ruled out.',
      );
    } on SocketException catch (e) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.captivePortal,
        name: 'Captive Portal',
        cause: UnavailableCause.network,
        detail: 'This network refused the probe: ${e.message} — a portal '
            'could not be ruled out.',
      );
    } catch (e) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.captivePortal,
        name: 'Captive Portal',
        cause: UnavailableCause.network,
        detail: 'Probe failed: $e — a portal could not be ruled out.',
      );
    } finally {
      client.close();
    }
  }

  // ---------------------------------------------------------------------
  // DNS integrity
  // ---------------------------------------------------------------------

  /// Two probes that can genuinely fail:
  ///
  /// 1. NXDOMAIN hijack — a random `.invalid` name MUST throw
  ///    [SocketException]. If it resolves, the resolver is injecting answers.
  ///    If it neither resolves nor refuses, nothing was established.
  /// 2. Answer consistency — the system resolver's addresses for a canary host
  ///    are compared against the same question asked over DNS-over-HTTPS.
  ///    Disjoint sets mean the local answer came from somewhere else.
  ///
  /// The detail string names which of the two tripped, with the addresses, and
  /// the pass sentence is only ever printed when both legs really ran.
  Future<SecurityCheckModel> checkDnsIntegrity() async {
    const name = 'DNS Integrity';
    final canary = 'spotsafe-${_randomLabel()}$_kNxDomainSuffix';

    // Probe 1: NXDOMAIN hijack.
    final nx = await _probeNxDomain(canary);

    if (nx.outcome == _NxOutcome.hijacked) {
      return SecurityCheckModel(
        kind: SecurityCheckKind.dns,
        name: name,
        status: SecurityCheckStatus.failed,
        detail: 'NXDOMAIN hijack: $canary does not exist, yet the resolver '
            'answered with ${nx.addresses.join(', ')}. This resolver '
            'fabricates DNS answers.',
      );
    }

    if (nx.outcome == _NxOutcome.unknown) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.dns,
        name: name,
        cause: UnavailableCause.network,
        detail: 'The NXDOMAIN probe for $canary returned nothing at all '
            '(${nx.why ?? 'no answer'}) — answer injection could not be '
            'ruled out.',
      );
    }

    // Probe 2: system resolver vs DNS-over-HTTPS.
    final Set<String> systemAddrs;
    try {
      final looked = await InternetAddress.lookup(_kDnsCanaryHost)
          .timeout(const Duration(milliseconds: _kLookupTimeoutMs));
      systemAddrs = looked
          .where((a) => a.type == InternetAddressType.IPv4)
          .map((a) => a.address)
          .toSet();
    } catch (e) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.dns,
        name: name,
        cause: UnavailableCause.network,
        detail: 'Could not resolve $_kDnsCanaryHost through this network\'s '
            'resolver ($e) — DNS integrity unknown.',
      );
    }

    if (systemAddrs.isEmpty) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.dns,
        name: name,
        cause: UnavailableCause.network,
        detail: 'This network\'s resolver returned no A record for '
            '$_kDnsCanaryHost, which has stable ones — nothing to compare.',
      );
    }

    final doh = await _resolveOverHttps(_kDnsCanaryHost);
    // Every branch below that is not a real comparison says so: an empty or
    // missing answer section is not a clean cross-check.
    if (doh == null) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.dns,
        name: name,
        cause: UnavailableCause.network,
        detail: '$canary correctly returned NXDOMAIN, but the '
            'DNS-over-HTTPS cross-check could not be reached from this '
            'network — answer consistency unknown.',
      );
    }
    if (doh.status != _kDnsRcodeNoError || doh.addresses.isEmpty) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.dns,
        name: name,
        cause: UnavailableCause.network,
        detail: 'DNS-over-HTTPS answered RCODE ${doh.status} with '
            '${doh.addresses.length} A records for $_kDnsCanaryHost, which '
            'has stable ones — the cross-check could not be completed, so '
            'nothing was compared.',
      );
    }

    final systemList = (systemAddrs.toList()..sort()).join(', ');
    final dohList = (doh.addresses.toList()..sort()).join(', ');

    if (systemAddrs.intersection(doh.addresses).isEmpty) {
      return SecurityCheckModel(
        kind: SecurityCheckKind.dns,
        name: name,
        status: SecurityCheckStatus.failed,
        detail: 'Answer mismatch for $_kDnsCanaryHost: this network resolved '
            'it to $systemList, DNS-over-HTTPS to $dohList. The two answer '
            'sets do not overlap.',
      );
    }

    return SecurityCheckModel(
      kind: SecurityCheckKind.dns,
      name: name,
      status: SecurityCheckStatus.passed,
      detail: '$canary correctly returned NXDOMAIN, and $_kDnsCanaryHost '
          'resolved to $systemList here against $dohList over '
          'DNS-over-HTTPS.',
    );
  }

  /// Resolves a name that cannot exist and reports which of the three things
  /// happened. A [SocketException] is the PASS case; a timeout is neither.
  Future<_NxProbe> _probeNxDomain(String canary) async {
    try {
      final answer = await InternetAddress.lookup(canary)
          .timeout(const Duration(milliseconds: _kLookupTimeoutMs));
      if (answer.isEmpty) {
        return const _NxProbe(_NxOutcome.nxdomain);
      }
      return _NxProbe(
        _NxOutcome.hijacked,
        addresses: answer.map((a) => a.address).toList(growable: false),
      );
    } on SocketException {
      // The correct behaviour: the name does not exist.
      return const _NxProbe(_NxOutcome.nxdomain);
    } on TimeoutException {
      return const _NxProbe(
        _NxOutcome.unknown,
        why: 'timed out after ${_kLookupTimeoutMs ~/ 1000}s',
      );
    } catch (e) {
      return _NxProbe(_NxOutcome.unknown, why: '$e');
    }
  }

  /// Asks Cloudflare the same A question over HTTPS. Returns null when the
  /// exchange itself could not be performed, so "no answer section" and "no
  /// answer at all" never collapse into the same empty set.
  ///
  /// The `accept: application/dns-json` header is mandatory — Cloudflare
  /// answers HTTP 400 without it.
  Future<_DohAnswer?> _resolveOverHttps(String host) async {
    try {
      final response = await http.get(
        Uri.parse('$_kDohUrl?name=$host&type=A'),
        headers: const {'accept': 'application/dns-json'},
      ).timeout(const Duration(milliseconds: _kProbeTimeoutMs));
      if (response.statusCode != 200) return null;

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final status = body['Status'];
      if (status is! int) return null;

      final answers = body['Answer'];
      final addresses = answers is List
          ? answers
              .whereType<Map<String, dynamic>>()
              // Type 1 is an A record; a CNAME (type 5) carries a hostname.
              .where((a) => a['type'] == 1)
              .map((a) => (a['data'] as String?) ?? '')
              .where((a) => a.isNotEmpty)
              .toSet()
          : <String>{};

      return _DohAnswer(status: status, addresses: addresses);
    } catch (_) {
      return null;
    }
  }

  String _randomLabel() {
    const chars = '0123456789abcdef';
    return List.generate(12, (_) => chars[_random.nextInt(chars.length)])
        .join();
  }

  // ---------------------------------------------------------------------
  // TLS certificate
  // ---------------------------------------------------------------------

  /// Inspects the certificate actually served to this device.
  ///
  /// `onBadCertificate` is deliberately left at its default (reject), so an
  /// interception proxy with an untrusted root raises [HandshakeException]
  /// instead of passing. dart:io exposes NO negotiated TLS version anywhere, so
  /// no version is claimed — `selectedProtocol` is the ALPN application
  /// protocol, not the TLS version.
  Future<SecurityCheckModel> checkTlsCertificate() async {
    const name = 'TLS Certificate';
    SecureSocket? socket;
    final sw = Stopwatch()..start();
    try {
      socket = await SecureSocket.connect(
        _kTlsHost,
        _kTlsPort,
        timeout: const Duration(milliseconds: _kConnectTimeoutMs),
      );
      sw.stop();

      final cert = socket.peerCertificate;
      final alpn = socket.selectedProtocol;
      if (cert == null) {
        return SecurityCheckModel.unavailable(
          kind: SecurityCheckKind.tls,
          name: name,
          cause: UnavailableCause.network,
          detail: 'Handshake with $_kTlsHost:$_kTlsPort succeeded in '
              '${sw.elapsedMilliseconds}ms but no peer certificate was '
              'exposed — nothing to verify.',
        );
      }

      final issuer = _commonNameOf(cert.issuer) ?? cert.issuer;
      final subject = _commonNameOf(cert.subject) ?? cert.subject;
      final expiry = cert.endValidity.toUtc();
      final daysLeft = expiry.difference(DateTime.now().toUtc()).inDays;

      if (daysLeft < 0) {
        return SecurityCheckModel(
          kind: SecurityCheckKind.tls,
          name: name,
          status: SecurityCheckStatus.failed,
          detail: 'Certificate for $subject expired '
              '${daysLeft.abs()} days ago (${_date(expiry)}), issuer $issuer.',
        );
      }

      return SecurityCheckModel(
        kind: SecurityCheckKind.tls,
        name: name,
        status: SecurityCheckStatus.passed,
        detail: 'Chain validated for $subject in ${sw.elapsedMilliseconds}ms. '
            'Issuer $issuer, valid ${_date(cert.startValidity.toUtc())} to '
            '${_date(expiry)} ($daysLeft days left)'
            '${alpn == null ? '' : ', ALPN $alpn'}.',
      );
    } on HandshakeException catch (e) {
      sw.stop();
      return SecurityCheckModel(
        kind: SecurityCheckKind.tls,
        name: name,
        status: SecurityCheckStatus.failed,
        detail: 'Certificate for $_kTlsHost was rejected: ${e.message}. '
            'Something on this network is presenting a certificate this '
            'device does not trust.',
      );
    } on TimeoutException {
      return const SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.tls,
        name: name,
        cause: UnavailableCause.network,
        detail: 'The TLS handshake with $_kTlsHost did not complete within '
            '${_kConnectTimeoutMs ~/ 1000}s on this network — certificate '
            'not verified.',
      );
    } on SocketException catch (e) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.tls,
        name: name,
        cause: UnavailableCause.network,
        detail: 'This network did not let the probe reach '
            '$_kTlsHost:$_kTlsPort (${e.message}) — certificate not verified.',
      );
    } catch (e) {
      return SecurityCheckModel.unavailable(
        kind: SecurityCheckKind.tls,
        name: name,
        cause: UnavailableCause.network,
        detail: 'Certificate inspection failed: $e — not verified.',
      );
    } finally {
      socket?.destroy();
    }
  }

  /// Pulls CN out of an OpenSSL one-line DN such as `/C=US/O=Foo/CN=bar`.
  /// There is no structured accessor on [X509Certificate].
  static String? _commonNameOf(String dn) {
    for (final part in dn.split('/')) {
      if (part.startsWith('CN=')) return part.substring(3);
    }
    return null;
  }

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  // ---------------------------------------------------------------------
  // Latency and jitter
  // ---------------------------------------------------------------------

  /// Measures TCP-connect round trips, never "ping": dart:io has no raw-socket
  /// API, so ICMP is impossible on both platforms.
  ///
  /// DNS resolution happens once, before the stopwatch, so name-lookup time is
  /// not folded into the figure. The first sample is discarded as warm-up, and
  /// a sample that timed out is excluded from the jitter rather than counted as
  /// 0ms. When nothing completed, [SecurityCheckModel.latencyMs] stays null so
  /// the scorer can tell "unreachable" from "slow". The loop also stops at
  /// [_kLatencyBudgetMs] so a dead path cannot eat the whole scan deadline.
  Future<SecurityCheckModel> checkLatency() async {
    const name = 'Latency';

    final InternetAddress target;
    try {
      final addrs = await InternetAddress.lookup(_kLatencyHost)
          .timeout(const Duration(milliseconds: _kLookupTimeoutMs));
      if (addrs.isEmpty) throw const SocketException('no addresses');
      target = addrs.first;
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
    var attempted = 0;
    var failedSamples = 0;
    for (var i = 0; i < _kLatencySamples; i++) {
      if (budget.elapsedMilliseconds >= _kLatencyBudgetMs) break;
      attempted++;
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
        if (i > 0) failedSamples++;
      } finally {
        socket?.destroy();
      }
    }
    budget.stop();

    if (samplesUs.isEmpty) {
      return SecurityCheckModel(
        kind: SecurityCheckKind.latency,
        name: name,
        status: SecurityCheckStatus.failed,
        detail: '${target.address}:$_kLatencyPort refused or timed out on all '
            '${attempted > 1 ? attempted - 1 : attempted} samples — the path '
            'is unreachable, so no latency figure exists.',
      );
    }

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
      detail: 'TCP handshake to ${target.address}:$_kLatencyPort over '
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
          .where((i) => _kVpnPrefixes
              .any((p) => i.name.toLowerCase().startsWith(p)))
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

  static bool _isRoutable(InternetAddress address) =>
      !address.isLoopback &&
      !address.isLinkLocal &&
      !address.address.toLowerCase().startsWith('fe80');
}
