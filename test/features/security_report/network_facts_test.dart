import 'package:checkmywifi/core/constants/app_strings.dart';
import 'package:checkmywifi/features/security_report/presentation/widgets/network_facts_card.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/wifi_info.dart';
import 'package:checkmywifi/features/wifi_scan/presentation/widgets/network_stats_card.dart';
import 'package:flutter_test/flutter_test.dart';

List<String> _labels(WifiInfo info) =>
    NetworkFactsCard.rowsOf(info).map((r) => r.$1).toList(growable: false);

String? _value(WifiInfo info, String label) {
  for (final (l, v) in NetworkFactsCard.rowsOf(info)) {
    if (l == label) return v;
  }
  return null;
}

void main() {
  group('security source', () {
    for (final (source, label) in [
      (SecuritySource.negotiated, AppStrings.securitySourceNegotiated),
      (SecuritySource.advertised, AppStrings.securitySourceAdvertised),
      (SecuritySource.none, null),
    ]) {
      test('$source -> $label', () {
        expect(NetworkStatsCard.securitySourceLabelOf(source), label);
      });
    }

    test('is listed only beside a type that was read', () {
      const read = WifiInfo(
        securityType: 'WPA2-PSK',
        securityTier: WifiSecurityTier.wpa2,
        securitySource: SecuritySource.negotiated,
      );
      const unread = WifiInfo(securitySource: SecuritySource.negotiated);
      const noSource = WifiInfo(securityType: 'WPA2-PSK');

      expect(_value(read, AppStrings.securitySourceLabel),
          AppStrings.securitySourceNegotiated);
      expect(_labels(unread), isNot(contains(AppStrings.securitySourceLabel)));
      expect(
          _labels(noSource), isNot(contains(AppStrings.securitySourceLabel)));
    });
  });

  group('cipher', () {
    for (final (label, info, expected) in [
      ('a cipher that was read',
          const WifiInfo(
              cipher: 'CCMP (AES-128)', securityTier: WifiSecurityTier.wpa2),
          'CCMP (AES-128)'),
      ('personal, cipher not reported',
          const WifiInfo(securityTier: WifiSecurityTier.personal),
          AppStrings.cipherEncryptedVersionUnreported),
      ('nothing read', const WifiInfo(), null),
      ('open, no cipher', const WifiInfo(securityTier: WifiSecurityTier.open),
          null),
    ]) {
      test(label, () {
        expect(NetworkStatsCard.cipherValueOf(info), expected);
        expect(_value(info, AppStrings.dashboardCipherLabel), expected);
      });
    }
  });

  group('Private DNS', () {
    for (final (active, server, expected) in [
      (null, null, null),
      (null, 'dns.example', null),
      (false, null, AppStrings.privateDnsNotInUse),
      (false, 'dns.example', AppStrings.privateDnsNotInUse),
      (true, null, AppStrings.privateDnsAutomatic),
      (true, 'dns.example', 'On — dns.example'),
    ]) {
      test('active $active, server $server -> $expected', () {
        final info = WifiInfo(privateDnsActive: active, privateDnsServer: server);

        expect(NetworkFactsCard.privateDnsValueOf(info), expected);
        expect(_value(info, AppStrings.privateDnsLabel), expected);
      });
    }
  });

  group('WPS', () {
    for (final (advertised, expected) in [
      (true, AppStrings.wpsAdvertised),
      (false, AppStrings.wpsNotAdvertised),
      (null, null),
    ]) {
      test('advertised $advertised -> $expected', () {
        final info = WifiInfo(wpsAdvertised: advertised);

        expect(NetworkFactsCard.wpsValueOf(advertised), expected);
        expect(_value(info, AppStrings.wpsLabel), expected);
      });
    }
  });

  group('rows', () {
    test('nothing measured lists nothing', () {
      expect(NetworkFactsCard.rowsOf(const WifiInfo()), isEmpty);
    });

    test('a fully measured network lists every fact in order', () {
      const info = WifiInfo(
        securityType: 'WPA2-PSK',
        securityTier: WifiSecurityTier.wpa2,
        securitySource: SecuritySource.advertised,
        cipher: 'CCMP (AES-128)',
        signalDbm: -54,
        channel: 36,
        band: '5 GHz',
        standard: 'Wi-Fi 6',
        pmf: PmfState.capable,
        wpsAdvertised: false,
        privateDnsActive: true,
        privateDnsServer: 'dns.example',
        ipAddress: '192.168.1.20',
        gatewayIp: '192.168.1.1',
        subnetMask: '255.255.255.0',
      );

      expect(_labels(info), [
        AppStrings.securitySourceLabel,
        AppStrings.dashboardCipherLabel,
        AppStrings.dashboardSignalLabel,
        AppStrings.dashboardChannelLabel,
        AppStrings.dashboardStandardLabel,
        AppStrings.dashboardPmfLabel,
        AppStrings.wpsLabel,
        AppStrings.privateDnsLabel,
        AppStrings.dashboardIpLabel,
        AppStrings.dashboardGatewayLabel,
        AppStrings.dashboardSubnetLabel,
      ]);
    });

    test('a band without a channel is listed as the band', () {
      const info = WifiInfo(band: '2.4 GHz');

      expect(_value(info, AppStrings.dashboardBandLabel), '2.4 GHz');
      expect(_labels(info), isNot(contains(AppStrings.dashboardChannelLabel)));
    });

    test('an unknown PMF state is left out', () {
      expect(_labels(const WifiInfo(pmf: PmfState.unknown)),
          isNot(contains(AppStrings.dashboardPmfLabel)));
    });
  });
}
