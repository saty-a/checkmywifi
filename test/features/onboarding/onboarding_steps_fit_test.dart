import 'package:checkmywifi/core/constants/app_strings.dart';
import 'package:checkmywifi/features/onboarding/presentation/widgets/onboarding_step_network_analysis.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// [height] is what the onboarding page leaves a step on a small phone
  /// once the Skip button, the dots and the Next button are laid out.
  for (final (width, height) in <(double, double)>[(320, 400), (320, 568)]) {
    testWidgets('step 3 fits or scrolls in ${width}x$height', (tester) async {
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: OnboardingStepNetworkAnalysis()),
      ));
      // The radar animates for ever, so this never settles.
      await tester.pump();
      expect(tester.takeException(), isNull);

      // The last line can be reached.
      final last = find.text(AppStrings.onboarding3Checks);
      await tester.ensureVisible(last);
      await tester.pump();
      expect(tester.getRect(last).bottom, lessThanOrEqualTo(height));
    });
  }

  testWidgets('step 3 is centred when there is room', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: OnboardingStepNetworkAnalysis()),
    ));
    await tester.pump();
    expect(
      tester.getRect(find.text(AppStrings.onboarding3Checks)).bottom,
      lessThan(1500),
    );
    expect(
      tester.getRect(find.text(AppStrings.onboarding3Title)).top,
      greaterThan(400),
    );
  });
}
