import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../domain/entities/wifi_info.dart';
import '../../domain/wifi_capability_parser.dart';
import '../security_tier_palette.dart';

/// Six stat tiles of measured radio and link facts: security type, cipher,
/// signal, channel, IP and gateway.
///
/// Nothing here is invented. Every tile renders the value the data layer
/// actually read, and an explicit "Unavailable" when it could not be read —
/// which on iPhone is the whole security column, because Apple does not
/// disclose access-point capabilities to apps.
class NetworkStatsCard extends StatelessWidget {
  const NetworkStatsCard({super.key, required this.wifiInfo});

  final WifiInfo wifiInfo;

  @override
  Widget build(BuildContext context) {
    final reason = wifiInfo.securityUnavailableReason;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.containerBackground,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  icon: Icons.verified_user_rounded,
                  label: AppStrings.dashboardSecurityLabel,
                  value: wifiInfo.securityType,
                  color: _securityColor,
                ),
              ),
              const _Divider(),
              Expanded(
                child: _StatTile(
                  icon: Icons.lock_rounded,
                  label: AppStrings.dashboardCipherLabel,
                  value: wifiInfo.cipher,
                  color: _cipherColor,
                ),
              ),
              const _Divider(),
              Expanded(
                child: _StatTile(
                  icon: Icons.wifi_rounded,
                  label: AppStrings.dashboardSignalLabel,
                  value: _signalValue,
                  color: _signalColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(height: 1, color: AppColors.dividerSubtle),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  icon: Icons.settings_input_antenna_rounded,
                  label: AppStrings.dashboardChannelLabel,
                  value: _channelValue,
                  color: AppColors.textSecondary,
                ),
              ),
              const _Divider(),
              Expanded(
                child: _StatTile(
                  icon: Icons.lan_rounded,
                  label: AppStrings.dashboardIpLabel,
                  value: wifiInfo.ipAddress,
                  color: AppColors.textSecondary,
                ),
              ),
              const _Divider(),
              Expanded(
                child: _StatTile(
                  icon: Icons.router_rounded,
                  label: AppStrings.dashboardGatewayLabel,
                  value: wifiInfo.gatewayIp,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),

          // Management-frame protection is what blocks the deauth step of an
          // evil-twin attack, so it gets its own line — but it is reported
          // only when the radio actually told us.
          if (wifiInfo.pmf != PmfState.unknown) ...[
            const SizedBox(height: 12),
            _NoteLine(
              icon: Icons.shield_outlined,
              color: wifiInfo.pmf == PmfState.absent
                  ? AppColors.riskyAmber
                  : AppColors.textSecondary,
              text: '${AppStrings.dashboardPmfLabel}: $_pmfLabel',
            ),
          ],

          // When the security column is blank, say exactly why in the data
          // layer's own words instead of leaving a plausible-looking gap.
          if (reason != null) ...[
            const SizedBox(height: 12),
            _NoteLine(
              icon: Icons.info_outline_rounded,
              color: AppColors.textSecondary,
              text: reason,
            ),
          ],
        ],
      ),
    );
  }

  /// "-54 dBm (Very good)" — the quality word is Android's own documented RSSI
  /// banding applied to the measured level, not a rating SpotSafe invented.
  String? get _signalValue {
    final dbm = wifiInfo.signalDbm;
    if (dbm == null) return null;
    return AppStrings.signalWithQuality(
        dbm, WifiCapabilityParser.signalQualityOf(dbm));
  }

  String? get _channelValue {
    final channel = wifiInfo.channel;
    final band = wifiInfo.band;
    if (channel != null && band != null) {
      return AppStrings.channelOnBand(channel, band);
    }
    return band ?? (channel == null ? null : '$channel');
  }

  String get _pmfLabel => switch (wifiInfo.pmf) {
        PmfState.requiredByAp => AppStrings.pmfRequired,
        PmfState.capable => AppStrings.pmfCapable,
        PmfState.absent => AppStrings.pmfAbsent,
        PmfState.unknown => AppStrings.pmfUnknown,
      };

  /// Grades the tier the access point advertised, through the one mapping the
  /// Nearby list uses too.
  Color get _securityColor => securityTierColor(wifiInfo.securityTier);

  Color get _cipherColor {
    final cipher = wifiInfo.cipher;
    if (cipher == null) return AppColors.textSecondary;
    if (wifiInfo.isSecured == false) return AppColors.dangerRed;
    if (cipher.contains('WEP')) return AppColors.dangerRed;
    if (cipher.contains('TKIP')) return AppColors.riskyAmber;
    if (cipher == 'Unknown') return AppColors.textSecondary;
    return AppColors.safeGreen;
  }

  Color get _signalColor {
    final dbm = wifiInfo.signalDbm;
    if (dbm == null) return AppColors.textSecondary;
    if (dbm >= -67) return AppColors.safeGreen;
    if (dbm >= -80) return AppColors.riskyAmber;
    return AppColors.dangerRed;
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;

  /// Null means the device could not measure this. It is rendered as an
  /// explicit "Unavailable" in muted text, never as a plausible default.
  final String? value;

  final Color color;

  @override
  Widget build(BuildContext context) {
    final measured = value != null;
    final tint = measured ? color : AppColors.textSecondary;

    return Column(
      children: [
        Icon(icon, color: tint, size: 20),
        const SizedBox(height: 6),
        Text(
          value ?? AppStrings.dashboardUnavailable,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: measured ? AppColors.textPrimary : tint,
                fontWeight: measured ? FontWeight.w600 : FontWeight.w400,
                fontStyle: measured ? FontStyle.normal : FontStyle.italic,
              ),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _NoteLine extends StatelessWidget {
  const _NoteLine({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 14),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 48,
      color: AppColors.dividerSubtle,
      margin: const EdgeInsets.symmetric(horizontal: 4),
    );
  }
}
