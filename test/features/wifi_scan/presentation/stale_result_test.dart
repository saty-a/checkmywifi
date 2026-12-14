import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:checkmywifi/core/config/injection_modules/service_locator.dart';
import 'package:checkmywifi/core/constants/app_strings.dart';
import 'package:checkmywifi/features/security_report/presentation/bloc/security_report_bloc.dart';
import 'package:checkmywifi/features/security_report/presentation/pages/security_report_page.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/scan_result.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_check.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/security_verdict.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/wifi_info.dart';
import 'package:checkmywifi/features/wifi_scan/presentation/bloc/wifi_scan_bloc.dart';
import 'package:checkmywifi/features/wifi_scan/presentation/pages/dashboard_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class MockWifiScanBloc extends MockBloc<WifiScanEvent, WifiScanState>
    implements WifiScanBloc {}

final _result = ScanResult(
  wifiInfo: const WifiInfo(
    ssid: 'CafeNet',
    securityType: 'WPA3-SAE',
    isSecured: true,
    securityTier: WifiSecurityTier.wpa3,
  ),
  checks: const [
    SecurityCheck(
      kind: SecurityCheckKind.tls,
      name: 'TLS Certificate',
      status: SecurityCheckStatus.passed,
      detail: 'Certificate valid',
    ),
  ],
  score: const SecurityScore(
    value: 100,
    measuredWeight: 15,
    totalWeight: 100,
    unmeasured: [],
  ),
  verdict: const SecurityVerdict(level: VerdictLevel.secure, reasons: []),
  timestamp: DateTime(2026, 12, 10, 14, 3, 27),
);

/// The Home and Reports screens, driven by the same scan states.
void main() {
  late MockWifiScanBloc bloc;
  late StreamController<WifiScanState> states;

  setUpAll(() => sl.registerFactory(SecurityReportBloc.new));
  tearDownAll(() => sl.unregister<SecurityReportBloc>());

  setUp(() {
    bloc = MockWifiScanBloc();
    states = StreamController<WifiScanState>.broadcast();
  });

  tearDown(() => states.close());

  /// Starts with a result on screen, as after a successful scan.
  Future<void> pumpPage(WidgetTester tester, Widget page) async {
    // Tall, so that every part of the page is built.
    tester.view.physicalSize = const Size(400, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    whenListen(
      bloc,
      states.stream,
      initialState: WifiScanSuccess(_result),
    );
    await tester.pumpWidget(MaterialApp(
      home: BlocProvider<WifiScanBloc>.value(value: bloc, child: page),
    ));
    // The listeners only hear states that arrive after the first build.
    states.add(const WifiScanInProgress());
    states.add(WifiScanSuccess(_result));
    await tester.pump();
    await tester.pump();
  }

  Future<void> emit(WidgetTester tester, WifiScanState state) async {
    states.add(state);
    await tester.pump();
    await tester.pump();
  }

  final verdict = find.text(AppStrings.verdictSecureTitle);

  for (final (name, page) in <(String, Widget)>[
    ('Home', const DashboardPage()),
    ('Reports', const SecurityReportPage()),
  ]) {
    group(name, () {
      testWidgets('says when the result was measured, with the date',
          (tester) async {
        await pumpPage(tester, page);
        expect(find.text('Measured Dec 10, 2026 at 2:03 PM'), findsOneWidget);
      });

      testWidgets('a rescan leaves the result up while it runs',
          (tester) async {
        await pumpPage(tester, page);
        await emit(tester, const WifiScanInProgress());
        expect(verdict, findsOneWidget);
      });

      testWidgets('a failed rescan takes the old verdict down for good',
          (tester) async {
        await pumpPage(tester, page);
        expect(verdict, findsOneWidget);

        await emit(tester, const WifiScanFailure('Not connected to Wi-Fi.'));
        expect(verdict, findsNothing);
        expect(find.text('CafeNet'), findsNothing);
        expect(find.text('Not connected to Wi-Fi.'), findsOneWidget);

        // The next try must not bring it back.
        await emit(tester, const WifiScanInProgress());
        expect(verdict, findsNothing);
        expect(find.text(AppStrings.dashboardScanning), findsOneWidget);

        await emit(tester, WifiScanSuccess(_result));
        expect(verdict, findsOneWidget);
      });
    });
  }

  testWidgets('Home puts the verdict above the score', (tester) async {
    await pumpPage(tester, const DashboardPage());

    final verdictTop = tester.getTopLeft(verdict).dy;
    final scoreTop =
        tester.getTopLeft(find.text(AppStrings.scoreSecondaryLabel)).dy;
    final nameTop = tester.getTopLeft(find.text('CafeNet')).dy;

    expect(nameTop, lessThan(verdictTop));
    expect(verdictTop, lessThan(scoreTop),
        reason: 'the score is a summary, so it comes after the answer');
  });

  testWidgets('Reports opened after a failed scan shows the failure',
      (tester) async {
    whenListen(
      bloc,
      states.stream,
      initialState: const WifiScanFailure('Not connected to Wi-Fi.'),
    );
    await tester.pumpWidget(MaterialApp(
      home: BlocProvider<WifiScanBloc>.value(
          value: bloc, child: const SecurityReportPage()),
    ));
    expect(find.text('Not connected to Wi-Fi.'), findsOneWidget);
    expect(verdict, findsNothing);
  });
}
