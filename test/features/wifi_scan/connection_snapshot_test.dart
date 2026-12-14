import 'package:checkmywifi/features/wifi_scan/data/datasources/connection_reader.dart';
import 'package:checkmywifi/features/wifi_scan/data/models/connection_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every string field of the snapshot, by the key the native side sends it
/// under, so one table of inputs can be checked against all of them.
final _stringFields = <String, String? Function(ConnectionSnapshot)>{
  'platform': (s) => s.platform,
  'ssid': (s) => s.ssid,
  'bssid': (s) => s.bssid,
  'privateDnsServer': (s) => s.privateDnsServer,
  'defaultRoute': (s) => s.defaultRoute,
  'vpnEvidence': (s) => s.vpnEvidence,
  'httpProxy': (s) => s.httpProxy,
  'pacUrl': (s) => s.pacUrl,
  'locationAuthorization': (s) => s.locationAuthorization,
};

final _intFields = <String, int? Function(ConnectionSnapshot)>{
  'securityTypeCode': (s) => s.securityTypeCode,
  'sdkInt': (s) => s.sdkInt,
  'rssi': (s) => s.rssi,
  'frequencyMhz': (s) => s.frequencyMhz,
  'linkSpeedMbps': (s) => s.linkSpeedMbps,
  'wifiStandardCode': (s) => s.wifiStandardCode,
};

final _boolFields = <String, bool? Function(ConnectionSnapshot)>{
  'onWifi': (s) => s.onWifi,
  'validated': (s) => s.validated,
  'captivePortal': (s) => s.captivePortal,
  'privateDnsActive': (s) => s.privateDnsActive,
  'vpnActive': (s) => s.vpnActive,
  'preciseLocation': (s) => s.preciseLocation,
  'hotspotFetched': (s) => s.hotspotFetched,
};

final _listFields = <String, List<String> Function(ConnectionSnapshot)>{
  'dnsServers': (s) => s.dnsServers,
  'errors': (s) => s.errors,
};

/// A map with every key in [keys] set to [value].
Map<Object?, Object?> _all(Iterable<String> keys, Object? value) =>
    <Object?, Object?>{for (final k in keys) k: value};

