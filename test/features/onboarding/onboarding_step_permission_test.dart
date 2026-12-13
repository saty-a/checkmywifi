import 'package:checkmywifi/core/constants/app_strings.dart';
import 'package:checkmywifi/features/onboarding/presentation/widgets/onboarding_step_permission.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/scan_permission.dart';
import 'package:checkmywifi/features/wifi_scan/domain/repositories/scan_permission_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _granted = ScanPermission.granted();
const _denied = ScanPermission(
  granted: false,
  problem: ScanPermissionProblem.denied,
  missing: [ScanPermissionKind.location],
);
const _serviceOff = ScanPermission(
  granted: false,
  problem: ScanPermissionProblem.serviceOff,
);

/// A gate whose answers the test sets, standing in for the OS.
class FakeScanPermissionGate implements ScanPermissionGate {
  FakeScanPermissionGate(this.current, {this.afterPrompt});

  /// What a read reports right now.
  ScanPermission current;

  /// What the OS reports once the prompt has closed.
  final ScanPermission? afterPrompt;

  int prompts = 0;

  @override
  Future<ScanPermission> read() async => current;

  @override
  Future<ScanPermission> request() async {
    prompts++;
    current = afterPrompt ?? current;
    return current;
  }
}

Future<void> _pumpStep(WidgetTester tester, ScanPermissionGate gate) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: OnboardingStepPermission(gate: gate)),
  ));
  await tester.pumpAndSettle();
}

/// The Android permission dialog pauses the activity and resumes it when it
/// closes, which reaches the step as an ordinary resume.
Future<void> _resume(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final finder = find.text(text);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a fresh refusal survives the resume the dialog causes',
      (tester) async {
    final gate = FakeScanPermissionGate(_denied, afterPrompt: _denied);
    await _pumpStep(tester, gate);

    // Never asked yet: neutral copy, no claim that anything was refused.
    expect(find.text(AppStrings.onboarding4Denied), findsNothing);

    await _tapText(tester, AppStrings.onboarding4Grant);
    expect(gate.prompts, 1);
    expect(find.text(AppStrings.onboarding4Denied), findsOneWidget);

    await _resume(tester);

    expect(find.text(AppStrings.onboarding4Denied), findsOneWidget);
  });

  testWidgets('a grant made in the system settings shows on resume',
      (tester) async {
    final gate = FakeScanPermissionGate(_denied, afterPrompt: _denied);
    await _pumpStep(tester, gate);
    await _tapText(tester, AppStrings.onboarding4Grant);

    gate.current = _granted;
    await _resume(tester);

    expect(find.text(AppStrings.onboarding4Granted), findsOneWidget);
    expect(find.text(AppStrings.onboardingGetStarted), findsOneWidget);
    expect(find.text(AppStrings.onboarding4Continue), findsNothing);
  });

  testWidgets('location service off offers a re-check, not a prompt',
      (tester) async {
    final gate = FakeScanPermissionGate(_serviceOff);
    await _pumpStep(tester, gate);

    expect(find.text(AppStrings.onboarding4ServiceOff), findsOneWidget);
    expect(find.text(AppStrings.onboarding4Grant), findsNothing);

    // Switched on in the settings, never asked: back to the neutral ask.
    gate.current = _denied;
    await _tapText(tester, AppStrings.retry);

    expect(gate.prompts, 0);
    expect(find.text(AppStrings.onboarding4ServiceOff), findsNothing);
    expect(find.text(AppStrings.onboarding4Denied), findsNothing);
    expect(find.text(AppStrings.onboarding4Grant), findsOneWidget);
  });
}
