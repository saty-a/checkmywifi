import 'package:flutter/material.dart';

import '../../../../core/common/widgets/glass_card.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';

/// Onboarding Step 2 — the security types SpotSafe can read off the air.
///
/// These are the labels the capability parser actually emits for an access
/// point's advertised capabilities, shown as a key to the verdicts the app
/// will produce. No network name is invented here: there is nothing to scan
/// yet, because the location permission is only asked for on the last step.
class OnboardingStepSecureConnection extends StatelessWidget {
  const OnboardingStepSecureConnection({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const _SecurityTierKey(),
          const SizedBox(height: 40),
          Text(
            AppStrings.onboarding2Title,
            style: Theme.of(context).textTheme.headlineMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            AppStrings.onboarding2Body,
            style: Theme.of(context).textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _SecurityTierKey extends StatelessWidget {
  const _SecurityTierKey();

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: const [
          _TierRow(
            label: 'WPA3-SAE',
            cipher: 'CCMP (AES-128)',
            color: AppColors.safeGreen,
            icon: Icons.lock_rounded,
          ),
          SizedBox(height: 12),
          _TierRow(
            label: 'WPA2-PSK',
            cipher: 'CCMP (AES-128)',
            color: AppColors.safeGreen,
            icon: Icons.lock_rounded,
          ),
          SizedBox(height: 12),
          _TierRow(
            label: 'WEP — broken',
            cipher: 'WEP (RC4)',
            color: AppColors.riskyAmber,
            icon: Icons.lock_open_rounded,
          ),
          SizedBox(height: 12),
          _TierRow(
            label: 'Open — unencrypted',
            cipher: 'None',
            color: AppColors.dangerRed,
            icon: Icons.wifi_rounded,
          ),
        ],
      ),
    );
  }
}

class _TierRow extends StatelessWidget {
  const _TierRow({
    required this.label,
    required this.cipher,
    required this.color,
    required this.icon,
  });

  final String label;
  final String cipher;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        Text(
          cipher,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textSecondary,
              ),
        ),
      ],
    );
  }
}
