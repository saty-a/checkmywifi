import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/common/widgets/glass_card.dart';
import '../../../../core/common/widgets/gradient_button.dart';
import '../../../../core/config/injection_modules/service_locator.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../wifi_scan/domain/entities/scan_permission.dart';
import '../../../wifi_scan/domain/repositories/scan_permission_gate.dart';
import '../bloc/onboarding_bloc.dart';
import '../permission_step_phase.dart';

/// Onboarding Step 4 — the real location permission ask.
///
/// This step owns its own controls instead of the page-level CTA, because the
/// label depends on the live permission state: grant, open settings, or
/// continue without it. Nothing here is decorative — every line of status text
/// is read back from the permission system after a real request.
///
/// It asks through the same [ScanPermissionGate] the scan uses, so "granted"
/// here means exactly what the dashboard will treat as granted. It used to
/// ask permission_handler directly, for location plus Nearby Wi-Fi devices,
/// and could say "granted" for approximate location while the scan then
/// found the radio blocked.
///
/// The permission is read on mount without prompting, re-read whenever the app
/// is resumed (the user may have changed it in system settings), and requested
/// only on an explicit tap.
class OnboardingStepPermission extends StatefulWidget {
  const OnboardingStepPermission({super.key, this.gate});

  /// The gate to ask. Null in the app, which uses the registered one; a test
  /// passes a fake.
  final ScanPermissionGate? gate;

  @override
  State<OnboardingStepPermission> createState() =>
      _OnboardingStepPermissionState();
}

class _OnboardingStepPermissionState extends State<OnboardingStepPermission>
    with WidgetsBindingObserver {
  late final ScanPermissionGate _gate =
      widget.gate ?? sl<ScanPermissionGate>();

  PermissionStepPhase _phase = PermissionStepPhase.checking;

  /// Set once the system prompt has come back on this screen, so a later
  /// read can tell "refused just now" from "never asked". Android reports
  /// both as the same plain denial.
  bool _requested = false;

  /// Guards the finish actions so a double tap cannot re-enter navigation
  /// while the router is still handling the first one.
  bool _finishing = false;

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
    // Coming back from the system settings page: re-read, never assume. The
    // permission dialog itself also pauses and resumes the app, which is why
    // the read below cannot undo the answer the dialog just gave.
    if (state == AppLifecycleState.resumed) _readStatus();
  }

  /// Reads the current status without prompting, so a user who already granted
  /// location on a previous install is not asked again.
  Future<void> _readStatus() async {
    final ScanPermission permission;
    try {
      permission = await _gate.read();
    } catch (_) {
      // No answer is not a refusal. Leave the neutral ask in place rather
      // than a spinner that never ends or a status the OS never gave.
      if (mounted && _phase == PermissionStepPhase.checking) {
        setState(() => _phase = PermissionStepPhase.notRequested);
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _phase = PermissionStepTransitions.afterRead(
        permission,
        current: _phase,
        requested: _requested,
      );
    });
  }

  /// Fires the real system prompt and reports back exactly what came out of it.
  Future<void> _request() async {
    setState(() => _phase = PermissionStepPhase.requesting);
    final ScanPermission permission;
    try {
      permission = await _gate.request();
    } catch (_) {
      // The prompt could not be shown, so there is no answer to report.
      if (mounted) setState(() => _phase = PermissionStepPhase.notRequested);
      return;
    }
    if (!mounted) return;
    _requested = true;
    setState(() => _phase = PermissionStepTransitions.afterRequest(permission));
  }

  void _finish(OnboardingEvent event) {
    if (_finishing) return;
    _finishing = true;
    context.read<OnboardingBloc>().add(event);
  }

  /// The status card for a phase, or null while the OS has not answered yet.
  /// Exhaustive on purpose: a new phase must choose its own copy rather than
  /// fall through to another phase's.
  static ({Color color, IconData icon, String text})? _statusOf(
          PermissionStepPhase phase) =>
      switch (phase) {
        PermissionStepPhase.checking ||
        PermissionStepPhase.notRequested ||
        PermissionStepPhase.requesting =>
          null,
        PermissionStepPhase.granted => (
            color: AppColors.safeGreen,
            icon: Icons.verified_user_rounded,
            text: AppStrings.onboarding4Granted,
          ),
        PermissionStepPhase.denied => (
            color: AppColors.riskyAmber,
            icon: Icons.info_outline_rounded,
            text: AppStrings.onboarding4Denied,
          ),
        PermissionStepPhase.permanentlyDenied => (
            color: AppColors.dangerRed,
            icon: Icons.block_rounded,
            text: AppStrings.onboarding4Permanently,
          ),
        PermissionStepPhase.approximate => (
            color: AppColors.riskyAmber,
            icon: Icons.info_outline_rounded,
            text: AppStrings.onboarding4Approximate,
          ),
        PermissionStepPhase.serviceOff => (
            color: AppColors.riskyAmber,
            icon: Icons.location_disabled_rounded,
            text: AppStrings.onboarding4ServiceOff,
          ),
      };

  @override
  Widget build(BuildContext context) {
    final granted = _phase == PermissionStepPhase.granted;
    final status = _statusOf(_phase);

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
          if (status != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: _StatusCard(
                color: status.color,
                icon: status.icon,
                text: status.text,
              ),
            ),

          // Primary action follows the state: ask, open settings, re-check,
          // or finish.
          GradientButton(
            label: switch (_phase) {
              PermissionStepPhase.granted => AppStrings.onboardingGetStarted,
              PermissionStepPhase.permanentlyDenied ||
              PermissionStepPhase.approximate =>
                AppStrings.onboarding4OpenSettings,
              // No prompt can switch the location service on, so the button
              // re-checks instead; coming back from settings re-checks too.
              PermissionStepPhase.serviceOff => AppStrings.retry,
              PermissionStepPhase.checking ||
              PermissionStepPhase.notRequested ||
              PermissionStepPhase.requesting ||
              PermissionStepPhase.denied =>
                AppStrings.onboarding4Grant,
            },
            // Null, not an empty closure: while the system prompt is up the
            // button is visibly disabled instead of eating the tap.
            onPressed: switch (_phase) {
              PermissionStepPhase.granted => () =>
                  _finish(const OnboardingCompleted()),
              PermissionStepPhase.permanentlyDenied ||
              PermissionStepPhase.approximate =>
                () => openAppSettings(),
              PermissionStepPhase.serviceOff => () => _readStatus(),
              PermissionStepPhase.checking ||
              PermissionStepPhase.requesting =>
                null,
              PermissionStepPhase.notRequested ||
              PermissionStepPhase.denied =>
                () => _request(),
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

  final PermissionStepPhase phase;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (phase) {
      PermissionStepPhase.granted => (AppColors.safeGreen, Icons.check_rounded),
      PermissionStepPhase.permanentlyDenied => (
          AppColors.dangerRed,
          Icons.lock_outline_rounded,
        ),
      PermissionStepPhase.denied => (
          AppColors.riskyAmber,
          Icons.location_off_rounded,
        ),
      PermissionStepPhase.approximate => (
          AppColors.riskyAmber,
          Icons.location_searching_rounded,
        ),
      PermissionStepPhase.serviceOff => (
          AppColors.riskyAmber,
          Icons.location_disabled_rounded,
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
      child: phase == PermissionStepPhase.requesting ||
              phase == PermissionStepPhase.checking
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
  const _StatusCard({
    required this.color,
    required this.icon,
    required this.text,
  });

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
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
