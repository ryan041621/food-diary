import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/spending_trend.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'six months include zero, distinguish missing, cross years and allow month selection',
    (t) async {
      int? selected;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                SpendingTrend(
                  month: DateTime(2026, 1),
                  rows: const [
                    {'paidKrw': 3000},
                    {},
                  ],
                  history: const [
                    {
                      'month': '2025-12',
                      'paidKrw': 0,
                      'visitCount': 1,
                      'withAmount': 1,
                    },
                    {
                      'month': '2025-11',
                      'paidKrw': 0,
                      'visitCount': 2,
                      'withAmount': 0,
                    },
                    {
                      'month': '2025-08',
                      'paidKrw': 1000,
                      'visitCount': 1,
                      'withAmount': 1,
                    },
                    {
                      'month': '2025-07',
                      'paidKrw': 95000,
                      'visitCount': 1,
                      'withAmount': 1,
                    },
                  ],
                  onSelect: (delta) => selected = delta,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('4,000원 · 미입력 3건'), findsOneWidget);
      await t.tap(find.text('선택한 달까지 6개월 지출'));
      await t.pumpAndSettle();
      expect(find.text('2025년 12월 · 0원'), findsOneWidget);
      expect(find.text('2025년 11월 · 금액 미입력'), findsOneWidget);
      expect(find.text('2025년 10월 · 방문 없음'), findsOneWidget);
      expect(find.textContaining('2025년 7월'), findsNothing);
      await t.tap(find.text('2025년 12월 · 0원'));
      await t.pumpAndSettle();
      expect(selected, -1);
    },
  );
}
