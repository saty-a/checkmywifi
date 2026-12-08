import 'package:checkmywifi/core/constants/app_colors.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/wifi_info.dart';
import 'package:checkmywifi/features/wifi_scan/presentation/security_tier_palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('securityTierIcon', () {
    test('never draws a check mark beside a failing tier', () {
      for (final tier in [
        WifiSecurityTier.open,
        WifiSecurityTier.oweTransition,
        WifiSecurityTier.wep,
      ]) {
        expect(securityTierIcon(tier), Icons.gpp_bad_rounded, reason: '$tier');
      }
    });

    test('an unmeasured tier gets a plain shield', () {
      expect(securityTierIcon(WifiSecurityTier.unknown), Icons.shield_outlined);
    });

    test('groups the tiers exactly as the colour does', () {
      final iconOfColour = <Color, IconData>{};
      for (final tier in WifiSecurityTier.values) {
        final colour = securityTierColor(tier);
        final icon = securityTierIcon(tier);
        expect(iconOfColour.putIfAbsent(colour, () => icon), icon,
            reason: '$tier shares a colour with a tier drawn differently');
      }
      expect(iconOfColour[AppColors.safeGreen], Icons.verified_user_rounded);
      expect(iconOfColour[AppColors.riskyAmber], Icons.gpp_maybe_rounded);
    });
  });
}
