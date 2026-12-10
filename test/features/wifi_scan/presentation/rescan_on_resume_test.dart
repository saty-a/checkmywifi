import 'package:bloc_test/bloc_test.dart';
import 'package:checkmywifi/features/wifi_scan/presentation/bloc/wifi_scan_bloc.dart';
import 'package:checkmywifi/features/wifi_scan/presentation/widgets/rescan_on_resume.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockWifiScanBloc extends MockBloc<WifiScanEvent, WifiScanState>
    implements WifiScanBloc {}

void main() {
  late MockWifiScanBloc bloc;

  setUp(() => bloc = MockWifiScanBloc());

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
        BlocProvider<WifiScanBloc>.value(
          value: bloc,
          child: const RescanOnResume(child: SizedBox()),
        ),
      );

  void leave(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  void comeBack(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  testWidgets('coming back to the front tells the bloc, once', (tester) async {
    await pump(tester);
    leave(tester);
    verifyNever(() => bloc.add(const WifiScanAppResumed()));

    comeBack(tester);
    verify(() => bloc.add(const WifiScanAppResumed())).called(1);
  });

  testWidgets('nothing is sent once the shell is gone', (tester) async {
    await pump(tester);
    await tester.pumpWidget(const SizedBox());
    leave(tester);
    comeBack(tester);
    verifyNever(() => bloc.add(const WifiScanAppResumed()));
  });
}
