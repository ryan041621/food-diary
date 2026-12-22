import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/restaurant_history.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'page retry, identical restaurant names, menu filtering and private notes',
    (t) async {
      final months = <String>[];
      int reads = 0;
      final api = DiaryApi(
        Uri.parse('https://app.example'),
        MockClient((r) async {
          expect(r.method, 'GET');
          if (r.url.path == '/v1/visits/one') {
            reads++;
            return http.Response('{"privateNote":"private"}', 200);
          }
          if (r.url.path == '/v1/stores/a') return http.Response('{}', 404);
          if (r.url.path == '/v1/search/map-stores') {
            expect(r.url.query, isEmpty);
            return http.Response('{"stores":[],"truncated":false}', 200);
          }
          final month = r.url.queryParameters['month']!;
          months.add(month);
          if (months.length == 2) return http.Response('{}', 503);
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': month,
                  'storeId': 'a',
                  'storeName': 'Cafe',
                  'paidKrw': month == '2026-02' ? 0 : null,
                  'recordedDate': '$month-01',
                  'reviews': [
                    {'menuName': 'Soup', 'stars': 4},
                  ],
                },
              ],
            }),
            200,
          );
        }),
      );
      await t.pumpWidget(
        MaterialApp(
          home: RestaurantHistory(
            api: api,
            month: '2026-03',
            history: const [
              {'month': '2026-04'},
              {'month': '2026-01'},
              {'month': '2026-02'},
            ],
            visits: const [
              {
                'id': 'two',
                'storeId': 'b',
                'storeName': 'Cafe',
                'paidKrw': 800,
                'recordedDate': '2026-03-05',
              },
              {
                'id': 'one',
                'storeId': 'a',
                'storeName': 'Cafe',
                'paidKrw': 1000,
                'recordedDate': '2026-03-01',
              },
            ],
          ),
        ),
      );
      Future<void> tap(String label) async {
        await Scrollable.ensureVisible(
          t.element(find.text(label)),
          alignment: 0.5,
        );
        await t.pumpAndSettle();
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      await tap('이전 기록 더 보기 (최대 3개월씩)');
      await tap('이전 기록 다시 불러오기');
      expect(months, ['2026-02', '2026-01', '2026-01']);
      expect(find.textContaining('식당 2곳 · 방문 4건'), findsOneWidget);
      expect(find.text('Cafe'), findsNWidgets(2));
      await tap('방문 많은 순');
      expect(
        t.getTopLeft(find.textContaining('3회')).dy,
        lessThan(t.getTopLeft(find.textContaining('1회')).dy),
      );
      await t.enterText(find.byType(TextField), 'soup');
      await t.pumpAndSettle();
      expect(
        find.textContaining('합계 1,000원 · 평균 500원 · 미입력 1건'),
        findsOneWidget,
      );
      await tap('방문 식당 지도');
      expect(find.text('2026년 1월 – 2026년 3월'), findsOneWidget);
      expect(find.text('전체 1곳 · 위치 확인 0곳'), findsOneWidget);
      expect(find.textContaining('방문 3회'), findsOneWidget);
      expect(find.textContaining('지도에 표시할 식당이 아직'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('soup'), findsOneWidget);
      await tap('Cafe');
      expect(reads, 0);
      await tap('3월 1일 (일) · 1,000원');
      expect(find.text('private'), findsOneWidget);
      expect(reads, 1);
      await tap('다시 방문 기록하기');
      expect(find.textContaining('영업 중인 식당을 찾을 수 없어요'), findsOneWidget);
    },
  );
}
