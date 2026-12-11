import 'package:bloc_test/bloc_test.dart';
import 'package:checkmywifi/core/constants/app_strings.dart';
import 'package:checkmywifi/features/history/domain/entities/scan_history_entry.dart';
import 'package:checkmywifi/features/history/presentation/bloc/history_bloc.dart';
import 'package:checkmywifi/features/history/presentation/pages/history_page.dart';
import 'package:checkmywifi/features/wifi_scan/presentation/bloc/wifi_scan_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockHistoryBloc extends MockBloc<HistoryEvent, HistoryState>
    implements HistoryBloc {}

class MockWifiScanBloc extends MockBloc<WifiScanEvent, WifiScanState>
    implements WifiScanBloc {}

void main() {
  late MockHistoryBloc historyBloc;
  late MockWifiScanBloc scanBloc;

  setUp(() {
    historyBloc = MockHistoryBloc();
    scanBloc = MockWifiScanBloc();
    when(() => scanBloc.state).thenReturn(const WifiScanInitial());
  });

  Future<void> pumpPage(WidgetTester tester, List<HistoryState> states) async {
    whenListen(
      historyBloc,
      Stream.fromIterable(states),
      initialState: const HistoryLoaded(<ScanHistoryEntry>[]),
    );
    await tester.pumpWidget(MaterialApp(
      home: MultiBlocProvider(
        providers: [
          BlocProvider<HistoryBloc>.value(value: historyBloc),
          BlocProvider<WifiScanBloc>.value(value: scanBloc),
        ],
        child: const HistoryPage(),
      ),
    ));
    await tester.pump();
  }

  testWidgets('a successful erase tells the scan bloc to forget the entry it '
      'last wrote', (tester) async {
    await pumpPage(tester, [
      const HistoryLoading(),
      const HistoryLoaded(<ScanHistoryEntry>[], justCleared: true),
    ]);

    verify(() => scanBloc.add(const WifiScanHistoryCleared())).called(1);
    expect(find.text(AppStrings.historyCleared), findsOneWidget);
  });

  final noReset = <(String, List<HistoryState>)>[
    ('an ordinary reload', [const HistoryLoading(), const HistoryLoaded([])]),
    ('a failed erase', [const HistoryLoading(), const HistoryFailure('disk')]),
  ];

  for (final (name, states) in noReset) {
    testWidgets('$name leaves the duplicate filter alone', (tester) async {
      await pumpPage(tester, states);
      verifyNever(() => scanBloc.add(const WifiScanHistoryCleared()));
    });
  }
}
