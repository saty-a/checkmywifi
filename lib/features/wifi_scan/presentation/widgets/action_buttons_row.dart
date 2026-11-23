import 'package:flutter/material.dart';

import '../../../../core/common/widgets/gradient_button.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../domain/entities/security_check.dart';

/// Three CTA buttons on the dashboard: Scan Again, the VPN state, View Nearby.
///
/// Every callback is required: a forgotten one is now a compile error rather
/// than a button that silently swallows the tap. The VPN button is a readout of
/// the real [SecurityCheckKind.vpn] measurement — SpotSafe has no VPN of its
/// own and never claims to turn one on.
class ActionButtonsRow extends StatelessWidget {
  const ActionButtonsRow({
    super.key,
    required this.onScanAgain,
    required this.onVpnSettings,
    required this.onViewNearby,
    required this.isScanning,
    required this.vpnCheck,
  });

  final VoidCallback onScanAgain;
  final VoidCallback onVpnSettings;
  final VoidCallback onViewNearby;

  /// True while a scan is actually in flight, from `WifiScanInProgress`.
  final bool isScanning;

  /// The VPN-tunnel check from this scan, or null when the scan emitted none.
  final SecurityCheck? vpnCheck;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // While a scan runs the button is genuinely inert — absorbed, not
        // handed a no-op closure that pretends the tap did something.
        _ScanButton(isScanning: isScanning, onScanAgain: onScanAgain),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _OutlineButton(
                label: _vpnLabel,
                icon: _vpnIcon,
                accent: _vpnAccent,
                onPressed: onVpnSettings,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _OutlineButton(
                label: AppStrings.dashboardViewNearby,
                icon: Icons.wifi_find_rounded,
                accent: AppColors.textSecondary,
                onPressed: onViewNearby,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Reads the tunnel state straight off the measurement.
  ///
  /// The VPN check is an informational readout rather than a verdict, so the
  /// state is read from what it observed — `present` — not from a pass/fail it
  /// deliberately does not have. A check that could not read the interface
  /// list reads "unknown", never "no VPN".
  String get _vpnLabel => switch (vpnCheck?.present) {
        true => AppStrings.vpnActive,
        false => AppStrings.vpnInactive,
        null => AppStrings.vpnUnknown,
      };

  IconData get _vpnIcon => switch (vpnCheck?.present) {
        true => Icons.vpn_lock_rounded,
        false => Icons.vpn_key_off_rounded,
        null => Icons.help_outline_rounded,
      };

  /// An absent tunnel is not a danger — the VPN check carries no score weight —
  /// so only an active tunnel is coloured, and the rest stays neutral.
  Color get _vpnAccent => vpnCheck?.present ?? false
      ? AppColors.safeGreen
      : AppColors.textSecondary;
}

class _ScanButton extends StatelessWidget {
  const _ScanButton({required this.isScanning, required this.onScanAgain});

  final bool isScanning;
  final VoidCallback onScanAgain;

  @override
  Widget build(BuildContext context) {
    final button = GradientButton(
      label: isScanning
          ? AppStrings.dashboardScanning
          : AppStrings.dashboardScanAgain,
      onPressed: onScanAgain,
      leadingIcon: isScanning
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.textOnDark,
              ),
            )
          : const Icon(Icons.refresh_rounded,
              color: AppColors.textOnDark, size: 18),
    );

    if (!isScanning) return button;

    return Opacity(
      opacity: 0.6,
      child: AbsorbPointer(child: button),
    );
  }
}

class _OutlineButton extends StatelessWidget {
  const _OutlineButton({
    required this.label,
    required this.icon,
    required this.accent,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final Color accent;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 16, color: accent),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      style: OutlinedButton.styleFrom(
        foregroundColor: accent,
        padding: const EdgeInsets.symmetric(vertical: 12),
        side: BorderSide(color: accent.withValues(alpha: 0.3)),
      ),
    );
  }
}
