import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/monthly_tastes.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test(
    'frequency counts visits, rating counts individual reviews including ties',
    () {
      final stats = MonthlyTastes([
        {
          'storeName': 'Cafe',
          'recordedDate': '2026-12-10',
          'reviews': [
            {'menuName': ' Tea ', 'stars': 2},
            {'menuName': 'TEA', 'stars': 4},
            {'menuName': 'Cake', 'stars': 5},
          ],
        },
        {
          'storeName': 'Other',
          'recordedDate': '2026-12-10',
          'reviews': [
            {'menuName': 'tea', 'stars': 3},
            {'menuName': 'Milk', 'stars': 5},
          ],
        },
        {'storeName': 'Other', 'recordedDate': '2026-12-11'},
      ]);
      expect(stats.rating, '평균 별점 ★ 3.8 · 리뷰 5개');
      expect(stats.frequent.first.name, 'Tea');
      expect(stats.frequent.first.visits, 2);
      expect(stats.frequent.first.entries.length, 3);
      expect(stats.frequent.first.average, 3);
      expect(stats.favorites.map((m) => m.name), ['Cake', 'Milk', 'Tea']);
      expect(leader(['Cafe', 'Other'], 2, '곳'), 'Cafe 외 1곳 · 각 2회');
      expect(MonthlyTastes([]).rating, '아직 평가한 메뉴가 없어요');
    },
  );
  testWidgets('all menus are reachable when more than five share a rank', (
    t,
  ) async {
    final stats = MonthlyTastes([
      {
        'storeName': 'A',
        'recordedDate': '2026-12-11',
        'reviews': [
          for (var i = 1; i <= 6; i++) {'menuName': 'Dish $i', 'stars': 4},
        ],
      },
    ]);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [MenuRanking(tastes: stats)]),
        ),
      ),
    );
    expect(find.text('Dish 6'), findsNothing);
    await t.ensureVisible(find.text('메뉴 6개 모두 보기'));
    await t.tap(find.text('메뉴 6개 모두 보기'));
    await t.pumpAndSettle();
    expect(find.text('Dish 6'), findsOneWidget);
    await t.ensureVisible(find.text('상위 5개만 보기'));
    await t.tap(find.text('상위 5개만 보기'));
    await t.pumpAndSettle();
    expect(find.text('Dish 6'), findsNothing);
  });
}
