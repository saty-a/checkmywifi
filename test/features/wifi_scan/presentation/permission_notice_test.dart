import 'package:checkmywifi/core/constants/app_strings.dart';
import 'package:checkmywifi/features/wifi_scan/domain/entities/scan_permission.dart';
import 'package:checkmywifi/features/wifi_scan/presentation/widgets/permission_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const denied = ScanPermission(
    granted: false,
    problem: ScanPermissionProblem.denied,
    missing: [ScanPermissionKind.location],
  );

  Future<String> bodyOf(WidgetTester tester, {required bool scanRan}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PermissionNotice(
          permission: denied,
          onGrantPermission: () {},
          scanRan: scanRan,
        ),
      ),
    ));
    return tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .firstWhere((s) => s.contains(AppStrings.permissionImpactAndroid));
  }

  testWidgets('beside a result it says the network checks still ran',
      (tester) async {
    final body = await bodyOf(tester, scanRan: true);
    expect(body, endsWith(AppStrings.permissionChecksStillRan));
  });

  testWidgets('under a failed scan it claims no checks ran', (tester) async {
    final body = await bodyOf(tester, scanRan: false);
    expect(body, isNot(contains(AppStrings.permissionChecksStillRan)));
    expect(body, endsWith(AppStrings.permissionImpactAndroid));
  });
}
