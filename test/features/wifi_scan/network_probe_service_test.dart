import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:checkmywifi/features/wifi_scan/data/datasources/network_probe_service.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_check.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A lookup failure exactly as dart:io raises it: a [SocketException] that
/// carries getaddrinfo's code in its [OSError].
SocketException _lookupError(int code, [String message = 'lookup failed']) =>
    SocketException(
      "Failed host lookup: 'name'",
      osError: OSError(message, code),
    );

const _www = 'www.k3j9q2m7x1c8v5b0.com';
const _bare = 'p4z8w1n6r3t9y2u5.com';
const _pinnedHost = 'one.one.one.one';
const _published = <String>[
  '1.1.1.1',
  '1.0.0.1',
  '2606:4700:4700::1111',
  '2606:4700:4700::1001',
];

DnsLookup _nf(String name) => DnsLookup.notFound(name);
DnsLookup _down(String name) =>
    DnsLookup.failed(name, 'Temporary failure in name resolution, error 2');
DnsLookup _to(String name, List<String> addresses) =>
    DnsLookup.resolved(name, addresses);

TlsHostResult _host(TlsHostOutcome outcome, [String host = 'example.com']) =>
    TlsHostResult(host, outcome, '$host: ${outcome.name}.');

/// A hotel sign-in page in ISO-8859-1: "Willkommen! Bitte anmelden für WLAN."
/// The ü is the single byte 0xFC, which is not valid UTF-8 on its own.
final _latin1SignIn = Uint8List.fromList([
  ...'<html><body>Willkommen! Bitte anmelden f'.codeUnits,
  0xFC,
  ...'r WLAN.</body></html>'.codeUnits,
]);

/// Runs the real [NetworkProbeService.checkCaptivePortal] with [response]
/// standing in for the network, through package:http's own client override.
Future<PortalProbe> _probePortal(http.Response response) => http.runWithClient(
      () => NetworkProbeService().checkCaptivePortal(),
      () => MockClient((_) async => response),
    );

