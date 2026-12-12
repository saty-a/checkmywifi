import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/connection_snapshot.dart';

/// Reads the current connection straight from the operating system: the
/// security type this device negotiated, the network's captive-portal and
/// validation flags, Private DNS, proxy and VPN state.
///
/// No package in pubspec.yaml exposes any of these. `network_info_plus` gives
/// the name and addresses only, and the scan plugin gives what access points
/// advertise, not what this device's own link negotiated. The native halves
/// live in `android/app/src/main/kotlin/com/sun2/checkmywifi/
/// ConnectionReader.kt` and `ios/Runner/AppDelegate.swift`.
///
/// Never throws: a missing channel, a platform error or a timeout all come
/// back as [ConnectionSnapshot.unavailable] with the reason, so the scan
/// falls back to what the plugins can read instead of failing.
/// What the Android Wi-Fi binding did before the probes ran.
class WifiBinding {
  const WifiBinding({
    required this.bound,
    this.wifiFound,
    this.defaultRoute,
    this.note,
  });

  /// Nothing was attempted: not Android, or the channel is missing.
  const WifiBinding.none(String this.note)
      : bound = false,
        wifiFound = null,
        defaultRoute = null;

  /// True when this process's sockets and lookups now go over the Wi-Fi.
  final bool bound;

  /// Whether Android listed a Wi-Fi network at all; null when unknown.
  final bool? wifiFound;

  /// The default route before binding, in [ConnectionSnapshot.defaultRoute]'s
  /// words.
  final String? defaultRoute;

  /// Why nothing was bound, when that is known.
  final String? note;
}

class ConnectionReader {
  const ConnectionReader();

  static const MethodChannel _channel =
      MethodChannel('com.sun2.checkmywifi/connection');

  /// iOS waits on NEHotspotNetwork.fetchCurrent and the first NWPath update;
  /// both normally answer in well under a second.
  static const _kTimeout = Duration(seconds: 4);

  /// Android only: routes this process's new sockets and DNS lookups over the
  /// Wi-Fi network until [releaseWifiBinding], so the probes measure the
  /// Wi-Fi even when Android prefers mobile data, as it does while the Wi-Fi
  /// has a captive portal or no validated internet. Never throws.
  Future<WifiBinding> bindToWifi() async {
    if (!Platform.isAndroid) {
      return const WifiBinding.none('Binding exists only on Android.');
    }
    try {
      final map = await _channel
          .invokeMapMethod<Object?, Object?>('bindToWifi')
          .timeout(_kTimeout);
      if (map == null) {
        return const WifiBinding.none('The platform returned nothing.');
      }
      final error = map['error'];
      return WifiBinding(
        bound: map['bound'] == true,
        wifiFound: map['wifiFound'] is bool ? map['wifiFound'] as bool : null,
        // Blank means unknown, as in ConnectionSnapshot: kept as "", it would
        // hide the snapshot's own route from probePathOf.
        defaultRoute: switch (map['defaultRoute']) {
          final String route when route.trim().isNotEmpty => route.trim(),
          _ => null,
        },
        note: error is String ? error : null,
      );
    } catch (e) {
      return WifiBinding.none('Binding to the Wi-Fi failed: $e');
    }
  }

  /// Undoes [bindToWifi]. Never throws.
  Future<void> releaseWifiBinding() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('releaseWifiBinding').timeout(_kTimeout);
    } catch (_) {
      // The binding is process-scoped and ends with the process anyway.
    }
  }

  Future<ConnectionSnapshot> read() async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      return const ConnectionSnapshot.unavailable(
          'The connection reader exists only on Android and iOS.');
    }
    try {
      final map = await _channel
          .invokeMapMethod<Object?, Object?>('readConnection')
          .timeout(_kTimeout);
      if (map == null) {
        return const ConnectionSnapshot.unavailable(
            'The platform returned no connection details.');
      }
      return ConnectionSnapshot.fromMap(map);
    } on TimeoutException {
      return ConnectionSnapshot.unavailable(
          'The platform did not report the connection within '
          '${_kTimeout.inSeconds}s.');
    } on MissingPluginException {
      return const ConnectionSnapshot.unavailable(
          'This build has no native connection reader.');
    } on PlatformException catch (e) {
      return ConnectionSnapshot.unavailable(
          'The platform refused to report the connection: '
          '${e.message ?? e.code}.');
    } catch (e) {
      return ConnectionSnapshot.unavailable(
          'Reading the connection failed: $e');
    }
  }
}
