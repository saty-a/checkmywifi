import 'package:checkmywifi/features/onboarding/presentation/permission_step_phase.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/scan_permission.dart';
import 'package:flutter_test/flutter_test.dart';

const _granted = ScanPermission.granted();
const _denied = ScanPermission(
  granted: false,
  problem: ScanPermissionProblem.denied,
  missing: [ScanPermissionKind.location],
);
const _blocked = ScanPermission(
  granted: false,
  problem: ScanPermissionProblem.permanentlyDenied,
  missing: [ScanPermissionKind.location],
);
const _serviceOff = ScanPermission(
  granted: false,
  problem: ScanPermissionProblem.serviceOff,
);
const _approximate = ScanPermission(
  granted: false,
  problem: ScanPermissionProblem.approximate,
  missing: [ScanPermissionKind.location],
);

void main() {
  group('afterRequest', () {
    const cases = <(ScanPermission, PermissionStepPhase)>[
      (_granted, PermissionStepPhase.granted),
      (_denied, PermissionStepPhase.denied),
      (_blocked, PermissionStepPhase.permanentlyDenied),
      (_serviceOff, PermissionStepPhase.serviceOff),
      (_approximate, PermissionStepPhase.approximate),
      // A refusal that arrives without a problem is still a refusal, never
      // "not requested": the prompt did run.
      (ScanPermission(granted: false), PermissionStepPhase.denied),
    ];

    for (final (permission, expected) in cases) {
      test('$permission -> $expected', () {
        expect(PermissionStepTransitions.afterRequest(permission), expected);
      });
    }
  });

  group('afterRead', () {
    const cases = <(
      String,
      PermissionStepPhase current,
      bool requested,
      ScanPermission read,
      PermissionStepPhase expected,
    )>[
      // First read on mount.
      ('mount, granted earlier', PermissionStepPhase.checking, false,
          _granted, PermissionStepPhase.granted),
      ('mount, never asked', PermissionStepPhase.checking, false, _denied,
          PermissionStepPhase.notRequested),
      ('mount, blocked', PermissionStepPhase.checking, false, _blocked,
          PermissionStepPhase.permanentlyDenied),
      ('mount, service off', PermissionStepPhase.checking, false,
          _serviceOff, PermissionStepPhase.serviceOff),
      // Location is allowed, so nothing is "not requested": the step says
      // what is missing, and a prompt cannot ask for it again.
      ('mount, Precise Location off', PermissionStepPhase.checking, false,
          _approximate, PermissionStepPhase.approximate),
      ('back from settings, still off', PermissionStepPhase.approximate, true,
          _approximate, PermissionStepPhase.approximate),
      ('back from settings, turned on', PermissionStepPhase.approximate, true,
          _granted, PermissionStepPhase.granted),

      // The resume the permission dialog itself causes, after "Don't allow".
      ('resume after a fresh refusal keeps it', PermissionStepPhase.denied,
          true, _denied, PermissionStepPhase.denied),

      // Real changes made in the system settings while away.
      ('granted in settings after a refusal', PermissionStepPhase.denied,
          true, _granted, PermissionStepPhase.granted),
      ('refusal became permanent', PermissionStepPhase.denied, true,
          _blocked, PermissionStepPhase.permanentlyDenied),
      ('blocked reset to "ask every time"',
          PermissionStepPhase.permanentlyDenied, true, _denied,
          PermissionStepPhase.denied),
      ('service switched off after a refusal', PermissionStepPhase.denied,
          true, _serviceOff, PermissionStepPhase.serviceOff),
      ('service switched on, never asked', PermissionStepPhase.serviceOff,
          false, _denied, PermissionStepPhase.notRequested),
      ('service switched on after a refusal', PermissionStepPhase.serviceOff,
          true, _denied, PermissionStepPhase.denied),
      ('resume before asking stays neutral',
          PermissionStepPhase.notRequested, false, _denied,
          PermissionStepPhase.notRequested),

      // A read landing while the prompt is open must not pre-empt its answer.
      ('read during the prompt, denied', PermissionStepPhase.requesting,
          false, _denied, PermissionStepPhase.requesting),
      ('read during the prompt, granted', PermissionStepPhase.requesting,
          true, _granted, PermissionStepPhase.requesting),
    ];

    for (final (name, current, requested, read, expected) in cases) {
      test(name, () {
        expect(
          PermissionStepTransitions.afterRead(
            read,
            current: current,
            requested: requested,
          ),
          expected,
        );
      });
    }

    test('once a prompt has run, no read returns to "not requested"', () {
      const reads = [_granted, _denied, _blocked, _serviceOff];
      for (final current in PermissionStepPhase.values) {
        for (final read in reads) {
          expect(
            PermissionStepTransitions.afterRead(
              read,
              current: current,
              requested: true,
            ),
            isNot(PermissionStepPhase.notRequested),
            reason: 'from $current reading $read',
          );
        }
      }
    });
  });
}
