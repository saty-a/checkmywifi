import 'package:checkmywifi/features/wifi_scan/domain/entities/scan_result.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_check.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_verdict.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/wifi_info.dart';
import 'package:flutter_test/flutter_test.dart';

SecurityCheck _check(SecurityCheckKind kind, SecurityCheckStatus status,
        {UnavailableCause? cause}) =>
    SecurityCheck(
      kind: kind,
      name: kind.name,
      status: status,
      detail: 'detail',
      cause: cause,
    );

ScanResult _result(List<SecurityCheck> checks) => ScanResult(
      wifiInfo: const WifiInfo(),
      checks: checks,
      score: const SecurityScore(
        value: null,
        measuredWeight: 0,
        totalWeight: 100,
        unmeasured: [],
      ),
      verdict:
          const SecurityVerdict(level: VerdictLevel.inconclusive, reasons: []),
      timestamp: DateTime(2026),
    );

/// The two readouts every scan carries; never counted as passes or failures.
final _readouts = [
  _check(SecurityCheckKind.vpn, SecurityCheckStatus.informational),
  _check(SecurityCheckKind.proxy, SecurityCheckStatus.informational),
];

void main() {
  test('an iPhone where everything measurable passed reads 4 of 4', () {
    final result = _result([
      _check(SecurityCheckKind.encryption, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.platform),
      _check(SecurityCheckKind.evilTwin, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.platform),
      _check(SecurityCheckKind.captivePortal, SecurityCheckStatus.passed),
      _check(SecurityCheckKind.dns, SecurityCheckStatus.passed),
      _check(SecurityCheckKind.tls, SecurityCheckStatus.passed),
      _check(SecurityCheckKind.latency, SecurityCheckStatus.passed),
      ..._readouts,
    ]);

    expect(result.passedCount, 4);
    expect(result.measuredCount, 4, reason: 'not "4 of 6"');
    expect(result.unmeasurableCount, 2);
    expect(result.blockedCount, 0);
    expect(result.unavailableCount, 2);
  });

  test('checks a network blocked are not blamed on the device', () {
    final result = _result([
      _check(SecurityCheckKind.encryption, SecurityCheckStatus.passed),
      _check(SecurityCheckKind.captivePortal, SecurityCheckStatus.failed),
      _check(SecurityCheckKind.dns, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.network),
      _check(SecurityCheckKind.tls, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.network),
      ..._readouts,
    ]);

    expect(result.passedCount, 1);
    expect(result.failedCount, 1);
    expect(result.measuredCount, 2);
    expect(result.blockedCount, 2);
    expect(result.unmeasurableCount, 0);
  });

  for (final (kind, cause, device, unconfirmed, offWifi, network) in [
    (SecurityCheckKind.tls, UnavailableCause.platform, 1, 0, 0, 0),
    (SecurityCheckKind.tls, UnavailableCause.permission, 1, 0, 0, 0),
    // Certificate dates that did not fit the clock: the clock or the
    // network, so not a limit of the device.
    (SecurityCheckKind.tls, UnavailableCause.device, 0, 1, 0, 0),
    // Strict Private DNS: a setting on this phone kept the probe away.
    (SecurityCheckKind.dns, UnavailableCause.device, 1, 0, 0, 0),
    (SecurityCheckKind.tls, UnavailableCause.network, 0, 0, 0, 1),
    // Through a VPN or over mobile data: neither the device's limit nor
    // the network's blocking.
    (SecurityCheckKind.tls, UnavailableCause.notOverWifi, 0, 0, 1, 0),
    // No cause recorded: counted as the score counts it, as blocked.
    (SecurityCheckKind.tls, null, 0, 0, 0, 1),
  ]) {
    test('an unavailable ${kind.name} check with cause $cause', () {
      final result = _result([
        _check(kind, SecurityCheckStatus.unavailable, cause: cause),
      ]);

      expect(result.unmeasurableCount, device);
      expect(result.unconfirmedCount, unconfirmed);
      expect(result.notOverWifiCount, offWifi);
      expect(result.blockedCount, network);
      expect(
          result.unmeasurableCount +
              result.unconfirmedCount +
              result.notOverWifiCount +
              result.blockedCount,
          result.unavailableCount);
      expect(result.measuredCount, 0);
    });
  }

  test('probes that went through a VPN are neither blocked nor the device',
      () {
    final result = _result([
      _check(SecurityCheckKind.encryption, SecurityCheckStatus.passed),
      _check(SecurityCheckKind.evilTwin, SecurityCheckStatus.unavailable,
          cause: UnavailableCause.permission),
      for (final kind in [
        SecurityCheckKind.captivePortal,
        SecurityCheckKind.dns,
        SecurityCheckKind.tls,
        SecurityCheckKind.latency,
      ])
        _check(kind, SecurityCheckStatus.unavailable,
            cause: UnavailableCause.notOverWifi),
      ..._readouts,
    ]);

    expect(result.notOverWifiCount, 4);
    expect(result.blockedCount, 0);
    expect(result.unmeasurableCount, 1, reason: 'only the evil-twin check');
    expect(result.unconfirmedCount, 0);
    expect(result.measuredCount, 1);
  });

  test('readouts are never tallied', () {
    final result = _result(_readouts);

    expect(result.measuredCount, 0);
    expect(result.passedCount, 0);
    expect(result.unavailableCount, 0);
    expect(result.informationalChecks, hasLength(2));
  });
}
