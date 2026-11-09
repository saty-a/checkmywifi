import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// Where the VPN button can actually send the user, per platform.
enum VpnSettingsOutcome {
  /// The device's own VPN screen opened (Android only).
  openedVpnScreen,

  /// Only SpotSafe's settings page could be opened — the single destination
  /// Apple permits an app to reach.
  openedAppSettings,

  /// Neither could be opened. Said plainly rather than reported as success.
  failed,
}

/// The one platform call SpotSafe makes itself.
///
/// No package in pubspec.yaml can reach `Settings.ACTION_VPN_SETTINGS`:
/// `permission_handler` offers only `openAppSettings()`, which opens this app's
/// own page and holds no VPN control. The Android side of this channel lives in
/// `android/app/src/main/kotlin/com/sun2/checkmywifi/MainActivity.kt`.
abstract final class SystemSettings {
  static const MethodChannel _channel =
      MethodChannel('com.sun2.checkmywifi/system_settings');

  /// Opens the device's VPN screen on Android.
  ///
  /// On iOS there is no such destination: Apple permits only
  /// `UIApplication.openSettingsURLString`, and `App-Prefs:` deep links are
  /// rejected, so this falls back to SpotSafe's own settings page and says so
  /// through the returned outcome instead of implying a VPN screen.
  static Future<VpnSettingsOutcome> openVpnSettings() async {
    if (Platform.isAndroid) {
      try {
        final opened =
            await _channel.invokeMethod<bool>('openVpnSettings') ?? false;
        if (opened) return VpnSettingsOutcome.openedVpnScreen;
      } on PlatformException {
        // Fall through to the app settings page below.
      } on MissingPluginException {
        // Fall through: the channel is not registered in this build.
      }
    }

    final opened = await openAppSettings();
    return opened
        ? VpnSettingsOutcome.openedAppSettings
        : VpnSettingsOutcome.failed;
  }
}
