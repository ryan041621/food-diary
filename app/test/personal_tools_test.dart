import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_hub.dart';
import 'package:food_diary/visit_calendar.dart';
import 'package:food_diary/visit_csv.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('CSV escapes spreadsheet formulas and quotes, omits sensitive fields and charges once', () {
    final csv = visitCsv([
      {
        'recordedDate': '2026-01-01',
        'storeName': ' =evil,"a"',
        'privateNote': 'SECRET',
        'paidKrw': 12500,
        'reviews': [
          {'menuName': '+Cake', 'stars': 4, 'foodUploadId': 'SECRET'},
          {'menuName': '김치', 'stars': 5},
        ],
      },
      {'recordedDate': '2026-01-02', 'storeName': 'Cafe', 'paidKrw': 0},
      {'recordedDate': '2026-01-03', 'storeName': 'Other', 'paidKrw': null},
    ]);
    expect(csv, startsWith('\ufeff방문일'));
    expect(
      csv,
      contains("\"' =evil,\"\"a\"\"\",12500,2,\"'+Cake (★4) / 김치 (★5)\""),
    );
    expect(csv, contains('"Cafe",0,0,""'));
    expect(csv, contains('"Other",,0,""'));
    expect(csv, isNot(contains('SECRET')));
    expect(csv.split('\r\n').length, 5);
  });
  testWidgets(
    'filters combine, CSV count is filtered, writing a review refreshes list',
    (t) async {
      t.view.physicalSize = const Size(340, 740);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      bool reviewed = false;
      final api = DiaryApi(
        Uri.parse('https://app.example'),
        MockClient((r) async {
          if (r.url.path == '/v1/visits/B/reviews') {
            reviewed = true;
            return http.Response('{"items":[]}', 200);
          }
          if (r.url.path == '/v1/stores/s/menus')
            return http.Response('{"menus":[]}', 200);
          if (r.url.path.startsWith('/v1/food-photos'))
            return http.Response('', 503);
          expect(r.url.path, '/v1/visits');
          return http.Response(
            jsonEncode({
              'items': [
                for (final id in ['A', 'B', 'C'])
                  {
                    'id': id,
                    'recordedDate': '2024-02-01',
                    'storeName': id,
                    'storeId': 's',
                    'paidKrw': id == 'A' ? 0 : null,
                    'reviews': [
                      if (id == 'C' || (id == 'B' && reviewed))
                        {
                          'menuName': 'Soup',
                          'foodUploadId': 'photo',
                          'stars': 5,
                        },
                    ],
                  },
              ],
            }),
            200,
          );
        }),
      )..reviewsEnabled = true;
      await t.pumpWidget(
        MaterialApp(
          home: VisitCalendar(api: api, initialMonth: '2024-02'),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      await tap('목록 검색');
      expect(find.text('월 전체 · 결제액 미입력 2건 · 리뷰 미작성 2건'), findsOneWidget);
      await tap('리뷰 미작성만');
      expect(find.text('2024년 2월 1일 (목) · A'), findsOneWidget);
      expect(find.text('2024년 2월 1일 (목) · C'), findsNothing);
      await tap('결제액 미입력만');
      expect(find.text('2024년 2월 1일 (목) · A'), findsNothing);
      await tap('CSV 저장');
      expect(find.text('2024년 2월 · 방문 1건'), findsOneWidget);
      await tap('취소');
      await t.tap(find.byTooltip('리뷰 작성'));
      await t.pumpAndSettle();
      expect(reviewed, isTrue);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('조건에 맞는 방문이 없어요.'), findsOneWidget);
      expect(find.text('월 전체 · 결제액 미입력 2건 · 리뷰 미작성 1건'), findsOneWidget);
    },
  );
  testWidgets(
    'saved store edit, tag deduplication, plan and note search, confirmed removal',
    (t) async {
      const id = '11111111-1111-4111-8111-111111111111';
      final saved = SavedStores('fixture2');
      Json row = {
        'name': 'Cafe',
        'address': 'Road',
        'active': true,
        'plan': 'saved',
        'tags': '',
        'note': '',
        'revision': 'r',
      };
      Json data() => {
        'ids': [id],
        'details': {id: row},
      };
      saved.accept(data());
      final api = DiaryApi(
        Uri.parse('https://app.example'),
        MockClient((r) async {
          if (r.url.path == '/v1/stores/$id')
            return http.Response(
              jsonEncode({
                'store': {
                  'id': id,
                  'name': 'Cafe',
                  'address': 'Road',
                  'averageRating': null,
                  'reviewCount': 0,
                },
                'menus': [],
              }),
              200,
            );
          expect(r.url.path, '/v1/me/favorite-details');
          final d = jsonDecode(r.body) as Json;
          expect(d['storeId'], id);
          if (d['remove'] == true)
            return http.Response('{"ids":[],"details":{}}', 200);
          expect(d['tags'], 'coffee,brunch');
          expect(d['plan'], 'again');
          row = {...row, ...d};
          return http.Response(jsonEncode(data()), 200);
        }),
      );
      await t.pumpWidget(
        MaterialApp(
          home: DiaryHub(api: api, saved: saved, favorites: true),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        await t.tap(find.text(label).last);
        await t.pumpAndSettle();
      }

      Future<void> edit() async {
        await t.tap(find.byTooltip('분류와 메모 편집'));
        await t.pumpAndSettle();
      }

      await tap('Cafe');
      expect(find.text('식당 정보'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('방문 기록'), findsOneWidget);
      await edit();
      await tap('다시 갈래요');
      await t.enterText(
        find.widgetWithText(TextField, '태그 (쉼표로 구분)'),
        'coffee, brunch,coffee',
      );
      await t.enterText(
        find.widgetWithText(TextField, '나만 보는 메모'),
        'window table',
      );
      await tap('저장');
      await tap('가고 싶어요');
      expect(find.text('Cafe'), findsNothing);
      await tap('다시 갈래요');
      for (final value in ['ROAD', 'window', 'brunch', 'Cafe']) {
        await t.enterText(find.byType(TextField), value);
        await t.pumpAndSettle();
        expect(find.textContaining('window table'), findsOneWidget);
      }
      await edit();
      await tap('즐겨찾기 해제');
      await tap('취소');
      expect(saved.read(), {id});
      await tap('즐겨찾기 해제');
      await tap('해제 확인');
      expect(saved.read(), isEmpty);
    },
  );
}
