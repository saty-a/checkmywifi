import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../domain/entities/wifi_info.dart';

/// One mapping from a measured security tier to a colour, shared by the
/// dashboard's security tile and the Nearby list. [securityTierIcon] groups
/// the tiers the same way.
///
/// It lives in one place because the two screens disagreed before: Nearby used
/// its own substring chain and painted a WPA3-SAE access point red as "Open",
/// which is the same class of lie as a hardcoded "WPA2/WPA3", inverted.
///
/// An unmeasured tier is grey, never green: not knowing is not the same as
/// being safe, and never the same as being open.
Color securityTierColor(WifiSecurityTier tier) => switch (tier) {
      WifiSecurityTier.unknown => AppColors.textSecondary,
      WifiSecurityTier.open ||
      WifiSecurityTier.oweTransition ||
      WifiSecurityTier.wep =>
        AppColors.dangerRed,
      WifiSecurityTier.owe ||
      WifiSecurityTier.wpa ||
      WifiSecurityTier.wapi =>
        AppColors.riskyAmber,
      // Encrypted with a password; the WPA version was not reported. The
      // verdict passes it, so the tile does not contradict the headline.
      WifiSecurityTier.personal ||
      WifiSecurityTier.wpa2 ||
      WifiSecurityTier.wpa2wpa3 ||
      WifiSecurityTier.wpa3 ||
      WifiSecurityTier.enterprise ||
      WifiSecurityTier.enterprise192 =>
        AppColors.safeGreen,
    };

/// The shield drawn beside a measured security tier, grouped exactly as
/// [securityTierColor] groups them.
///
/// A check mark belongs only on a tier that passes: before this, the
/// dashboard drew the same checked shield beside "Open — unencrypted", where
/// the colour said danger and the glyph said fine.
IconData securityTierIcon(WifiSecurityTier tier) => switch (tier) {
      WifiSecurityTier.unknown => Icons.shield_outlined,
      WifiSecurityTier.open ||
      WifiSecurityTier.oweTransition ||
      WifiSecurityTier.wep =>
        Icons.gpp_bad_rounded,
      WifiSecurityTier.owe ||
      WifiSecurityTier.wpa ||
      WifiSecurityTier.wapi =>
        Icons.gpp_maybe_rounded,
      WifiSecurityTier.personal ||
      WifiSecurityTier.wpa2 ||
      WifiSecurityTier.wpa2wpa3 ||
      WifiSecurityTier.wpa3 ||
      WifiSecurityTier.enterprise ||
      WifiSecurityTier.enterprise192 =>
        Icons.verified_user_rounded,
    };
