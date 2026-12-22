import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/activity_data.dart';
import 'package:food_diary/comparison.dart';
import 'package:food_diary/comparison_page.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/entry_tools.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/testing.dart';

Json row(String date, String store, int? paid, List<int> ratings) => {
  'id': '$date-$store',
  'storeName': '=Cafe',
  'storeId': store,
  'recordedDate': date,
  'paidKrw': paid,
  'reviews': [
    for (final (i, s) in ratings.indexed)
      {'stars': s, 'menuName': i == 0 ? ' Tea ' : 'Bun'},
  ],
};
void main() {
  final visits = [
    row('2024-02-29', 'a', 0, [5, 3]),
    row('2024-03-01', 'a', 100, [2]),
    row('2024-03-01', 'b', null, []),
    row('2024-03-03', 'b', 200, [5]),
  ];
  final data = ActivityData(utcDay('2024-02-29'), utcDay('2024-03-03'), visits);
  final b = Breakdown(data, {'a'});
  test(
    'all 870 presets partition every visit exactly once and handle empty data',
    () {
      final names = <String>{};
      final empty = Breakdown(ActivityData(data.start, data.end, []), {});
      expect(Comparison.fromId(130), isNull);
      expect(Comparison.fromId(1001), isNull);
      for (int n = 131; n <= 1000; n++) {
        final c = Comparison.fromId(n)!;
        expect(c.id, n);
        expect(names.add(c.name), isTrue);
        expect(empty.calculate(c), isEmpty);
        final out = b.calculate(c);
        expect(
          out.expand((r) => r.rows),
          unorderedEquals(visits),
          reason: c.name,
        );
        expect(sum(amounts(out.expand((r) => r.rows))), 300);
        for (final r in out) {
          expect(r.value?.isFinite ?? true, isTrue);
          if (c.metric.unit == '%' && r.value != null)
            expect(r.value, inInclusiveRange(0, 100));
        }
      }
      expect(names.length, 870);
    },
  );
  test('29 reference values include free, unknown and multi-review visits', () {
    final expected = <num>[
      300,
      100,
      100,
      100,
      200,
      150,
      0,
      200,
      200,
      200,
      81.64965809,
      100,
      1,
      1,
      75,
      4,
      75,
      3.75,
      50,
      50,
      25,
      75,
      1,
      1,
      2,
      1,
      1,
      100,
      3,
    ];
    expect(expected.length, Measure.values.length);
    for (final m in Measure.values) {
      expect(
        evaluate(m, visits, 300),
        closeTo(expected[m.index], 1e-6),
        reason: m.label,
      );
      expect(evaluate(m, [], 0), isNull);
    }
    expect(evaluate(Measure.total, [visits[2]], 300), isNull);
    expect(evaluate(Measure.share, [visits.first], 0), isNull);
    expect(evaluate(Measure.total, [visits.first], 0), 0);
    expect(evaluate(Measure.ratingMean, [visits[2]], 0), isNull);
  });
  test(
    'all 30 group labels at leap month boundary and mixed restaurant day',
    () {
      final expected = [
        '2024-03',
        '2024년 1분기',
        '봄',
        '2024-02-26 주',
        '금요일',
        '평일',
        '월초',
        '1일',
        '1주차',
        '그 이전',
        '=Cafe',
        '즐겨찾기',
        '2회',
        '2개월',
        '1일',
        '재방문일',
        '2번째',
        '1일',
        '1일',
        '평일만',
        '2회',
        '2곳',
        '3일',
        '2일',
        '1일',
        '2~3일',
        '2번째',
        '첫 방문과 재방문 모두',
        '전반',
        '2~3일',
      ];
      expect(AxisKey.values.map((k) => b.bucket(k, visits[1])), expected);
      expect(b.bucket(AxisKey.closing, visits.first), '마지막 날');
      expect(b.bucket(AxisKey.store, visits.last), '=Cafe (2)');
      expect(b.bucket(AxisKey.storeHabit, visits.last), '평일과 주말 모두');
    },
  );
  test('CSV neutralizes formulas and excludes visit details', () {
    const c = Comparison(AxisKey.store, Measure.total);
    final csv = comparisonCsv(c, '2024', b.calculate(c));
    expect(csv, contains("'=Cafe"));
    expect(csv, contains(',2,2,100,원\r\n'));
    expect(csv, isNot(contains('Tea')));
    expect(csv, isNot(contains('2024-02-29-a')));
  });
  test('payment grouping, range and unknown-last ordering', () {
    expect(parsePayment(' 2,147,483,647 '), 2147483647);
    for (final v in [
      '1,2',
      '2,147,483,648',
      '-1',
      '1.2',
      '0x10',
      '',
      ',000',
      '12,34,567',
    ]) {
      expect(parsePayment(v), isNull);
    }
    expect(parsePayment('0'), 0);
    for (final s in visitOrders.skip(3)) {
      expect(orderedVisits(visits, s).last, visits[2]);
    }
    expect(orderedVisits(visits, '높은 금액순').first, visits.last);
  });
  testWidgets('odd bill split returns chosen share only', (t) async {
    int? amount;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async {
                amount = await splitPayment(ctx, '2,001');
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('1,000원 입력'), findsOneWidget);
    await t.tap(find.text('1,001원 입력'));
    await t.pumpAndSettle();
    expect(amount, 1001);
  });
  testWidgets('mobile catalogue, pin, baseline, sort, filter and evidence', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 850));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        home: ComparisonPage(
          api: DiaryApi(
            Uri.parse('https://worker.example'),
            MockClient((_) => throw StateError('unexpected request')),
          ),
          data: data,
          saved: {},
          range: '2024',
        ),
      ),
    );
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.byTooltip('보고서 찾기'));
    await t.enterText(find.byType(TextField), '연속 기록 길이 별점 편차');
    await t.pumpAndSettle();
    await tap(find.text('연속 기록 길이 · 별점 편차'));
    expect(find.text('별점 편차'), findsOneWidget);
    await tap(find.byTooltip('이 비교 고정'));
    await tap(find.byTooltip('보고서 찾기'));
    await t.enterText(find.byType(TextField), '주말 총 결제액');
    await t.pumpAndSettle();
    await tap(find.text('평일과 주말 · 총 결제액'));
    expect(find.text('연속 기록 길이 · 별점 편차'), findsOneWidget);
    await tap(find.byTooltip('비교 기준 선택').first);
    expect(find.text('기준 대비 −100원'), findsOneWidget);
    await tap(find.text('높은 순'));
    await tap(find.text('낮은 순'));
    await tap(find.text('1건 이상'));
    await tap(find.text('2건 이상'));
    expect(find.text('주말 · 200원'), findsNothing);
    await tap(find.text('평일 · 100원'));
    expect(find.text('날짜·식당·메뉴 찾기'), findsOneWidget);
  });
}