void main() {
  group('ConnectionSnapshot.fromMap', () {
    test('reads every field of a complete Android answer', () {
      final s = ConnectionSnapshot.fromMap(const <Object?, Object?>{
        'platform': 'android',
        'onWifi': true,
        'ssid': '"Home"',
        'bssid': 'a4:2b:b0:01:02:03',
        'securityTypeCode': 2,
        'sdkInt': 34,
        'rssi': -54,
        'frequencyMhz': 5180,
        'linkSpeedMbps': 866,
        'wifiStandardCode': 6,
        'validated': true,
        'captivePortal': false,
        'privateDnsActive': true,
        'privateDnsServer': 'dns.example',
        'dnsServers': <Object?>['192.168.1.1', 'fe80::1'],
        'defaultRoute': 'wifi',
        'vpnActive': false,
        'vpnEvidence': 'active network has no TRANSPORT_VPN',
        'proxyKnown': true,
        'httpProxy': 'proxy.corp:8080',
        'pacUrl': 'http://wpad.corp/wpad.dat',
        'errors': <Object?>['getLinkProperties returned null'],
      });

      expect(s.platform, 'android');
      expect(s.isAndroid, isTrue);
      expect(s.isIos, isFalse);
      expect(s.onWifi, isTrue);
      // Kept raw: the service strips Android's quotes, not the snapshot.
      expect(s.ssid, '"Home"');
      expect(s.bssid, 'a4:2b:b0:01:02:03');
      expect(s.securityTypeCode, 2);
      expect(s.sdkInt, 34);
      expect(s.rssi, -54);
      expect(s.frequencyMhz, 5180);
      expect(s.linkSpeedMbps, 866);
      expect(s.wifiStandardCode, 6);
      expect(s.validated, isTrue);
      expect(s.captivePortal, isFalse);
      expect(s.privateDnsActive, isTrue);
      expect(s.privateDnsServer, 'dns.example');
      expect(s.dnsServers, <String>['192.168.1.1', 'fe80::1']);
      expect(s.defaultRoute, 'wifi');
      expect(s.vpnActive, isFalse);
      expect(s.vpnEvidence, 'active network has no TRANSPORT_VPN');
      expect(s.proxyKnown, isTrue);
      expect(s.httpProxy, 'proxy.corp:8080');
      expect(s.pacUrl, 'http://wpad.corp/wpad.dat');
      expect(s.errors, <String>['getLinkProperties returned null']);
      expect(s.unavailableReason, isNull);
    });

    test('reads the iOS-only fields', () {
      final s = ConnectionSnapshot.fromMap(const <Object?, Object?>{
        'platform': 'ios',
        'onWifi': true,
        'ssid': 'Home',
        'securityTypeCode': 2,
        'locationAuthorization': 'authorizedWhenInUse',
        'preciseLocation': false,
        'hotspotFetched': true,
      });

      expect(s.isIos, isTrue);
      expect(s.isAndroid, isFalse);
      expect(s.locationAuthorization, 'authorizedWhenInUse');
      expect(s.preciseLocation, isFalse);
      expect(s.hotspotFetched, isTrue);
      // Android-only fields stay unknown rather than defaulted.
      expect(s.sdkInt, isNull);
      expect(s.validated, isNull);
      expect(s.captivePortal, isNull);
    });

    test('an empty answer leaves every field unknown', () {
      final s = ConnectionSnapshot.fromMap(const <Object?, Object?>{});

      for (final MapEntry(:key, :value) in _stringFields.entries) {
        expect(value(s), isNull, reason: key);
      }
      for (final MapEntry(:key, :value) in _intFields.entries) {
        expect(value(s), isNull, reason: key);
      }
      for (final MapEntry(:key, :value) in _boolFields.entries) {
        expect(value(s), isNull, reason: key);
      }
      for (final MapEntry(:key, :value) in _listFields.entries) {
        expect(value(s), isEmpty, reason: key);
      }
      expect(s.proxyKnown, isFalse);
      expect(s.isAndroid, isFalse);
      expect(s.isIos, isFalse);
      expect(s.unavailableReason, isNull);
    });

    group('string fields', () {
      for (final (label, value, expected) in <(String, Object?, String?)>[
        ('a plain string is kept', 'wifi', 'wifi'),
        ('surrounding spaces are trimmed', '  wifi  ', 'wifi'),
        ('an empty string is unknown', '', null),
        ('a blank string is unknown', '   ', null),
        ('a number is unknown', 42, null),
        ('a bool is unknown', true, null),
        ('a list is unknown', <Object?>['wifi'], null),
        ('null is unknown', null, null),
      ]) {
        test(label, () {
          final s = ConnectionSnapshot.fromMap(_all(_stringFields.keys, value));
          for (final MapEntry(:key, value: read) in _stringFields.entries) {
            expect(read(s), expected, reason: key);
          }
        });
      }
    });

    group('integer fields', () {
      for (final (label, value, expected) in <(String, Object?, int?)>[
        ('an int is kept', 42, 42),
        ('a negative int is kept', -54, -54),
        ('a whole double becomes an int', 2412.0, 2412),
        ('a fractional double is rounded down below .5', -54.4, -54),
        ('a fractional double is rounded up from .5', 2412.6, 2413),
        ('a numeric string is not parsed', '42', null),
        ('a bool is unknown', true, null),
        ('a list is unknown', <Object?>[42], null),
        ('null is unknown', null, null),
      ]) {
        test(label, () {
          final s = ConnectionSnapshot.fromMap(_all(_intFields.keys, value));
          for (final MapEntry(:key, value: read) in _intFields.entries) {
            expect(read(s), expected, reason: key);
          }
        });
      }

      test(
        'a NaN or infinite number degrades to unknown instead of throwing',
        () {
          for (final bad in <double>[
            double.nan,
            double.infinity,
            double.negativeInfinity,
          ]) {
            final s = ConnectionSnapshot.fromMap(
                <Object?, Object?>{'platform': 'android', 'rssi': bad});
            expect(s.rssi, isNull, reason: '$bad');
            // One bad field must not cost the rest of the answer.
            expect(s.isAndroid, isTrue, reason: '$bad');
          }
        },
      );
    });

    group('bool fields', () {
      for (final (label, value, expected) in <(String, Object?, bool?)>[
        ('true is kept', true, true),
        ('false is kept', false, false),
        ('the string "true" is unknown', 'true', null),
        ('1 is unknown', 1, null),
        ('0 is unknown', 0, null),
        ('null is unknown', null, null),
      ]) {
        test(label, () {
          final s = ConnectionSnapshot.fromMap(_all(_boolFields.keys, value));
          for (final MapEntry(:key, value: read) in _boolFields.entries) {
            expect(read(s), expected, reason: key);
          }
        });
      }
    });

    group('string-list fields', () {
      for (final (label, value, expected) in <(String, Object?, List<String>)>[
        (
          'non-strings and blanks are dropped, the rest trimmed',
          <Object?>['8.8.8.8', ' 1.1.1.1 ', '', '   ', 3, null, true],
          <String>['8.8.8.8', '1.1.1.1'],
        ),
        ('an empty list stays empty', <Object?>[], <String>[]),
        ('a single string is not a list', '8.8.8.8', <String>[]),
        ('a map is not a list', <Object?, Object?>{'a': 'b'}, <String>[]),
        ('null is empty', null, <String>[]),
      ]) {
        test(label, () {
          final s = ConnectionSnapshot.fromMap(_all(_listFields.keys, value));
          for (final MapEntry(:key, value: read) in _listFields.entries) {
            expect(read(s), expected, reason: key);
          }
        });
      }

      test('the parsed lists cannot be modified', () {
        final s = ConnectionSnapshot.fromMap(const <Object?, Object?>{
          'dnsServers': <Object?>['192.168.1.1'],
          'errors': <Object?>['one'],
        });
        expect(() => s.dnsServers.add('x'), throwsUnsupportedError);
        expect(() => s.errors.add('x'), throwsUnsupportedError);
      });
    });

    group('proxyKnown', () {
      for (final (label, value, expected) in <(String, Object?, bool)>[
        ('true when the native side says true', true, true),
        ('false when it says false', false, false),
        ('false when the key is missing', null, false),
        ('false for the string "true"', 'true', false),
        ('false for 1', 1, false),
      ]) {
        test(label, () {
          final s = ConnectionSnapshot.fromMap(<Object?, Object?>{
            'proxyKnown': ?value,
          });
          expect(s.proxyKnown, expected);
        });
      }
    });
  });

  group('ConnectionSnapshot.unavailable', () {
    test('keeps the reason and knows nothing else', () {
      const s = ConnectionSnapshot.unavailable('no native reader');

      expect(s.unavailableReason, 'no native reader');
      expect(s.platform, isNull);
      expect(s.isAndroid, isFalse);
      expect(s.isIos, isFalse);
      expect(s.proxyKnown, isFalse);
      for (final MapEntry(:key, :value) in _stringFields.entries) {
        expect(value(s), isNull, reason: key);
      }
      for (final MapEntry(:key, :value) in _intFields.entries) {
        expect(value(s), isNull, reason: key);
      }
      for (final MapEntry(:key, :value) in _boolFields.entries) {
        expect(value(s), isNull, reason: key);
      }
      for (final MapEntry(:key, :value) in _listFields.entries) {
        expect(value(s), isEmpty, reason: key);
      }
    });
  });

  group('platform', () {
    for (final (platform, android, ios) in <(Object?, bool, bool)>[
      ('android', true, false),
      ('ios', false, true),
      (' ios ', false, true),
      ('macos', false, false),
      (7, false, false),
      (null, false, false),
    ]) {
      test('"$platform" -> isAndroid $android, isIos $ios', () {
        final s =
            ConnectionSnapshot.fromMap(<Object?, Object?>{'platform': platform});
        expect(s.isAndroid, android);
        expect(s.isIos, ios);
      });
    }
  });

  group('defaultRoute', () {
    for (final (value, expected) in <(Object?, String?)>[
      ('wifi', 'wifi'),
      ('cellular', 'cellular'),
      ('vpn', 'vpn'),
      ('ethernet', 'ethernet'),
      ('other', 'other'),
      (' cellular ', 'cellular'),
      ('', null),
      (1, null),
      (null, null),
    ]) {
      test('"$value" -> $expected', () {
        final s =
            ConnectionSnapshot.fromMap(<Object?, Object?>{'defaultRoute': value});
        expect(s.defaultRoute, expected);
      });
    }
  });

  group('WifiBinding.none', () {
    test('binds nothing, knows nothing and keeps the note', () {
      const b = WifiBinding.none('Binding exists only on Android.');
      expect(b.bound, isFalse);
      expect(b.wifiFound, isNull);
      expect(b.defaultRoute, isNull);
      expect(b.note, 'Binding exists only on Android.');
    });
  });

  // `flutter test` runs on the development host, never on Android or iOS, so
  // these exercise the "no native side" paths without touching a channel.
  group('ConnectionReader on a host without the native side', () {
    test('read() answers unavailable with a reason instead of throwing',
        () async {
      final s = await const ConnectionReader().read();
      expect(s.platform, isNull);
      expect(s.unavailableReason, isNotNull);
      expect(s.unavailableReason, isNotEmpty);
      expect(s.proxyKnown, isFalse);
    });

    test('bindToWifi() binds nothing and says why', () async {
      final b = await const ConnectionReader().bindToWifi();
      expect(b.bound, isFalse);
      expect(b.defaultRoute, isNull);
      expect(b.note, isNotNull);
    });

    test('releaseWifiBinding() completes without a binding', () async {
      await expectLater(const ConnectionReader().releaseWifiBinding(), completes);
    });
  });

  group('oweTransitions', () {
    Map<String, String> parse(Object? value) =>
        ConnectionSnapshot.fromMap({'oweTransitions': value}).owePartners;

    test('pairs are read, lower-cased', () {
      expect(
        parse([
          {'bssid': 'A4:2B:B0:00:00:02', 'partner': 'DE:AD:BE:EF:00:03'},
          {'bssid': 'de:ad:be:ef:00:03', 'partner': 'a4:2b:b0:00:00:02'},
        ]),
        {
          'a4:2b:b0:00:00:02': 'de:ad:be:ef:00:03',
          'de:ad:be:ef:00:03': 'a4:2b:b0:00:00:02',
        },
      );
    });

    test('absent, malformed or self-naming entries give nothing', () {
      for (final bad in <Object?>[
        null,
        'a4:2b:b0:00:00:02',
        {'bssid': 'a4:2b:b0:00:00:02'},
        ['a4:2b:b0:00:00:02'],
        [
          {'bssid': 'a4:2b:b0:00:00:02'},
          {'bssid': 'a4:2b:b0:00:00:02', 'partner': 'not a bssid'},
          {'bssid': 'a4:2b:b0:0:0:2', 'partner': 'de:ad:be:ef:00:03'},
          {'bssid': 'a4:2b:b0:00:00:02', 'partner': 'a4:2b:b0:00:00:02'},
          {'bssid': 7, 'partner': null},
        ],
      ]) {
        expect(parse(bad), isEmpty, reason: '$bad');
      }
    });

    test('a radio listed with two different partners is dropped', () {
      expect(
        parse([
          {'bssid': 'a4:2b:b0:00:00:02', 'partner': 'de:ad:be:ef:00:03'},
          {'bssid': 'a4:2b:b0:00:00:02', 'partner': 'de:ad:be:ef:00:04'},
          {'bssid': 'de:ad:be:ef:00:03', 'partner': 'a4:2b:b0:00:00:02'},
        ]),
        {'de:ad:be:ef:00:03': 'a4:2b:b0:00:00:02'},
      );
    });

    test('nothing read means no pairs', () {
      expect(const ConnectionSnapshot.unavailable('x').owePartners, isEmpty);
    });
  });
}
