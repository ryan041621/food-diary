import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_hub.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const id = '11111111-1111-4111-8111-111111111111';
  final saved = SavedStores('fixture');
  setUp(saved.clear);
  test('saved restaurants are scoped to one account', () {
    saved.toggle(id);
    expect(SavedStores('fixture').read(), {id});
    expect(SavedStores('other').read(), isEmpty);
    saved.toggle(id);
    expect(saved.read(), isEmpty);
  });
  testWidgets('favorite uses current address and can be removed', (t) async {
    saved.toggle(id);
    int attempts = 0;
    final api = DiaryApi(
      Uri.parse('https://app.example'),
      MockClient((r) async {
        expect(r.url.path, '/v1/stores/$id');
        if (++attempts == 1) return http.Response('{}', 503);
        return http.Response(
          jsonEncode({
            'store': {'name': 'Cafe', 'address': 'New Road', 'id': id},
          }),
          200,
        );
      }),
    );
    await t.pumpWidget(
      MaterialApp(
        home: DiaryHub(api: api, saved: saved, favorites: true),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('식당 다시 불러오기'));
    await t.pumpAndSettle();
    expect(find.text('New Road'), findsOneWidget);
    await t.tap(find.byTooltip('즐겨찾기 해제'));
    await t.pumpAndSettle();
    expect(saved.read(), isEmpty);
    expect(find.textContaining('별표'), findsOneWidget);
  });
  testWidgets(
    'mobile monthly report counts visits once and averages real ratings',
    (t) async {
      t.view.physicalSize = const Size(320, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      int calls = 0;
      final api = DiaryApi(
        Uri.parse('https://app.example'),
        MockClient((r) async {
          expect(r.url.queryParameters.containsKey('month'), true);
          calls++;
          return http.Response(
            jsonEncode({
              'items': calls > 1
                  ? []
                  : [
                      {
                        'storeId': id,
                        'storeName': 'Cafe',
                        'paidKrw': 12500,
                        'recordedDate': '2026-01-02',
                        'reviews': [
                          {'menuName': 'Soup', 'stars': 3},
                          {'menuName': 'Tea', 'stars': 5},
                        ],
                      },
                      {
                        'storeId': id,
                        'storeName': 'Cafe',
                        'recordedDate': '2026-01-02',
                        'reviews': [],
                      },
                      {
                        'storeId': 'other',
                        'storeName': 'Bistro',
                        'paidKrw': 0,
                        'recordedDate': '2026-01-03',
                        'reviews': [
                          {'menuName': 'Soup', 'stars': 5},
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
          home: DiaryHub(api: api, saved: saved, favorites: false),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('방문 3회  ·  식당 2곳  ·  2일 기록'), findsOneWidget);
      expect(find.text('월 지출 12,500원 · 평균 6,250원'), findsOneWidget);
      await t.tap(find.text('Cafe'));
      await t.pumpAndSettle();
      expect(find.text('이 달 합계 12,500원'), findsOneWidget);
      expect(find.text('2026-01-02'), findsNWidgets(2));
      await t.tap(find.text('Cafe'));
      await t.pumpAndSettle();
      expect(find.text('2회'), findsOneWidget);
      expect(find.text('요일별 방문 횟수'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Soup'), 140);
      expect(find.text('평가 2회'), findsOneWidget);
      expect(find.text('★ 4.0'), findsOneWidget);
      await t.tap(find.byTooltip('이전 달'));
      await t.pumpAndSettle();
      expect(find.textContaining('방문이 없어요'), findsOneWidget);
      expect(find.text('Soup'), findsNothing);
    },
  );
}
