import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/activity_data.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/meal_tools.dart';

Json row(
  String id,
  int day,
  String place,
  int? amount,
  List<(String, int)> meals,
) => {
  'id': id,
  'storeId': place,
  'storeName': place == 'B' ? 'A' : place,
  'recordedDate': iso(DateTime.utc(2024, 1, day)),
  'paidKrw': amount,
  'reviews': [
    for (final m in meals) {'menuName': m.$1, 'stars': m.$2},
  ],
};
void main() {
  final data = ActivityData(DateTime.utc(2024), DateTime.utc(2024, 1, 31), [
    row('a', 1, 'A', 10000, [('Soup', 1), (' Tea ', 5), ('TEA', 4)]),
    row('b', 1, 'A', 10000, []),
    row('c', 1, 'B', 0, [('Cake', 5)]),
    row('d', 2, 'A', null, [('Soup', 4)]),
    row('e', 6, 'C', null, [('Weekend', 4)]),
    row('f', 7, 'C', 12000, [('Weekend', 5)]),
    row('g', 10, 'A', null, [('soup', 5)]),
    row('h', 19, 'D', 100000, [('Soup', 3)]),
    row('i', 31, 'A', 8000, [('Tea', 4)]),
    row('j', 32, 'Out', 500000, []),
  ]);
  final list = reports(data, {'A'});
  test('60 distinct reports over inclusive period, crossing a week and missing values', () {
    expect(list.length, 60);
    expect(list.map((r) => r.title).toSet().length, 60);
    expect(data.rows.length, 9);
    expect(data.days.length, 7);
    expect(sum(amounts(data.rows)), 140000);
    expect(data.menus['tea']!.length, 2);
    expect(list[0].calculate().first.name, '2024-01-19');
    expect(list[2].calculate().first.rows.single['id'], 'i');
    expect(list[4].calculate().first.value, '10,000원');
    expect(
      list[8].calculate().first.rows.every((r) => dayOf(r) != '2024-01-01'),
      true,
    );
    expect(list[15].calculate().single.name, 'C');
    expect(list[17].calculate().single.rows.length, 5);
    expect(list[18].calculate().single.name, 'C');
    expect(list[20].calculate().length, 2);
    expect(list[21].calculate().length, 1);
    expect(list[40].calculate().single.rows.length, 2);
    expect(list[42].calculate().single.rows.single['id'], 'c');
    expect(list[45].calculate().single.rows.length, 2);
    expect(list[47].calculate().single.rows.single['id'], 'a');
    expect(list[48].calculate().single.value, '2곳');
    expect(list[50].calculate().last.value, '2 · 5 감소');
    expect(list[54].calculate().last.value, '108,000원 · 76,000원 증가');
  });
  final empty = reports(
    ActivityData(DateTime.utc(2024), DateTime.utc(2024), []),
    {},
  );
  for (final (i, r) in list.indexed) {
    test('${i + 40} ${r.title} has traceable visits and handles no data', () {
      expect(empty[i].calculate(), isEmpty);
      final results = r.calculate();
      expect(results, isNotEmpty);
      for (final f in results) {
        expect(f.rows.every(data.rows.contains), true);
        expect(f.rows.toSet().length, f.rows.length);
        expect(f.value.contains(RegExp('NaN|Infinity|null')), isFalse);
        expect(f.score.isFinite, true);
      }
    });
  }
  test('streaks deduplicate a day, break at gaps, cross leap day and year', () {
    expect(data.streaks(0).first.length, 2);
    expect(data.streaks(1).first.length, 2);
    expect(data.streaks(2).first.length, 1);
    expect(data.streaks(3).first.start, DateTime.utc(2024, 1, 7));
    expect(
      runs(['2024-03-01', '2024-02-28', '2024-02-29', '2024-02-29'])
          .single
          .length,
      3,
    );
    expect(runs(['2024-01-01', '2023-12-31']).single.length, 2);
    expect(runs([]), isEmpty);
  });
  test(
    'odd comparison omits midpoint, keeps missing amounts distinct from zero',
    () {
      final x = ActivityData(DateTime.utc(2024), DateTime.utc(2024, 1, 3), [
        row('a', 1, 'A', 0, []),
        row('b', 2, 'B', 999, []),
        row('c', 3, 'C', null, []),
      ]);
      final results = reports(x, {});
      expect(results[54].calculate().first.value, '0원');
      expect(results[54].calculate().last.value, '자료 없음');
      expect(results[58].calculate().last.value, contains('100.0%p 감소'));
    },
  );
  final cases = [
    (['10,000', '3'], '1명은 3,334원, 2명은 3,333원'),
    (['7000', '4000', '2'], '9,000원'),
    (['30000', '3', '20000'], '받을 금액 약 10,000원'),
    (['30000', '1500', '20', '2000'], '정률이 500원'),
    (['15000', '3000', '16000', '0'], '포장이 2,000원'),
    (['9000', '12000', '3000'], '최소 결제 15,000원'),
    (['4500', '300', '3000', '100'], 'A의 단가'),
    (['50000', '6000', '12'], '9회부터'),
    (['10000', '3500'], '2끼 가능 · 잔액 3,000원'),
    (['100000', '10000', '3'], '30,000원'),
  ];
  for (final (i, tool) in mealTools.indexed) {
    test('${100 + i} ${tool.name} rejects invalid amounts and calculates', () {
      final c = cases[i];
      expect(tool.calculate(c.$1), contains(c.$2));
      expect(
        () => tool.calculate(['-1', ...c.$1.skip(1)]),
        throwsFormatException,
      );
    });
  }
  test('invalid groups and percentage limits', () {
    expect(() => mealTools[0].calculate(['1000', '0']), throwsFormatException);
    expect(
      () => mealTools[3].calculate(['1', '2', '101', '5']),
      throwsFormatException,
    );
    expect(
      () => mealTools[2].calculate(['100', '3', '200']),
      throwsFormatException,
    );
  });
}
