import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../wifi_scan/domain/entities/wifi_info.dart';
import '../../../wifi_scan/domain/wifi_capability_parser.dart';
import '../../../wifi_scan/presentation/widgets/network_stats_card.dart';

/// The measured radio, address and configuration facts, each rendered only
/// when it was actually read. A field the device could not report is left
/// out instead of being filled with a plausible value.
class NetworkFactsCard extends StatelessWidget {
  const NetworkFactsCard({super.key, required this.wifiInfo});

  final WifiInfo wifiInfo;

  /// The rows to show, as label and value pairs, in display order. Pure, so
  /// "only when measured" is checked by a unit test rather than by eye.
  static List<(String, String)> rowsOf(WifiInfo info) {
    final source = NetworkStatsCard.securitySourceLabelOf(info.securitySource);
    final cipher = NetworkStatsCard.cipherValueOf(info);
    final privateDns = privateDnsValueOf(info);
    final wps = wpsValueOf(info.wpsAdvertised);
    final signal = info.signalDbm;
    final channel = info.channel;
    final band = info.band;
    final standard = info.standard;
    final ip = info.ipAddress;
    final gateway = info.gatewayIp;
    final subnet = info.subnetMask;

    return [
      // A source only beside a type that was read: there is nothing for it
      // to describe otherwise.
      if (source != null && info.securityType != null)
        (AppStrings.securitySourceLabel, source),
      if (cipher != null) (AppStrings.dashboardCipherLabel, cipher),
      if (signal != null)
        (
          AppStrings.dashboardSignalLabel,
          AppStrings.signalWithQuality(
              signal, WifiCapabilityParser.signalQualityOf(signal)),
        ),
      if (channel != null && band != null)
        (AppStrings.dashboardChannelLabel, AppStrings.channelOnBand(channel, band))
      else if (band != null)
        (AppStrings.dashboardBandLabel, band),
      if (standard != null) (AppStrings.dashboardStandardLabel, standard),
      if (info.pmf != PmfState.unknown)
        (AppStrings.dashboardPmfLabel, _pmfLabel(info.pmf)),
      if (wps != null) (AppStrings.wpsLabel, wps),
      if (privateDns != null) (AppStrings.privateDnsLabel, privateDns),
      if (ip != null) (AppStrings.dashboardIpLabel, ip),
      if (gateway != null) (AppStrings.dashboardGatewayLabel, gateway),
      if (subnet != null) (AppStrings.dashboardSubnetLabel, subnet),
    ];
  }

  /// Private DNS as Android reports it, or null where nothing was read.
  ///
  /// Active with a server is strict mode, the server the user named. Active
  /// without one is automatic mode, where Android does not name the server.
  /// Inactive is "not in use" rather than "off", because Android cannot tell
  /// "off" from "automatic, but no server could be validated".
  static String? privateDnsValueOf(WifiInfo info) =>
      switch ((info.privateDnsActive, info.privateDnsServer)) {
        (null, _) => null,
        (false, _) => AppStrings.privateDnsNotInUse,
        (true, final String server) => AppStrings.privateDnsOn(server),
        (true, null) => AppStrings.privateDnsAutomatic,
      };

  /// Whether the access point advertises WPS, or null when no scan result
  /// was matched to say either way.
  static String? wpsValueOf(bool? advertised) => switch (advertised) {
        true => AppStrings.wpsAdvertised,
        false => AppStrings.wpsNotAdvertised,
        null => null,
      };

  static String _pmfLabel(PmfState pmf) => switch (pmf) {
        PmfState.requiredByAp => AppStrings.pmfRequired,
        PmfState.capable => AppStrings.pmfCapable,
        PmfState.absent => AppStrings.pmfAbsent,
        PmfState.unknown => AppStrings.pmfUnknown,
      };

  @override
  Widget build(BuildContext context) {
    final rows = rowsOf(wifiInfo);

    if (rows.isEmpty) {
      return Text(
        wifiInfo.securityUnavailableReason ??
            AppStrings.dashboardNoMeasurements,
        style: Theme.of(context).textTheme.bodySmall,
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.containerBackground,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // Values such as a Private DNS host name can be long, so
                  // they wrap instead of pushing the label off the row.
                  Flexible(
                    flex: 2,
                    child: Text(
                      value,
                      textAlign: TextAlign.end,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
