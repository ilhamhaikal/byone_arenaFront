import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kiosk_ps/widgets/premium_revenue_chart.dart';

void main() {
  setUpAll(() async => initializeDateFormatting('id', null));
  testWidgets('chart tap mobile tidak blank/exception', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 240));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: PremiumRevenueChart(
          rental: [1000, 2000, 1500, 3000, 2500, 4000, 3500],
          membership: [0, 500, 0, 0, 1000, 0, 0],
          food: [0, 0, 500, 0, 0, 1000, 0],
          labels: [
            '2026-12-14',
            '2026-12-15',
            '2026-12-16',
            '2026-12-17',
            '2026-12-18',
            '2026-12-19',
            '2026-12-20'
          ],
          sessions: [1, 2, 1, 3, 2, 4, 3],
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(180, 190));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Total'), findsWidgets);
    expect(find.textContaining('Rental & Harian'), findsWidgets);
  });
}
