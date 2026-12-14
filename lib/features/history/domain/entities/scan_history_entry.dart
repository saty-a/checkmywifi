import 'package:equatable/equatable.dart';

import '../../../wifi_scan/domain/entities/security_verdict.dart';

/// A single saved WiFi scan result stored in history.
///
/// Everything the device may fail to measure is nullable, so a stored entry
/// can say "unknown" instead of repeating a value the app invented. Entries
/// written by the old schema decode into this shape too; see
/// `ScanHistoryModel.fromJson`.
class ScanHistoryEntry extends Equatable {
  const ScanHistoryEntry({
    required this.id,
    required this.timestamp,
    this.ssid,
    this.bssid,
    this.securityType,
    this.score,
    this.verdict,
    this.ipAddress,
    this.band,
    this.channel,
    this.signalDbm,
    this.checksPassed = 0,
    this.checksFailed = 0,
    this.checksUnavailable = 0,
    this.unavailableByCause,
  });

  final String id;
  final DateTime timestamp;

  /// Null when the device would not disclose the network name.
  final String? ssid;
  final String? bssid;

  /// Human-readable security type as parsed from the access point's own
  /// capabilities, e.g. "WPA2-PSK". Null when it could not be measured.
  final String? securityType;

  /// 0–100, or null when nothing could be measured at scan time. Also null
  /// for entries from the build before the rewrite, whose scores were computed
  /// from invented passes. Trend maths must skip null scores rather than treat
  /// them as zero.
  final int? score;

  /// The answer the scan gave to "is this Wi-Fi secure?". Null for entries
  /// written before the verdict existed: those only ever recorded a score, and
  /// a score band is not a verdict (the old build labelled a WEP network with
  /// a high average "Safe"), so the list shows them as score-only.
  final VerdictLevel? verdict;

  final String? ipAddress;
  final String? band;
  final int? channel;
  final int? signalDbm;

  final int checksPassed;
  final int checksFailed;

  /// Checks that could not run at all — on iOS this is never zero.
  final int checksUnavailable;

  /// [checksUnavailable] split by what stopped the checks, as the dashboard
  /// counts them. Null for entries written before the split was stored: those
  /// kept the total alone, and the cause cannot be recovered from it.
  final UnavailableCounts? unavailableByCause;

  int get checksMeasured => checksPassed + checksFailed;

  @override
  List<Object?> get props => [
        id,
        timestamp,
        ssid,
        bssid,
        securityType,
        score,
        verdict,
        ipAddress,
        band,
        channel,
        signalDbm,
        checksPassed,
        checksFailed,
        checksUnavailable,
        unavailableByCause,
      ];
}

/// How many checks gave no result, by cause. The four counts are the ones
/// `ScanResult` reports (`unmeasurableCount`, `unconfirmedCount`,
/// `notOverWifiCount` and `blockedCount`) and add up to the entry's
/// `checksUnavailable`.
class UnavailableCounts extends Equatable {
  const UnavailableCounts({
    this.unmeasurable = 0,
    this.unconfirmed = 0,
    this.notOverWifi = 0,
    this.blocked = 0,
  });

  /// This device could not measure them: the platform, a permission or a
  /// setting on the phone.
  final int unmeasurable;

  /// Certificate dates that did not fit the phone's clock.
  final int unconfirmed;

  /// They travelled through a VPN or over another network.
  final int notOverWifi;

  /// The network stopped them, or they could not run without saying why.
  final int blocked;

  int get total => unmeasurable + unconfirmed + notOverWifi + blocked;

  @override
  List<Object?> get props => [unmeasurable, unconfirmed, notOverWifi, blocked];
}
