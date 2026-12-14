import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../domain/entities/scan_permission.dart';

/// Says what the radio read is missing, and offers only an action that can fix
/// it — SpotSafe's own settings page has no switch for the location *service*,
/// so it is not offered for that case.
///
/// It is a banner rather than a whole screen: a refused permission narrows the
/// scan, it does not cancel it, so the measurements that did run stay visible.
/// Shared with the Reports tab, which previously had no way to prompt at all.
class PermissionNotice extends StatelessWidget {
  const PermissionNotice({
    super.key,
    required this.permission,
    required this.onGrantPermission,
    this.scanRan = true,
  });

  final ScanPermission permission;
  final VoidCallback onGrantPermission;

  /// Whether a scan result is on screen beside the notice. Only then does it
  /// say the network checks still ran; under a failed or unstarted scan that
  /// sentence would be false.
  final bool scanRan;

  @override
  Widget build(BuildContext context) {
    final problem = permission.problem;
    // Location is the only permission the gate checks, so a refusal that
    // arrives without a list still names it rather than printing a sentence
    // with no subject.
    final missing = permission.missing.isEmpty
        ? const <ScanPermissionKind>[ScanPermissionKind.location]
        : permission.missing;
    final names = missing.map(permissionKindLabel).join(' and ');
    final serviceOff = problem == ScanPermissionProblem.serviceOff;
    // What the grant unlocks differs by platform: iPhone never releases the
    // cipher or nearby access points, so promising them there would be false.
    final platformImpact = Platform.isIOS
        ? AppStrings.permissionImpactIos
        : AppStrings.permissionImpactAndroid;
    final impact = scanRan
        ? '$platformImpact ${AppStrings.permissionChecksStillRan}'
        : platformImpact;

    final title = serviceOff
        ? AppStrings.permissionServiceOffTitle
        : AppStrings.permissionTitle;
    final body = switch (problem) {
      ScanPermissionProblem.serviceOff => AppStrings.permissionServiceOffBody,
      ScanPermissionProblem.permanentlyDenied =>
        AppStrings.permissionBlockedBody(names, missing.length, impact),
      ScanPermissionProblem.approximate =>
        AppStrings.permissionApproximateBody(impact),
      ScanPermissionProblem.denied =>
        AppStrings.permissionDeniedBody(names, missing.length, impact),
      null => AppStrings.permissionBody,
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.riskyAmber.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                serviceOff
                    ? Icons.location_disabled_rounded
                    : Icons.location_off_rounded,
                color: AppColors.riskyAmber,
                size: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: AppColors.riskyAmber,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(body, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            // Only the system settings page can reverse a permanent denial;
            // for everything else the prompt itself is the fix.
            child: problem == ScanPermissionProblem.permanentlyDenied ||
                    problem == ScanPermissionProblem.approximate
                ? OutlinedButton.icon(
                    onPressed: openAppSettings,
                    icon: const Icon(Icons.settings_rounded, size: 16),
                    label: const Text(AppStrings.permissionOpenSettings),
                  )
                : OutlinedButton.icon(
                    onPressed: onGrantPermission,
                    icon: Icon(
                      serviceOff
                          ? Icons.refresh_rounded
                          : Icons.lock_open_rounded,
                      size: 16,
                    ),
                    label: Text(serviceOff
                        ? AppStrings.retry
                        : AppStrings.permissionGrant),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Display name for a permission, in one place so two screens cannot word the
/// same one differently.
String permissionKindLabel(ScanPermissionKind kind) => switch (kind) {
      ScanPermissionKind.location => AppStrings.permissionNameLocation,
    };