void main() {
  group('classifyLookupError', () {
    final cases = <({String label, Object error, DnsLookupOutcome expected})>[
      (
        label: 'EAI_NODATA 7 (Android bionic, Darwin) is name-not-found',
        error: _lookupError(7, 'No address associated with hostname'),
        expected: DnsLookupOutcome.notFound,
      ),
      (
        label: 'EAI_NONAME 8 (Darwin, bionic) is name-not-found',
        error: _lookupError(8, 'nodename nor servname provided, or not known'),
        expected: DnsLookupOutcome.notFound,
      ),
      (
        label: 'EAI_NONAME -2 (Linux glibc) is name-not-found',
        error: _lookupError(-2, 'Name or service not known'),
        expected: DnsLookupOutcome.notFound,
      ),
      (
        label: 'EAI_NODATA -5 (Linux glibc) is name-not-found',
        error: _lookupError(-5, 'No address associated with hostname'),
        expected: DnsLookupOutcome.notFound,
      ),
      (
        label: 'EAI_AGAIN 2 means the resolver failed',
        error: _lookupError(2, 'Try again'),
        expected: DnsLookupOutcome.failed,
      ),
      (
        label: 'EAI_FAIL 4 (SERVFAIL, REFUSED) means the resolver failed',
        error: _lookupError(4, 'Non-recoverable failure in name resolution'),
        expected: DnsLookupOutcome.failed,
      ),
      (
        label: 'Android resolver timeout 255 means the resolver failed',
        error: _lookupError(255),
        expected: DnsLookupOutcome.failed,
      ),
      (
        label: 'EAI_AGAIN -3 (Linux glibc) means the resolver failed',
        error: _lookupError(-3, 'Temporary failure in name resolution'),
        expected: DnsLookupOutcome.failed,
      ),
      (
        label: 'a SocketException without an OS error is not name-not-found',
        error: const SocketException('Failed host lookup'),
        expected: DnsLookupOutcome.failed,
      ),
      (
        label: 'a timeout is not name-not-found',
        error: TimeoutException('lookup'),
        expected: DnsLookupOutcome.failed,
      ),
      (
        label: 'any other error is not name-not-found',
        error: ArgumentError('bad host'),
        expected: DnsLookupOutcome.failed,
      ),
    ];
    for (final c in cases) {
      test(c.label, () {
        expect(NetworkProbeService.classifyLookupError(c.error), c.expected);
      });
    }
  });

  group('canaryNames', () {
    test('primary is www.<16 chars>.com, secondary <16 chars>.com', () {
      final names = NetworkProbeService.canaryNames(Random(7));
      expect(names.primary, matches(RegExp(r'^www\.[a-z0-9]{16}\.com$')));
      expect(names.secondary, matches(RegExp(r'^[a-z0-9]{16}\.com$')));
    });

    test('the two canaries use independent labels', () {
      final names = NetworkProbeService.canaryNames(Random(7));
      expect(names.primary.substring(4), isNot(names.secondary));
    });

    test('every run draws fresh labels', () {
      final random = Random(7);
      final first = NetworkProbeService.canaryNames(random);
      final second = NetworkProbeService.canaryNames(random);
      expect(second.primary, isNot(first.primary));
      expect(second.secondary, isNot(first.secondary));
    });
  });

  group('classifyPinnedAnswer', () {
    final cases = <({String label, DnsLookup lookup, PinnedAnswer? expected})>[
      (
        label: 'all four published addresses',
        lookup: _to(_pinnedHost, _published),
        expected: PinnedAnswer.expected,
      ),
      (
        label: 'a subset of the published addresses (IPv4 only)',
        lookup: _to(_pinnedHost, ['1.0.0.1', '1.1.1.1']),
        expected: PinnedAnswer.expected,
      ),
      (
        label: 'a published IPv6 address spelled out in full',
        lookup: _to(_pinnedHost, ['2606:4700:4700:0:0:0:0:1111']),
        expected: PinnedAnswer.expected,
      ),
      (
        label: 'a sinkhole instead of the real addresses',
        lookup: _to(_pinnedHost, ['0.0.0.0']),
        expected: PinnedAnswer.filtered,
      ),
      (
        label: 'loopback instead of the real addresses is filtered',
        lookup: _to(_pinnedHost, ['127.0.0.1']),
        expected: PinnedAnswer.filtered,
      ),
      (
        label: 'the IPv6 unspecified and loopback addresses are filtered',
        lookup: _to(_pinnedHost, ['::', '::1']),
        expected: PinnedAnswer.filtered,
      ),
      (
        label: 'a sinkhole next to a published address is filtered',
        lookup: _to(_pinnedHost, ['1.1.1.1', '0.0.0.0']),
        expected: PinnedAnswer.filtered,
      ),
      (
        label: 'a home-router address points to a device on this network',
        lookup: _to(_pinnedHost, ['192.168.1.66']),
        expected: PinnedAnswer.localDevice,
      ),
      (
        label: 'a private address next to a published one points to this '
            'network',
        lookup: _to(_pinnedHost, ['1.1.1.1', '10.0.0.1']),
        expected: PinnedAnswer.localDevice,
      ),
      (
        label: 'a sinkhole plus a private address points to this network',
        lookup: _to(_pinnedHost, ['0.0.0.0', '192.168.1.66']),
        expected: PinnedAnswer.localDevice,
      ),
      (
        label: 'a carrier-grade NAT address points to this network',
        lookup: _to(_pinnedHost, ['100.64.0.53']),
        expected: PinnedAnswer.localDevice,
      ),
      (
        label: 'an IPv4 link-local address points to this network',
        lookup: _to(_pinnedHost, ['169.254.10.1']),
        expected: PinnedAnswer.localDevice,
      ),
      (
        label: 'an IPv6 link-local address points to this network',
        lookup: _to(_pinnedHost, ['fe80::1']),
        expected: PinnedAnswer.localDevice,
      ),
      (
        label: 'an IPv6 unique-local address points to this network',
        lookup: _to(_pinnedHost, ['fd00::53']),
        expected: PinnedAnswer.localDevice,
      ),
      (
        label: 'a private address plus a public stranger is redirection',
        lookup: _to(_pinnedHost, ['192.168.1.66', '203.0.113.9']),
        expected: PinnedAnswer.redirected,
      ),
      (
        label: 'a public address that is not published',
        lookup: _to(_pinnedHost, ['203.0.113.9']),
        expected: PinnedAnswer.redirected,
      ),
      (
        label: 'a public stranger next to a published address',
        lookup: _to(_pinnedHost, ['1.1.1.1', '203.0.113.9']),
        expected: PinnedAnswer.redirected,
      ),
      (
        label: 'a sinkhole plus a public stranger is redirection',
        lookup: _to(_pinnedHost, ['0.0.0.0', '203.0.113.9']),
        expected: PinnedAnswer.redirected,
      ),
      // An AAAA answer can carry an IPv4-mapped address; a connection to it
      // reaches the IPv4 host inside, so it is judged as that host.
      (
        label: 'a published address in IPv4-mapped form is expected',
        lookup: _to(_pinnedHost, ['::ffff:1.1.1.1']),
        expected: PinnedAnswer.expected,
      ),
      (
        label: 'mapped loopback and unspecified addresses are filtered',
        lookup: _to(_pinnedHost, ['::ffff:127.0.0.1', '::ffff:0.0.0.0']),
        expected: PinnedAnswer.filtered,
      ),
      (
        label: 'a mapped home-router address points to this network',
        lookup: _to(_pinnedHost, ['::ffff:192.168.1.66']),
        expected: PinnedAnswer.localDevice,
      ),
      (
        label: 'a mapped public stranger is redirection',
        lookup: _to(_pinnedHost, ['::ffff:203.0.113.9']),
        expected: PinnedAnswer.redirected,
      ),
      (
        label: 'a lookup that failed has no answer to judge',
        lookup: _down(_pinnedHost),
        expected: null,
      ),
      (
        label: 'a name reported as not existing has no answer to judge',
        lookup: _nf(_pinnedHost),
        expected: null,
      ),
      (
        label: 'an empty answer has nothing to judge',
        lookup: _to(_pinnedHost, const []),
        expected: null,
      ),
    ];
    for (final c in cases) {
      test(c.label, () {
        expect(NetworkProbeService.classifyPinnedAnswer(c.lookup), c.expected);
      });
    }
  });

  group('summariseDns', () {
    final cases = <({
      String label,
      List<DnsLookup> canaries,
      DnsLookup pinned,
      SecurityCheckStatus status,
      FindingSeverity? severity,
      UnavailableCause? cause,
      List<String> mentions,
    })>[
      (
        label: 'both canaries absent and only published addresses: passed',
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, _published),
        status: SecurityCheckStatus.passed,
        severity: null,
        cause: null,
        mentions: [_www, _bare, '1.1.1.1', 'published'],
      ),
      (
        label: 'IPv4-only published answer still passes',
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, ['1.1.1.1', '1.0.0.1']),
        status: SecurityCheckStatus.passed,
        severity: null,
        cause: null,
        mentions: ['1.1.1.1, 1.0.0.1'],
      ),
      (
        label: 'www canary resolves: NXDOMAIN rewriting, warning',
        canaries: [_to(_www, ['92.242.132.24']), _nf(_bare)],
        pinned: _to(_pinnedHost, _published),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: [
          '$_www → 92.242.132.24',
          'invents answers',
          '$_bare returned no address',
        ],
      ),
      (
        label: 'only the bare canary resolves: still a warning',
        canaries: [_nf(_www), _to(_bare, ['198.105.244.11'])],
        pinned: _to(_pinnedHost, _published),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: ['$_bare → 198.105.244.11'],
      ),
      (
        label: 'a canary resolving to a private address is still invented',
        canaries: [_to(_www, ['192.168.1.1']), _to(_bare, ['192.168.1.1'])],
        pinned: _to(_pinnedHost, _published),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: ['$_www → 192.168.1.1'],
      ),
      (
        label: 'pinned name sinkholed: the network filters DNS, warning',
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, ['0.0.0.0']),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: ['0.0.0.0', 'filters DNS'],
      ),
      (
        label: 'pinned name answered with loopback: filters DNS, warning',
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, ['127.0.0.1']),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: ['127.0.0.1', 'unspecified or loopback', 'filters DNS'],
      ),
      (
        label: 'pinned name answered with a home-router address: a device on '
            'this network, warning',
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, ['192.168.1.66']),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: [
          '192.168.1.66 is not among',
          'points to a device on this network',
          'block page',
          'a device intercepting lookups looks the same',
        ],
      ),
      (
        label: 'a private address next to the published ones: a device on '
            'this network, warning',
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, ['1.1.1.1', '10.0.0.1']),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: ['10.0.0.1 is not among', 'a device on this network'],
      ),
      (
        label: 'a sinkhole plus a private address: a device on this network, '
            'warning',
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, ['0.0.0.0', '192.168.1.66']),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: ['0.0.0.0, 192.168.1.66 are not among', 'a device on this'],
      ),
      (
        label: 'a private address plus a public stranger: critical',
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, ['192.168.1.66', '203.0.113.9']),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.critical,
        cause: null,
        mentions: ['192.168.1.66, 203.0.113.9 are not among', 'different server'],
      ),
      (
        label: 'invented canary and a local pinned answer: warning',
        canaries: [_to(_www, ['92.242.132.24']), _nf(_bare)],
        pinned: _to(_pinnedHost, ['192.168.1.66']),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: ['a device on this network', '$_www → 92.242.132.24'],
      ),
      (
        label: 'pinned name answered with a public stranger: critical',
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, ['203.0.113.9']),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.critical,
        cause: null,
        mentions: ['203.0.113.9', 'different server'],
      ),
      (
        label: 'a stranger next to the published addresses: critical',
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, ['1.1.1.1', '203.0.113.9']),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.critical,
        cause: null,
        mentions: ['203.0.113.9 is not among'],
      ),
      (
        label: 'invented canary and redirected name: critical wins',
        canaries: [_to(_www, ['92.242.132.24']), _nf(_bare)],
        pinned: _to(_pinnedHost, ['203.0.113.9']),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.critical,
        cause: null,
        mentions: ['203.0.113.9', '$_www → 92.242.132.24'],
      ),
      (
        label: 'invented canary while the pinned lookup failed: still failed',
        canaries: [_to(_www, ['92.242.132.24']), _nf(_bare)],
        pinned: _down(_pinnedHost),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: ['$_www → 92.242.132.24', 'could not be resolved'],
      ),
      (
        label: 'filtered pinned name while a canary failed: still failed',
        canaries: [_down(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, ['0.0.0.0']),
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: ['0.0.0.0', '$_www got no answer'],
      ),
      (
        label: 'canaries absent but the real name failed: unavailable',
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _down(_pinnedHost),
        status: SecurityCheckStatus.unavailable,
        severity: null,
        cause: UnavailableCause.network,
        mentions: ['answers nothing', 'Temporary failure'],
      ),
      (
        label: 'real name reported as not existing: unavailable',
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _nf(_pinnedHost),
        status: SecurityCheckStatus.unavailable,
        severity: null,
        cause: UnavailableCause.network,
        mentions: ['reported as not existing'],
      ),
      (
        label: 'empty answer for the real name: unavailable',
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, const []),
        status: SecurityCheckStatus.unavailable,
        severity: null,
        cause: UnavailableCause.network,
        mentions: ['empty answer'],
      ),
      (
        label: 'a canary the resolver failed on: unavailable, not passed',
        canaries: [_down(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, _published),
        status: SecurityCheckStatus.unavailable,
        severity: null,
        cause: UnavailableCause.network,
        mentions: ['$_www got no answer', '$_bare returned no address'],
      ),
      (
        label: 'both legs failed: unavailable, both gaps named',
        canaries: [_down(_www), _down(_bare)],
        pinned: _down(_pinnedHost),
        status: SecurityCheckStatus.unavailable,
        severity: null,
        cause: UnavailableCause.network,
        mentions: ['could not be ruled out', 'could not be checked'],
      ),
      (
        label: 'no canaries at all: never passed',
        canaries: const [],
        pinned: _to(_pinnedHost, _published),
        status: SecurityCheckStatus.unavailable,
        severity: null,
        cause: UnavailableCause.network,
        mentions: ['could not be ruled out'],
      ),
    ];
    for (final c in cases) {
      test(c.label, () {
        final check = NetworkProbeService.summariseDns(
          canaries: c.canaries,
          pinned: c.pinned,
        );
        expect(check.kind, SecurityCheckKind.dns);
        expect(check.name, 'DNS Integrity');
        expect(check.status, c.status);
        expect(check.severity, c.severity);
        expect(check.cause, c.cause);
        for (final mention in c.mentions) {
          expect(check.detail, contains(mention));
        }
      });
    }

    test('a local answer leads the detail and never reads as plain filtering',
        () {
      final check = NetworkProbeService.summariseDns(
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, ['192.168.1.66']),
      );
      expect(check.detail, startsWith('$_pinnedHost resolved to 192.168.1.66'));
      expect(check.detail, isNot(contains('filters DNS')));
      expect(check.detail, isNot(contains('rather than sending lookups')));
    });

    // The answer shows where the name points, not where lookups went: a
    // resolver that sinkholes this name can still be a hijacking one.
    test('a sinkholed answer claims nothing about where lookups were sent',
        () {
      final check = NetworkProbeService.summariseDns(
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, ['0.0.0.0']),
      );
      expect(check.severity, FindingSeverity.warning);
      expect(check.detail, contains('lead nowhere'));
      expect(check.detail, isNot(contains('sending lookups')));
    });

    test('a mapped home-router answer is a warning, not redirection', () {
      final check = NetworkProbeService.summariseDns(
        canaries: [_nf(_www), _nf(_bare)],
        pinned: _to(_pinnedHost, ['::ffff:192.168.1.66']),
      );
      expect(check.severity, FindingSeverity.warning);
      expect(check.detail, contains('points to a device on this network'));
    });
  });

  group('isFilteringAddress', () {
    // Only an answer that leads to no other device is filtering. A private
    // or other local address can be a real device on this network, so it is
    // isLocalAddress's, not this.
    final cases = <({String address, bool expected})>[
      (address: '0.0.0.0', expected: true),
      (address: '0.1.2.3', expected: true),
      (address: '127.0.0.1', expected: true),
      (address: '127.255.255.254', expected: true),
      (address: '::', expected: true),
      (address: '::1', expected: true),
      (address: '10.1.2.3', expected: false),
      (address: '172.16.0.1', expected: false),
      (address: '172.31.255.255', expected: false),
      (address: '192.168.0.1', expected: false),
      (address: '100.64.0.1', expected: false),
      (address: '100.127.255.254', expected: false),
      (address: '169.254.1.1', expected: false),
      (address: 'fe80::1', expected: false),
      (address: 'fd12:3456::1', expected: false),
      (address: 'fc00::1', expected: false),
      (address: '1.1.1.1', expected: false),
      (address: '8.8.8.8', expected: false),
      (address: '172.15.255.255', expected: false),
      (address: '172.32.0.1', expected: false),
      (address: '100.63.255.255', expected: false),
      (address: '100.128.0.1', expected: false),
      (address: '203.0.113.9', expected: false),
      (address: '2606:4700:4700::1111', expected: false),
      (address: 'not an address', expected: false),
      // IPv4-mapped forms are judged as the IPv4 host inside them.
      (address: '::ffff:0.0.0.0', expected: true),
      (address: '::ffff:127.0.0.1', expected: true),
      (address: '::ffff:192.168.1.66', expected: false),
      (address: '::ffff:203.0.113.9', expected: false),
      // Not mapped: the ffff sits in the wrong place.
      (address: '::ffff:0:7f00:1', expected: false),
    ];
    for (final c in cases) {
      test('${c.address} -> ${c.expected}', () {
        expect(NetworkProbeService.isFilteringAddress(c.address), c.expected);
      });
    }
  });

  group('isLocalAddress', () {
    final cases = <({String address, bool expected})>[
      (address: '10.1.2.3', expected: true),
      (address: '172.16.0.1', expected: true),
      (address: '172.31.255.255', expected: true),
      (address: '192.168.1.66', expected: true),
      (address: '100.64.0.1', expected: true),
      (address: '100.127.255.254', expected: true),
      (address: '169.254.1.1', expected: true),
      (address: 'fe80::1', expected: true),
      // Top of fe80::/10, which dart:io's own isLinkLocal misses.
      (address: 'febf::1', expected: true),
      (address: 'fd12:3456::1', expected: true),
      (address: 'fc00::1', expected: true),
      (address: '0.0.0.0', expected: false),
      (address: '127.0.0.1', expected: false),
      (address: '::', expected: false),
      (address: '::1', expected: false),
      (address: '1.1.1.1', expected: false),
      (address: '172.15.255.255', expected: false),
      (address: '172.32.0.1', expected: false),
      (address: '192.169.0.1', expected: false),
      (address: '100.63.255.255', expected: false),
      (address: '100.128.0.1', expected: false),
      (address: '169.253.1.1', expected: false),
      // Just past fe80::/10, which dart:io's own isLinkLocal takes in.
      (address: 'fec0::1', expected: false),
      (address: 'fe00::1', expected: false),
      (address: '203.0.113.9', expected: false),
      (address: '2606:4700:4700::1111', expected: false),
      (address: 'not an address', expected: false),
      // IPv4-mapped forms are judged as the IPv4 host inside them.
      (address: '::ffff:192.168.1.66', expected: true),
      (address: '::ffff:10.0.0.1', expected: true),
      (address: '::ffff:100.64.0.1', expected: true),
      (address: '::ffff:127.0.0.1', expected: false),
      (address: '::ffff:203.0.113.9', expected: false),
    ];
    for (final c in cases) {
      test('${c.address} -> ${c.expected}', () {
        expect(NetworkProbeService.isLocalAddress(c.address), c.expected);
      });
    }
  });

  group('classifyDowngrade', () {
    const host = 'github.com';
    final cases = <(String, int, String?, DowngradeOutcome)>[
      ('the site\'s own redirect', 301, 'https://github.com/',
          DowngradeOutcome.redirected),
      ('a temporary or permanent redirect alike', 308, 'https://github.com/',
          DowngradeOutcome.redirected),
      ('host and scheme in any case', 302, 'HTTPS://GitHub.com/x?y=1',
          DowngradeOutcome.redirected),
      ('a page served in the site\'s place', 200, null,
          DowngradeOutcome.answeredInPlace),
      ('a block page', 403, null, DowngradeOutcome.answeredInPlace),
      ('a proxy that wants a sign-in', 407, null,
          DowngradeOutcome.answeredInPlace),
      ('a redirect that stays on plain HTTP', 301, 'http://github.com/',
          DowngradeOutcome.answeredInPlace),
      ('a redirect to another host', 302, 'https://login.example.net/',
          DowngradeOutcome.answeredInPlace),
      ('a lookalike host that only starts the same', 301,
          'https://github.com.example.net/', DowngradeOutcome.answeredInPlace),
      ('a relative redirect', 302, '/login', DowngradeOutcome.answeredInPlace),
      ('a redirect with no Location', 301, null,
          DowngradeOutcome.answeredInPlace),
      ('a Location on a 200', 200, 'https://github.com/',
          DowngradeOutcome.answeredInPlace),
      ('a server error', 503, null, DowngradeOutcome.unreachable),
      ('a rate limit', 429, null, DowngradeOutcome.unreachable),
    ];

    for (final (label, status, location, expected) in cases) {
      test('$label is ${expected.name}', () {
        expect(
            NetworkProbeService.classifyDowngrade(host, status, location),
            expected);
      });
    }
  });

  group('summariseDowngrade', () {
    DowngradeHostResult host(String name, DowngradeOutcome outcome) =>
        DowngradeHostResult(name, outcome, '$name: ${outcome.name}.');

    SecurityCheck summarise(List<DowngradeOutcome> outcomes) =>
        NetworkProbeService.summariseDowngrade([
          for (var i = 0; i < outcomes.length; i++) host('site$i', outcomes[i]),
        ]);

    const redirected = DowngradeOutcome.redirected;
    const inPlace = DowngradeOutcome.answeredInPlace;
    const unreachable = DowngradeOutcome.unreachable;

    test('every site sent its own redirect: passed', () {
      final check = summarise([redirected, redirected]);

      expect(check.kind, SecurityCheckKind.httpsDowngrade);
      expect(check.status, SecurityCheckStatus.passed);
      expect(check.detail, contains('site0: redirected.'));
    });

    test('one site unreachable beside one redirect is still a pass', () {
      expect(summarise([redirected, unreachable]).status,
          SecurityCheckStatus.passed);
    });

    test('every site that answered was answered in its place: a warning', () {
      for (final outcomes in [
        [inPlace, inPlace],
        [inPlace, unreachable],
      ]) {
        final check = summarise(outcomes);

        expect(check.status, SecurityCheckStatus.failed, reason: '$outcomes');
        expect(check.severity, FindingSeverity.warning, reason: '$outcomes');
        expect(check.detail, contains('site0: answeredInPlace.'));
      }
    });

    test('one of each is not a finding and not a clean result', () {
      final check = summarise([inPlace, redirected]);

      expect(check.status, SecurityCheckStatus.unavailable);
      expect(check.cause, UnavailableCause.network);
      expect(check.detail, contains('filter'));
    });

    test('no answer at all is unavailable, never a pass', () {
      for (final outcomes in [
        [unreachable, unreachable],
        <DowngradeOutcome>[],
      ]) {
        final check = summarise(outcomes);

        expect(check.status, SecurityCheckStatus.unavailable,
            reason: '$outcomes');
        expect(check.cause, UnavailableCause.network, reason: '$outcomes');
      }
    });
  });

  group('askOverHttp', () {
    Future<DowngradeHostResult> ask(MockClientHandler handler) =>
        NetworkProbeService.askOverHttp(MockClient(handler), 'github.com');

    test('asks plain HTTP for the site root and does not follow redirects',
        () async {
      late http.BaseRequest seen;
      final result = await ask((request) async {
        seen = request;
        return http.Response('', 301,
            headers: {'location': 'https://github.com/'});
      });

      expect(seen.url, Uri.parse('http://github.com/'));
      expect(seen.method, 'GET');
      expect(seen.followRedirects, isFalse);
      expect(result.outcome, DowngradeOutcome.redirected);
      expect(result.detail, contains('github.com'));
    });

    test('a page in the site\'s place is reported with its status', () async {
      final result =
          await ask((_) async => http.Response('<html>hello</html>', 200));

      expect(result.outcome, DowngradeOutcome.answeredInPlace);
      expect(result.detail, contains('HTTP 200'));
    });

    test('a redirect elsewhere names where it pointed', () async {
      final result = await ask((_) async => http.Response('', 302,
          headers: {'location': 'http://portal.example.net/login'}));

      expect(result.outcome, DowngradeOutcome.answeredInPlace);
      expect(result.detail, contains('http://portal.example.net/login'));
    });

    test('a connection that fails is unreachable, not a finding', () async {
      final result = await ask(
          (_) async => throw const SocketException('Connection refused'));

      expect(result.outcome, DowngradeOutcome.unreachable);
      expect(result.detail, contains('Connection refused'));
    });
  });

  group('classifyTlsFailure', () {
    final now = DateTime.utc(2026, 12, 11, 12);
    PresentedCertificate cert({DateTime? from, DateTime? until}) =>
        PresentedCertificate(
          subject: 'example.com',
          issuer: 'FortiGate CA (Fortinet)',
          notBefore: from,
          notAfter: until,
        );

    final cases = <({
      String label,
      PresentedCertificate? presented,
      TlsHostOutcome expected,
    })>[
      (
        label: 'no certificate captured is unreachable, never rejected',
        presented: null,
        expected: TlsHostOutcome.unreachable,
      ),
      (
        label: 'a certificate valid by this clock was rejected',
        presented: cert(
          from: DateTime.utc(2026, 11, 1),
          until: DateTime.utc(2027, 2, 1),
        ),
        expected: TlsHostOutcome.rejected,
      ),
      (
        label: 'clock before the start of validity is clock-suspect',
        presented: cert(
          from: DateTime.utc(2026, 12, 11, 13),
          until: DateTime.utc(2027, 3, 1),
        ),
        expected: TlsHostOutcome.clockSuspect,
      ),
      (
        label: 'clock after the end of validity is clock-suspect',
        presented: cert(
          from: DateTime.utc(2015, 4, 9),
          until: DateTime.utc(2015, 4, 12),
        ),
        expected: TlsHostOutcome.clockSuspect,
      ),
      (
        label: 'validity dates in another time zone compare as instants',
        presented: cert(
          from: DateTime.utc(2026, 11, 1).toLocal(),
          until: DateTime.utc(2027, 2, 1).toLocal(),
        ),
        expected: TlsHostOutcome.rejected,
      ),
      (
        label: 'unreadable validity dates cannot blame the clock',
        presented: cert(),
        expected: TlsHostOutcome.rejected,
      ),
    ];
    for (final c in cases) {
      test(c.label, () {
        expect(
          NetworkProbeService.classifyTlsFailure(c.presented, now),
          c.expected,
        );
      });
    }
  });

  group('summariseTls', () {
    const v = TlsHostOutcome.verified;
    const r = TlsHostOutcome.rejected;
    const k = TlsHostOutcome.clockSuspect;
    const u = TlsHostOutcome.unreachable;

    final cases = <({
      String label,
      List<TlsHostOutcome> hosts,
      SecurityCheckStatus status,
      FindingSeverity? severity,
      UnavailableCause? cause,
      String mention,
    })>[
      (
        label: 'every host verified: passed',
        hosts: [v, v],
        status: SecurityCheckStatus.passed,
        severity: null,
        cause: null,
        mention: 'verified by this device',
      ),
      (
        label: 'verified plus unreachable: passed on what arrived',
        hosts: [v, u],
        status: SecurityCheckStatus.passed,
        severity: null,
        cause: null,
        mention: 'verified by this device',
      ),
      (
        label: 'every reachable host rejected: critical',
        hosts: [r, r],
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.critical,
        cause: null,
        mention: 'intercepting',
      ),
      (
        label: 'one rejected, one unreachable: critical',
        hosts: [r, u],
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.critical,
        cause: null,
        mention: 'intercepting',
      ),
      (
        label: 'one verified, one rejected: warning',
        hosts: [v, r],
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mention: 'Some sites verified',
      ),
      (
        label: 'one verified, one clock-suspect: warning, not the clock',
        hosts: [v, k],
        status: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mention: 'out-of-date certificate',
      ),
      (
        label: 'every host clock-suspect: unavailable, device',
        hosts: [k, k],
        status: SecurityCheckStatus.unavailable,
        severity: null,
        cause: UnavailableCause.device,
        mention: 'date and time to automatic',
      ),
      (
        label: 'clock-suspect plus unreachable: unavailable, device',
        hosts: [k, u],
        status: SecurityCheckStatus.unavailable,
        severity: null,
        cause: UnavailableCause.device,
        mention: 'date and time to automatic',
      ),
      (
        label: 'clock-suspect plus rejected, none verified: device',
        hosts: [k, r],
        status: SecurityCheckStatus.unavailable,
        severity: null,
        cause: UnavailableCause.device,
        mention: 'date and time to automatic',
      ),
      (
        label: 'nothing reachable: unavailable, network',
        hosts: [u, u],
        status: SecurityCheckStatus.unavailable,
        severity: null,
        cause: UnavailableCause.network,
        mention: 'No site completed a handshake',
      ),
      (
        label: 'no hosts at all: unavailable, network',
        hosts: const [],
        status: SecurityCheckStatus.unavailable,
        severity: null,
        cause: UnavailableCause.network,
        mention: 'No site completed a handshake',
      ),
    ];
    for (final c in cases) {
      test(c.label, () {
        final results = [
          for (var i = 0; i < c.hosts.length; i++)
            _host(c.hosts[i], i == 0 ? 'example.com' : 'www.google.com'),
        ];
        final check = NetworkProbeService.summariseTls(results, isIos: false);
        expect(check.kind, SecurityCheckKind.tls);
        expect(check.name, 'TLS Certificate');
        expect(check.status, c.status);
        expect(check.severity, c.severity);
        expect(check.cause, c.cause);
        expect(check.detail, contains(c.mention));
        // What each host showed is always part of the detail.
        for (final result in results) {
          expect(check.detail, contains(result.detail));
        }
      });
    }

    test('a pass on iPhone warns that a user-trusted authority passes too',
        () {
      final ios = NetworkProbeService.summariseTls(
        [_host(TlsHostOutcome.verified)],
        isIos: true,
      );
      final android = NetworkProbeService.summariseTls(
        [_host(TlsHostOutcome.verified)],
        isIos: false,
      );
      expect(ios.detail, contains('installed and trusted yourself'));
      expect(android.detail, isNot(contains('installed and trusted')));
    });

    test('a critical result on Android names user-installed authorities', () {
      final android = NetworkProbeService.summariseTls(
        [_host(TlsHostOutcome.rejected)],
        isIos: false,
      );
      final ios = NetworkProbeService.summariseTls(
        [_host(TlsHostOutcome.rejected)],
        isIos: true,
      );
      expect(android.detail, contains('installed on the phone itself'));
      expect(ios.detail, isNot(contains('installed on the phone itself')));
    });
  });

  group('isPortalAnswer', () {
    // Android's NetworkMonitor rule for 2xx and 3xx, plus 511 and 407, which
    // hold back access until someone signs in. Any other 4xx or 5xx says
    // nothing about a portal either way, so it is not a portal answer.
    const cases = <({int code, int bodyLength, bool portal, String why})>[
      (code: 302, bodyLength: 0, portal: true, why: 'redirect to a login page'),
      (code: 301, bodyLength: 120, portal: true, why: 'permanent redirect'),
      (code: 200, bodyLength: 2048, portal: true, why: 'a sign-in page served in place'),
      (code: 200, bodyLength: 5, portal: true, why: 'five bytes is past the threshold'),
      (code: 200, bodyLength: 4, portal: false, why: 'four bytes or fewer is a broken path'),
      (code: 200, bodyLength: 0, portal: false, why: 'empty 200 is a broken path'),
      (code: 204, bodyLength: 0, portal: true, why: 'iOS expects 200, so a 204 there is foreign'),
      (code: 399, bodyLength: 0, portal: true, why: 'top of the redirect range'),
      (code: 511, bodyLength: 0, portal: true, why: 'RFC 6585 Network Authentication Required'),
      (code: 511, bodyLength: 1500, portal: true, why: 'a sign-in page sent with 511'),
      (code: 407, bodyLength: 0, portal: true, why: 'a proxy on the path asks for credentials'),
      (code: 403, bodyLength: 900, portal: false, why: 'a refusal says nothing about a portal'),
      (code: 404, bodyLength: 0, portal: false, why: 'not found says nothing about a portal'),
      (code: 500, bodyLength: 0, portal: false, why: 'a server error says nothing about a portal'),
      (code: 503, bodyLength: 300, portal: false, why: 'unavailable says nothing about a portal'),
      (code: 199, bodyLength: 0, portal: false, why: 'informational range'),
    ];
    for (final c in cases) {
      test(
          '${c.code} with ${c.bodyLength} bytes is '
          '${c.portal ? 'a portal answer' : 'not a portal answer'}: ${c.why}',
          () {
        expect(NetworkProbeService.isPortalAnswer(c.code, c.bodyLength),
            c.portal);
      });
    }
  });

  group('summarisePortal', () {
    const appleSuccess =
        '<HTML><HEAD><TITLE>Success</TITLE></HEAD><BODY>Success</BODY></HTML>';
    const forbidden = '<html>Forbidden</html>';

    final cases = <({
      String label,
      bool isIos,
      int status,
      List<int> body,
      Map<String, String> headers,
      SecurityCheckStatus result,
      FindingSeverity? severity,
      UnavailableCause? cause,
      List<String> mentions,
    })>[
      (
        label: 'Android: a 200 sign-in page in ISO-8859-1 is a portal, warning',
        isIos: false,
        status: 200,
        body: _latin1SignIn,
        headers: const {},
        result: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: [
          'got 200 with ${_latin1SignIn.length} bytes of body',
          'captive portal or proxy present',
        ],
      ),
      (
        label: 'Android: three characters in six UTF-8 bytes count as six '
            'bytes, so a portal',
        isIos: false,
        status: 200,
        body: utf8.encode('ééé'),
        headers: const {},
        result: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: ['got 200 with 6 bytes of body'],
      ),
      (
        label: 'Android: a 200 of four bytes is unavailable, a portal '
            'undetermined',
        isIos: false,
        status: 200,
        body: ascii.encode('ok\r\n'),
        headers: const {},
        result: SecurityCheckStatus.unavailable,
        severity: null,
        cause: UnavailableCause.network,
        mentions: ['got 200 with 4 bytes of body', 'could not be determined'],
      ),
      (
        label: 'Android: 511 means the network requires a sign-in, warning',
        isIos: false,
        status: 511,
        body: const [],
        headers: const {},
        result: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: [
          'got 511 (Network Authentication Required) with 0 bytes of body',
          'this network requires a sign-in before it gives access',
        ],
      ),
      (
        label: 'iOS: 511 means the network requires a sign-in, warning',
        isIos: true,
        status: 511,
        body: _latin1SignIn,
        headers: const {},
        result: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: [
          'Expected HTTP 200 from captive.apple.com, got 511',
          'requires a sign-in before it gives access',
        ],
      ),
      (
        label: 'Android: 407 means the network requires proxy '
            'authentication, warning',
        isIos: false,
        status: 407,
        body: const [],
        headers: const {},
        result: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: [
          'got 407 (Proxy Authentication Required)',
          'this network requires proxy authentication before it gives access',
        ],
      ),
      (
        label: 'Android: 503 is unavailable and leaves a portal undetermined',
        isIos: false,
        status: 503,
        body: List.filled(300, 0x20),
        headers: const {},
        result: SecurityCheckStatus.unavailable,
        severity: null,
        cause: UnavailableCause.network,
        mentions: [
          'Expected HTTP 204 from connectivitycheck.gstatic.com, got 503 with '
              '300 bytes of body',
          'Whether a sign-in page is in the way could not be determined',
        ],
      ),
      (
        label: 'Android: 403 is unavailable and leaves a portal undetermined',
        isIos: false,
        status: 403,
        body: ascii.encode(forbidden),
        headers: const {},
        result: SecurityCheckStatus.unavailable,
        severity: null,
        cause: UnavailableCause.network,
        mentions: [
          'got 403 with ${forbidden.length} bytes of body',
          'could not be determined',
        ],
      ),
      (
        label: 'Android: a 204 with a body was injected, counted in bytes',
        isIos: false,
        status: 204,
        body: utf8.encode('é'),
        headers: const {},
        result: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: ['injected (2 bytes, expected none)'],
      ),
      (
        label: 'Android: an empty 204 passes',
        isIos: false,
        status: 204,
        body: const [],
        headers: const {},
        result: SecurityCheckStatus.passed,
        severity: null,
        cause: null,
        mentions: [
          'HTTP 204 with 0 bytes from connectivitycheck.gstatic.com in 42ms',
        ],
      ),
      (
        label: 'iOS: a 200 sign-in page in ISO-8859-1 was injected, warning',
        isIos: true,
        status: 200,
        body: _latin1SignIn,
        headers: const {},
        result: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: [
          'injected (${_latin1SignIn.length} bytes, expected "Success")',
        ],
      ),
      (
        label: 'iOS: "Success" is found in a body that is not valid UTF-8',
        isIos: true,
        status: 200,
        body: [...ascii.encode(appleSuccess), 0xFC],
        headers: const {},
        result: SecurityCheckStatus.passed,
        severity: null,
        cause: null,
        mentions: [
          'HTTP 200 with ${appleSuccess.length + 1} bytes from '
              'captive.apple.com',
        ],
      ),
      (
        label: 'a Location header is a portal redirect, warning',
        isIos: false,
        status: 302,
        body: const [],
        headers: const {'location': 'http://portal.example/login'},
        result: SecurityCheckStatus.failed,
        severity: FindingSeverity.warning,
        cause: null,
        mentions: ['HTTP 302 redirecting to portal.example'],
      ),
    ];
    for (final c in cases) {
      test(c.label, () {
        final probe = NetworkProbeService.summarisePortal(
          isIos: c.isIos,
          statusCode: c.status,
          body: c.body,
          headers: c.headers,
          elapsedMs: 42,
        );
        expect(probe.check.kind, SecurityCheckKind.captivePortal);
        expect(probe.check.name, 'Captive Portal');
        expect(probe.check.status, c.result);
        expect(probe.check.severity, c.severity);
        expect(probe.check.cause, c.cause);
        for (final mention in c.mentions) {
          expect(probe.check.detail, contains(mention));
        }
      });
    }

    test('a refused or failed probe never claims there is no portal', () {
      for (final status in [400, 403, 404, 500, 502, 503]) {
        final probe = NetworkProbeService.summarisePortal(
          isIos: false,
          statusCode: status,
          body: ascii.encode(forbidden),
          headers: const {},
          elapsedMs: 42,
        );
        expect(probe.check.status, SecurityCheckStatus.unavailable,
            reason: 'HTTP $status');
        expect(probe.check.cause, UnavailableCause.network,
            reason: 'HTTP $status');
        expect(probe.check.detail, contains('could not be determined'),
            reason: 'HTTP $status');
        expect(probe.check.detail, isNot(contains('not a captive portal')),
            reason: 'HTTP $status');
        expect(probe.check.detail, isNot(contains('not a sign-in page')),
            reason: 'HTTP $status');
      }
    });

    test('a genuine empty 204 passes with the trusted server time', () {
      final probe = NetworkProbeService.summarisePortal(
        isIos: false,
        statusCode: 204,
        body: const [],
        headers: const {'date': 'Thu, 10 Dec 2026 18:08:00 GMT'},
        elapsedMs: 42,
      );
      expect(probe.check.status, SecurityCheckStatus.passed);
      expect(probe.serverDate, DateTime.utc(2026, 12, 10, 18, 8));
    });

    test('a pass on iOS carries no server time: its page is cached', () {
      final probe = NetworkProbeService.summarisePortal(
        isIos: true,
        statusCode: 200,
        body: ascii.encode(appleSuccess),
        headers: const {'date': 'Thu, 10 Dec 2026 18:08:00 GMT'},
        elapsedMs: 42,
      );
      expect(probe.check.status, SecurityCheckStatus.passed);
      expect(probe.serverDate, isNull);
    });
  });

  group('checkCaptivePortal', () {
    // The test host is not iOS, so this runs the Android probe. A 200
    // sign-in page fails the iOS probe as well, so the verdict holds there.
    test('a 200 sign-in page in ISO-8859-1 is a portal, not unavailable',
        () async {
      final probe = await _probePortal(http.Response.bytes(
        _latin1SignIn,
        200,
        headers: {'content-type': 'text/html; charset=iso-8859-1'},
      ));
      expect(probe.check.kind, SecurityCheckKind.captivePortal);
      expect(probe.check.status, SecurityCheckStatus.failed);
      expect(probe.check.severity, FindingSeverity.warning);
      expect(probe.check.cause, isNull);
      expect(probe.check.detail, contains('${_latin1SignIn.length} bytes'));
      expect(probe.serverDate, isNull);
    });
  });

  group('trustedServerDate', () {
    final gstatic =
        Uri.parse('http://connectivitycheck.gstatic.com/generate_204');
    const date = 'Thu, 10 Dec 2026 18:08:00 GMT';
    final at = DateTime.utc(2026, 12, 10, 18, 8);

    final cases = <({
      String label,
      Uri url,
      int status,
      int body,
      String? location,
      String? date,
      String? age,
      DateTime? expected,
    })>[
      (
        label: 'genuine gstatic 204 with no body: its Date',
        url: gstatic,
        status: 204,
        body: 0,
        location: null,
        date: date,
        age: null,
        expected: at,
      ),
      (
        label: 'genuine clients3.google.com 204: its Date',
        url: Uri.parse('http://clients3.google.com/generate_204'),
        status: 204,
        body: 0,
        location: null,
        date: date,
        age: null,
        expected: at,
      ),
      (
        label: 'host letter case does not matter',
        url: Uri.parse('http://ConnectivityCheck.GStatic.com/generate_204'),
        status: 204,
        body: 0,
        location: null,
        date: date,
        age: null,
        expected: at,
      ),
      (
        label: 'an Age header is added to the Date',
        url: gstatic,
        status: 204,
        body: 0,
        location: null,
        date: date,
        age: '30',
        expected: at.add(const Duration(seconds: 30)),
      ),
      (
        label: 'a list-valued Age uses its first member',
        url: gstatic,
        status: 204,
        body: 0,
        location: null,
        date: date,
        age: '10, 20',
        expected: at.add(const Duration(seconds: 10)),
      ),
      (
        label: 'an Age that is not a number leaves no trusted date',
        url: gstatic,
        status: 204,
        body: 0,
        location: null,
        date: date,
        age: 'soon',
        expected: null,
      ),
      (
        label: 'a negative Age leaves no trusted date',
        url: gstatic,
        status: 204,
        body: 0,
        location: null,
        date: date,
        age: '-5',
        expected: null,
      ),
      (
        label: 'an empty Age leaves no trusted date',
        url: gstatic,
        status: 204,
        body: 0,
        location: null,
        date: date,
        age: '',
        expected: null,
      ),
      (
        label: 'captive.apple.com is never trusted: its page is cached',
        url: Uri.parse('http://captive.apple.com/hotspot-detect.html'),
        status: 200,
        body: 68,
        location: null,
        date: date,
        age: '420241',
        expected: null,
      ),
      (
        label: 'captive.apple.com is not trusted even with a 204',
        url: Uri.parse('http://captive.apple.com/generate_204'),
        status: 204,
        body: 0,
        location: null,
        date: date,
        age: null,
        expected: null,
      ),
      (
        label: 'a portal page with status 200 is not trusted',
        url: gstatic,
        status: 200,
        body: 0,
        location: null,
        date: date,
        age: null,
        expected: null,
      ),
      (
        label: 'a 204 with an injected body is not trusted',
        url: gstatic,
        status: 204,
        body: 12,
        location: null,
        date: date,
        age: null,
        expected: null,
      ),
      (
        label: 'a redirect is not trusted',
        url: gstatic,
        status: 204,
        body: 0,
        location: 'http://portal.example/login',
        date: date,
        age: null,
        expected: null,
      ),
      (
        label: 'another path on a trusted host is not trusted',
        url: Uri.parse('http://connectivitycheck.gstatic.com/other'),
        status: 204,
        body: 0,
        location: null,
        date: date,
        age: null,
        expected: null,
      ),
      (
        label: 'no Date header: nothing to trust',
        url: gstatic,
        status: 204,
        body: 0,
        location: null,
        date: null,
        age: null,
        expected: null,
      ),
      (
        label: 'a malformed Date header: nothing to trust',
        url: gstatic,
        status: 204,
        body: 0,
        location: null,
        date: 'yesterday',
        age: null,
        expected: null,
      ),
    ];
    for (final c in cases) {
      test(c.label, () {
        expect(
          NetworkProbeService.trustedServerDate(
            url: c.url,
            statusCode: c.status,
            bodyLength: c.body,
            location: c.location,
            date: c.date,
            age: c.age,
          ),
          c.expected,
        );
      });
    }
  });

  group('summariseLatency', () {
    test('no completed sample is unavailable (network), never failed', () {
      final check = NetworkProbeService.summariseLatency(
        target: '1.1.1.1',
        samplesUs: const [],
        measured: 5,
      );
      expect(check.kind, SecurityCheckKind.latency);
      expect(check.status, SecurityCheckStatus.unavailable);
      expect(check.cause, UnavailableCause.network);
      expect(check.severity, isNull);
      expect(check.latencyMs, isNull);
      expect(check.minLatencyMs, isNull);
      expect(check.jitterMs, isNull);
      expect(check.detail, contains('None of the 5 timed connections'));
      expect(check.detail, contains('1.1.1.1:443'));
    });

    test('a budget spent on the warm-up is unavailable too', () {
      final check = NetworkProbeService.summariseLatency(
        target: '1.1.1.1',
        samplesUs: const [],
        measured: 0,
      );
      expect(check.status, SecurityCheckStatus.unavailable);
      expect(check.cause, UnavailableCause.network);
      expect(check.latencyMs, isNull);
      expect(check.detail, contains('warm-up'));
    });

    final cases = <({
      String label,
      List<int> samplesUs,
      int measured,
      SecurityCheckStatus status,
      int avg,
      int minimum,
      int jitter,
      String mention,
    })>[
      (
        label: 'fast samples pass with the real figures',
        samplesUs: [10000, 12000, 11000],
        measured: 3,
        status: SecurityCheckStatus.passed,
        avg: 11,
        minimum: 10,
        jitter: 2,
        mention: 'Within the 200ms threshold',
      ),
      (
        label: 'timed-out samples are excluded and counted in the detail',
        samplesUs: [20000, 20000],
        measured: 5,
        status: SecurityCheckStatus.passed,
        avg: 20,
        minimum: 20,
        jitter: 0,
        mention: '3 sample(s) timed out',
      ),
      (
        label: 'slow samples fail with the real figures',
        samplesUs: [250000, 260000],
        measured: 2,
        status: SecurityCheckStatus.failed,
        avg: 255,
        minimum: 250,
        jitter: 10,
        mention: 'Above the 200ms threshold',
      ),
      (
        label: 'a single sample has no jitter to speak of',
        samplesUs: [40000],
        measured: 1,
        status: SecurityCheckStatus.passed,
        avg: 40,
        minimum: 40,
        jitter: 0,
        mention: 'over 1 samples',
      ),
    ];
    for (final c in cases) {
      test(c.label, () {
        final check = NetworkProbeService.summariseLatency(
          target: '1.1.1.1',
          samplesUs: c.samplesUs,
          measured: c.measured,
        );
        expect(check.status, c.status);
        expect(check.latencyMs, c.avg);
        expect(check.minLatencyMs, c.minimum);
        expect(check.jitterMs, c.jitter);
        expect(check.detail, contains(c.mention));
        // A slow network is worth knowing, not a reason to distrust it.
        expect(
          check.severity,
          c.status == SecurityCheckStatus.failed
              ? FindingSeverity.warning
              : isNull,
        );
      });
    }
  });

  group('preferIpv4', () {
    final v4a = InternetAddress('1.1.1.1');
    final v4b = InternetAddress('1.0.0.1');
    final v6 = InternetAddress('2606:4700:4700::1111');

    final cases = <({
      String label,
      List<InternetAddress> addresses,
      InternetAddress? expected,
    })>[
      (label: 'IPv4 wins over an earlier IPv6', addresses: [v6, v4a], expected: v4a),
      (label: 'the first IPv4 is kept', addresses: [v4a, v4b], expected: v4a),
      (label: 'IPv6 only falls back to it', addresses: [v6], expected: v6),
      (label: 'nothing resolved is null', addresses: const [], expected: null),
    ];
    for (final c in cases) {
      test(c.label, () {
        expect(NetworkProbeService.preferIpv4(c.addresses), c.expected);
      });
    }
  });

  group('isTunnelInterfaceName', () {
    final cases = <({String name, bool expected})>[
      (name: 'tun0', expected: true),
      (name: 'utun3', expected: true),
      (name: 'ppp0', expected: true),
      (name: 'tap0', expected: true),
      (name: 'wg0', expected: true),
      (name: 'TUN0', expected: true),
      // Wi-Fi calling (IWLAN) runs over these: never evidence of a VPN.
      (name: 'ipsec0', expected: false),
      (name: 'ipsec12', expected: false),
      (name: 'wlan0', expected: false),
      (name: 'en0', expected: false),
      (name: 'rmnet_data0', expected: false),
      (name: 'pdp_ip0', expected: false),
      (name: 'lo', expected: false),
    ];
    for (final c in cases) {
      test('${c.name} -> ${c.expected}', () {
        expect(NetworkProbeService.isTunnelInterfaceName(c.name), c.expected);
      });
    }
  });

  group('PresentedCertificate.read', () {
    final from = DateTime.utc(2026, 10, 20);
    final until = DateTime.utc(2027, 1, 12);

    final cases = <({
      String label,
      _FakeCertificate cert,
      String subject,
      String issuer,
    })>[
      (
        label: 'issuer shown as common name (organisation)',
        cert: _FakeCertificate(
          subject: '/CN=www.google.com',
          issuer: '/C=US/O=Google Trust Services/CN=WE2',
          from: from,
          until: until,
        ),
        subject: 'www.google.com',
        issuer: 'WE2 (Google Trust Services)',
      ),
      (
        label: 'an interception box gives itself away by organisation',
        cert: _FakeCertificate(
          subject: '/CN=example.com',
          issuer: '/C=US/O=Fortinet/CN=FortiGate CA',
          from: from,
          until: until,
        ),
        subject: 'example.com',
        issuer: 'FortiGate CA (Fortinet)',
      ),
      (
        label: 'common name only',
        cert: _FakeCertificate(
          subject: '/CN=example.com',
          issuer: '/CN=Portal CA',
          from: from,
          until: until,
        ),
        subject: 'example.com',
        issuer: 'Portal CA',
      ),
      (
        label: 'organisation only',
        cert: _FakeCertificate(
          subject: '/CN=example.com',
          issuer: '/C=US/O=Some Vendor',
          from: from,
          until: until,
        ),
        subject: 'example.com',
        issuer: 'Some Vendor',
      ),
      (
        label: 'organisation equal to common name is not repeated',
        cert: _FakeCertificate(
          subject: '/CN=*.badssl.com',
          issuer: '/O=BadSSL/CN=BadSSL',
          from: from,
          until: until,
        ),
        subject: '*.badssl.com',
        issuer: 'BadSSL',
      ),
      (
        label: 'a subject without a common name is shown whole',
        cert: _FakeCertificate(
          subject: '/OU=Domain Control Validated/O=Example',
          issuer: '/CN=R3',
          from: from,
          until: until,
        ),
        subject: '/OU=Domain Control Validated/O=Example',
        issuer: 'R3',
      ),
    ];
    for (final c in cases) {
      test(c.label, () {
        final read = PresentedCertificate.read(c.cert);
        expect(read.subject, c.subject);
        expect(read.issuer, c.issuer);
        expect(read.notBefore, from);
        expect(read.notAfter, until);
      });
    }

    test('unreadable fields never throw and cannot blame the clock', () {
      final read = PresentedCertificate.read(_FakeCertificate());
      expect(read.subject, 'an unreadable name');
      expect(read.issuer, 'an unreadable issuer');
      expect(read.notBefore, isNull);
      expect(read.notAfter, isNull);
      // A certificate did arrive, so this is a rejection, not "unreachable".
      expect(
        NetworkProbeService.classifyTlsFailure(read, DateTime.now()),
        TlsHostOutcome.rejected,
      );
    });
  });
}

/// A certificate as the platform hands it to `onBadCertificate`. A field left
/// null throws when read, like a platform object that can no longer be read.
class _FakeCertificate implements X509Certificate {
  _FakeCertificate({this._subject, this._issuer, this.from, this.until});

  final String? _subject;
  final String? _issuer;
  final DateTime? from;
  final DateTime? until;

  static Never _unreadable() => throw StateError('certificate unreadable');

  @override
  String get subject => _subject ?? _unreadable();

  @override
  String get issuer => _issuer ?? _unreadable();

  @override
  DateTime get startValidity => from ?? _unreadable();

  @override
  DateTime get endValidity => until ?? _unreadable();

  @override
  Uint8List get der => _unreadable();

  @override
  String get pem => _unreadable();

  @override
  Uint8List get sha1 => _unreadable();
}
