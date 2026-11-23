import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../domain/entities/wifi_info.dart';

/// One mapping from a measured security tier to a colour, shared by the
/// dashboard's security tile and the Nearby list.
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
      WifiSecurityTier.wpa2 ||
      WifiSecurityTier.wpa2wpa3 ||
      WifiSecurityTier.wpa3 ||
      WifiSecurityTier.enterprise ||
      WifiSecurityTier.enterprise192 =>
        AppColors.safeGreen,
    };
