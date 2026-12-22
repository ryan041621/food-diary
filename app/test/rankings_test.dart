import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/rankings.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'week, month, historic periods, shared rank and region breadcrumbs',
    (tester) async {
      final queries = <Map<String, String>>[];
      final api = DiaryApi(
        Uri.parse('https://example.org'),
        MockClient((req) async {
          final q = req.url.queryParameters;
          if (req.url.path == '/v1/ranking-regions') {
            final name = switch (q['parentId']) {
              null => '서울',
              '서울' => '중구',
              _ => '명동',
            };
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'items': [
                    {'name': name, 'id': name},
                  ],
                }),
              ),
              200,
            );
          }
          expect(req.url.path, '/v1/rankings');
          queries.add(q);
          return http.Response(
            jsonEncode({
              'settlement': q.containsKey('asOf') ? 'final' : 'open',
              'entries': q['regionId'] == '명동'
                  ? []
                  : [
                      {'rank': 1, 'nickname': 'A', 'memberId': 'a', 'xp': 50},
                      {'rank': 1, 'nickname': 'B', 'memberId': 'b', 'xp': 50},
                    ],
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Rankings(api: api, viewer: 'a'),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      expect(queries.last, {'period': 'week'});
      expect(find.text('1위'), findsNWidgets(2));
      expect(find.text('내 순위 1위 · 50 XP'), findsOneWidget);
      await tap(find.byTooltip('이전 기간'));
      expect(DateTime.parse(queries.last['asOf']!).weekday, 1);
      expect(find.textContaining('정산 완료'), findsOneWidget);
      await tap(find.byTooltip('다음 기간'));
      expect(queries.last.containsKey('asOf'), isFalse);
      await tap(find.text('월간'));
      await tap(find.byTooltip('이전 기간'));
      expect(queries.last['asOf'], endsWith('-01'));
      await tap(find.text('전체'));
      expect(queries.last, {'period': 'all'});
      for (final pair in {
        '시도 선택': '서울',
        '시군구 선택': '중구',
        '읍면동 선택': '명동',
      }.entries) {
        await tap(find.text(pair.key));
        await tap(find.text(pair.value));
        expect(queries.last['regionId'], pair.value);
      }
      expect(find.text('내 순위 미집계'), findsOneWidget);
      await tap(find.text('서울'));
      expect(queries.last['regionId'], '서울');
      await tap(find.text('전국'));
      expect(queries.last, {'period': 'all'});
      await tester.pump(const Duration(minutes: 5));
      await tester.pumpAndSettle();
      expect(queries.length, 12);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
