import 'package:checkmywifi/core/constants/app_strings.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/scan_result.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_check.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_verdict.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/wifi_info.dart';
import 'package:checkmywifi/features/wifi_scan/presentation/widgets/security_insight_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

SecurityCheck _unavailable(SecurityCheckKind kind, UnavailableCause? cause) =>
    SecurityCheck(
      kind: kind,
      name: kind.name,
      status: SecurityCheckStatus.unavailable,
      detail: 'Could not run.',
      cause: cause,
    );

/// No check returned a verdict, which gives the header its longest badge,
/// and every reason a check can be missing appears once.
final _nothingMeasured = ScanResult(
  wifiInfo: const WifiInfo(),
  checks: [
    _unavailable(SecurityCheckKind.encryption, UnavailableCause.platform),
    _unavailable(SecurityCheckKind.tls, UnavailableCause.device),
    _unavailable(SecurityCheckKind.dns, UnavailableCause.notOverWifi),
    _unavailable(SecurityCheckKind.captivePortal, UnavailableCause.network),
  ],
  score: const SecurityScore.unmeasurable(totalWeight: 100, unmeasured: []),
  verdict: const SecurityVerdict(level: VerdictLevel.inconclusive, reasons: []),
  timestamp: DateTime(2026),
);

void main() {
  for (final width in <double>[320, 360, 393]) {
    for (final scale in <double>[1, 1.5]) {
      testWidgets('fits a $width dp phone at text scale $scale',
          (tester) async {
        tester.view.physicalSize = Size(width, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(MaterialApp(
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: scale,
            maxScaleFactor: scale,
            child: Scaffold(
              body: SingleChildScrollView(
                // The dashboard's own side padding.
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: SecurityInsightCard(
                  scanResult: _nothingMeasured,
                  onViewReport: () {},
                ),
              ),
            ),
          ),
        ));

        // An overflow is reported as an exception.
        expect(tester.takeException(), isNull);
        expect(find.text(AppStrings.checksNoneMeasured), findsOneWidget);
      });
    }
  }

  testWidgets('each reason a check is missing has a count of its own',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SecurityInsightCard(
              scanResult: _nothingMeasured, onViewReport: () {}),
        ),
      ),
    ));
    for (final line in [
      AppStrings.checksNotMeasuredHere(1),
      AppStrings.checksNotConfirmed(1),
      AppStrings.checksNotOverWifi(1),
      AppStrings.checksBlockedByNetwork(1),
    ]) {
      expect(find.text(line), findsOneWidget);
    }
  });
}
