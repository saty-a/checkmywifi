import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/common/widgets/glass_card.dart';
import '../../../../core/common/widgets/gradient_button.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../bloc/onboarding_bloc.dart';

/// Onboarding Step 4 — the real location permission ask.
///
/// This step owns its own controls instead of the page-level CTA, because the
/// label depends on the live permission state: grant, open settings, or
/// continue without it. Nothing here is decorative — every line of status text
/// is read back from [permission_handler] after a real request.
///
/// The permission is read on mount without prompting, re-read whenever the app
/// is resumed (the user may have changed it in system settings), and requested
/// only on an explicit tap.
class OnboardingStepPermission extends StatefulWidget {
  const OnboardingStepPermission({super.key});

  @override
  State<OnboardingStepPermission> createState() =>
      _OnboardingStepPermissionState();
}

/// What the OS last told us about the permission. [checking] and [requesting]
/// are transient; the rest are real answers.
enum _PermissionPhase {
  checking,
  notRequested,
  requesting,
  granted,
  denied,
  permanentlyDenied,
}

class _OnboardingStepPermissionState extends State<OnboardingStepPermission>
    with WidgetsBindingObserver {
  _PermissionPhase _phase = _PermissionPhase.checking;

  /// Guards the finish actions so a double tap cannot re-enter navigation
  /// while the router is still handling the first one.
  bool _finishing = false;

  /// The permissions Android gates WiFi details behind. iOS has no
  /// nearby-devices permission, so the list is location-only there.
  List<Permission> get _required => <Permission>[
        Permission.locationWhenInUse,
        if (Platform.isAndroid) Permission.nearbyWifiDevices,
      ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _readStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from the system settings page: re-read, never assume.
    if (state == AppLifecycleState.resumed) _readStatus();
  }

  /// Reads the current status without prompting, so a user who already granted
  /// location on a previous install is not asked again.
  Future<void> _readStatus() async {
    final status = await Permission.locationWhenInUse.status;
    if (!mounted) return;
    setState(() {
      if (status.isGranted || status.isLimited || status.isProvisional) {
        _phase = _PermissionPhase.granted;
      } else if (status.isPermanentlyDenied || status.isRestricted) {
        _phase = _PermissionPhase.permanentlyDenied;
      } else {
        // Denied here means "not asked yet" on a first run — the OS reports
        // the same status either way, so the copy stays neutral until a real
        // request has come back.
        _phase = _PermissionPhase.notRequested;
      }
    });
  }

  /// Fires the real system prompt and reports back exactly what came out of it.
  Future<void> _request() async {
    setState(() => _phase = _PermissionPhase.requesting);
    final statuses = await _required.request();
    if (!mounted) return;

    final location =
        statuses[Permission.locationWhenInUse] ?? PermissionStatus.denied;
    setState(() {
      if (location.isGranted || location.isLimited) {
        _phase = _PermissionPhase.granted;
      } else if (location.isPermanentlyDenied || location.isRestricted) {
        _phase = _PermissionPhase.permanentlyDenied;
      } else {
        _phase = _PermissionPhase.denied;
      }
    });
  }

  void _finish(OnboardingEvent event) {
    if (_finishing) return;
    _finishing = true;
    context.read<OnboardingBloc>().add(event);
  }

  @override
  Widget build(BuildContext context) {
    final granted = _phase == _PermissionPhase.granted;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _PermissionBadge(phase: _phase),
          const SizedBox(height: 32),
          Text(
            AppStrings.onboarding4Title,
            style: Theme.of(context).textTheme.headlineMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            AppStrings.onboarding4Body,
            style: Theme.of(context).textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          const _WhyLocationCard(),
          const SizedBox(height: 20),

          // Live result of the real request — only rendered once the OS has
          // actually answered.
          if (_phase != _PermissionPhase.checking &&
              _phase != _PermissionPhase.notRequested &&
              _phase != _PermissionPhase.requesting)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: _StatusCard(phase: _phase),
            ),

          // Primary action follows the state: ask, open settings, or finish.
          GradientButton(
            label: switch (_phase) {
              _PermissionPhase.granted => AppStrings.onboardingGetStarted,
              _PermissionPhase.permanentlyDenied =>
                AppStrings.onboarding4OpenSettings,
              _ => AppStrings.onboarding4Grant,
            },
            // Null, not an empty closure: while the system prompt is up the
            // button is visibly disabled instead of eating the tap.
            onPressed: switch (_phase) {
              _PermissionPhase.granted => () =>
                  _finish(const OnboardingCompleted()),
              _PermissionPhase.permanentlyDenied => () => openAppSettings(),
              _PermissionPhase.checking || _PermissionPhase.requesting => null,
              _ => () => _request(),
            },
          ),

          // Always available, and never pretends the permission was granted.
          if (!granted)
            TextButton(
              onPressed: () => _finish(const OnboardingSkipped()),
              child: Text(
                AppStrings.onboarding4Continue,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PermissionBadge extends StatelessWidget {
  const _PermissionBadge({required this.phase});

  final _PermissionPhase phase;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (phase) {
      _PermissionPhase.granted => (AppColors.safeGreen, Icons.check_rounded),
      _PermissionPhase.permanentlyDenied => (
          AppColors.dangerRed,
          Icons.lock_outline_rounded,
        ),
      _PermissionPhase.denied => (
          AppColors.riskyAmber,
          Icons.location_off_rounded,
        ),
      _ => (AppColors.primaryLight, Icons.my_location_rounded),
    };

    return Container(
      width: 120,
      height: 120,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.containerBackground,
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.2),
            blurRadius: 32,
            spreadRadius: 4,
          ),
        ],
      ),
      child: phase == _PermissionPhase.requesting ||
              phase == _PermissionPhase.checking
          ? const Center(
              child: SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: AppColors.primaryLight,
                ),
              ),
            )
          : Icon(icon, color: color, size: 44),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.phase});

  final _PermissionPhase phase;

  @override
  Widget build(BuildContext context) {
    final (color, icon, text) = switch (phase) {
      _PermissionPhase.granted => (
          AppColors.safeGreen,
          Icons.verified_user_rounded,
          AppStrings.onboarding4Granted,
        ),
      _PermissionPhase.permanentlyDenied => (
          AppColors.dangerRed,
          Icons.block_rounded,
          AppStrings.onboarding4Permanently,
        ),
      _ => (
          AppColors.riskyAmber,
          Icons.info_outline_rounded,
          AppStrings.onboarding4Denied,
        ),
    };

    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _WhyLocationCard extends StatelessWidget {
  const _WhyLocationCard();

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppStrings.onboarding4WhyTitle,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            AppStrings.onboarding4WhyBody,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
