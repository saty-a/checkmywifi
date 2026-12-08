import 'package:checkmywifi/features/wifi_scan/data/datasources/access_point_scanner.dart';
import 'package:flutter_test/flutter_test.dart';

ApSnapshot _ap(String bssid, {String ssid = 'Home'}) => ApSnapshot(
      ssid: ssid,
      bssid: bssid,
      capabilities: '[RSN-PSK-CCMP][ESS]',
      level: -50,
      frequency: 2437,
    );

void main() {
  group('AccessPointScanner.normaliseBssid', () {
    for (final (label, raw, expected) in <(String, String?, String?)>[
      ('null stays null', null, null),
      ('an empty string is unknown', '', null),
      ('a blank string is unknown', '   ', null),
      ('a canonical address is kept', 'a4:2b:b0:01:02:03', 'a4:2b:b0:01:02:03'),
      ('upper case is lowered', 'A4:2B:B0:0A:0B:0C', 'a4:2b:b0:0a:0b:0c'),
      (
        'octets iOS shortened are padded back to two digits',
        'a4:2b:b0:1:2:3',
        'a4:2b:b0:01:02:03',
      ),
      (
        'a shortened first octet is padded too',
        '4:2b:b0:1:a:3',
        '04:2b:b0:01:0a:03',
      ),
      ('quotes are removed', '"a4:2b:b0:01:02:03"', 'a4:2b:b0:01:02:03'),
      ('surrounding spaces are trimmed', ' a4:2b:b0:01:02:03 ', 'a4:2b:b0:01:02:03'),
      ("Android's redacted literal is unknown", '02:00:00:00:00:00', null),
      ('the quoted redacted literal is unknown', '"02:00:00:00:00:00"', null),
      ('the shortened redacted literal is unknown', '2:0:0:0:0:0', null),
      (
        'something that is not six octets is left alone',
        'a4:2b:b0:01:02',
        'a4:2b:b0:01:02',
      ),
    ]) {
      test(label, () {
        expect(AccessPointScanner.normaliseBssid(raw), expected);
      });
    }
  });

  group('AccessPointScanner.matchByBssid', () {
    final home = _ap('a4:2b:b0:01:02:03');
    final neighbour = _ap('3c:84:6a:aa:bb:cc', ssid: 'Neighbour');
    final aps = <ApSnapshot>[neighbour, home];

    test('finds the access point with the same address', () {
      expect(AccessPointScanner.matchByBssid(aps, 'a4:2b:b0:01:02:03'),
          same(home));
    });

    test('matches the shortened, upper-case form iOS reports', () {
      expect(AccessPointScanner.matchByBssid(aps, 'A4:2B:B0:1:2:3'), same(home));
    });

    test('matches a quoted address', () {
      expect(AccessPointScanner.matchByBssid(aps, '"a4:2b:b0:01:02:03"'),
          same(home));
    });

    test('matches on the address, never on the name', () {
      // Same name as the connected network, different radio.
      final lookalike = _ap('de:ad:be:ef:00:01');
      expect(
        AccessPointScanner.matchByBssid(
            <ApSnapshot>[lookalike, neighbour], 'a4:2b:b0:01:02:03'),
        isNull,
      );
    });

    test('a null address matches nothing', () {
      expect(AccessPointScanner.matchByBssid(aps, null), isNull);
    });

    test('the redacted literal matches nothing, even an entry carrying it', () {
      final redacted = _ap('02:00:00:00:00:00');
      expect(
        AccessPointScanner.matchByBssid(
            <ApSnapshot>[redacted, ...aps], '02:00:00:00:00:00'),
        isNull,
      );
    });

    test('an empty scan matches nothing', () {
      expect(
          AccessPointScanner.matchByBssid(const <ApSnapshot>[],
              'a4:2b:b0:01:02:03'),
          isNull);
    });

    test('the first of two entries with the same address wins', () {
      final first = _ap('a4:2b:b0:01:02:03', ssid: 'First');
      final second = _ap('a4:2b:b0:01:02:03', ssid: 'Second');
      expect(
        AccessPointScanner.matchByBssid(
            <ApSnapshot>[first, second], 'a4:2b:b0:01:02:03'),
        same(first),
      );
    });
  });

  group('ApScanResult', () {
    for (final status in ApScanStatus.values) {
      test('isOk is ${status == ApScanStatus.ok} for ${status.name}', () {
        expect(ApScanResult(status: status).isOk, status == ApScanStatus.ok);
      });
    }

    test('lists no access points unless given some', () {
      expect(const ApScanResult(status: ApScanStatus.ok).accessPoints, isEmpty);
    });
  });

  // `flutter test` runs on the development host, which is never Android, so
  // the scanner must refuse before it touches the wifi_scan plugin.
  group('AccessPointScanner on a host that is not Android', () {
    test('is not supported', () {
      expect(const AccessPointScanner().isSupported, isFalse);
    });

    test('scan() reports the platform limit instead of an empty "all clear"',
        () async {
      final result = await const AccessPointScanner().scan();
      expect(result.status, ApScanStatus.unsupportedPlatform);
      expect(result.isOk, isFalse);
      expect(result.accessPoints, isEmpty);
      expect(result.reason, isNotNull);
    });
  });
}
