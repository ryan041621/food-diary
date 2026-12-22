import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/visit_calendar.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'monthly search, missing amounts, editing and calendar selection',
    (t) async {
      int? paid;
      int loads = 0;
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((r) async {
          final cafe = {
            'id': 'c',
            'recordedDate': '2024-02-19',
            'storeName': 'Cafe',
            'paidKrw': paid,
            'expenseVersion': 1,
            'reviews': [
              {'menuName': 'Tea'},
              {'menuName': 'Tea latte'},
            ],
          };
          if (r.url.path == '/v1/visits/c') {
            if (r.method == 'PATCH')
              paid = jsonDecode(r.body)['paidKrw'] as int;
            return http.Response(jsonEncode(cafe), 200);
          }
          expect(r.url.path, '/v1/visits');
          loads++;
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'd',
                  'recordedDate': '2024-02-22',
                  'storeName': 'Deli',
                  'paidKrw': 0,
                },
                cafe,
                {
                  'id': 'b',
                  'recordedDate': '2024-02-19',
                  'storeName': 'Bakery',
                  'paidKrw': 1500,
                },
              ],
            }),
            200,
          );
        }),
      );
      await t.pumpWidget(
        MaterialApp(
          home: VisitCalendar(api: api, initialMonth: '2024-02'),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        await t.ensureVisible(find.text(label));
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      expect(find.text('월 방문 3건 · 합계 1,500원 · 미입력 1건'), findsOneWidget);
      await tap('목록 검색');
      expect(find.text('결과 3건 · 1,500원'), findsOneWidget);
      await tap('모든 요일');
      await tap('목요일');
      expect(find.text('결과 1건 · 0원'), findsOneWidget);
      await tap('최근순');
      await tap('높은 금액순');
      await t.tap(find.byTooltip('목록 조건 초기화'));
      await t.pumpAndSettle();
      expect(find.text('결과 3건 · 1,500원'), findsOneWidget);
      expect(find.text('최근순'), findsOneWidget);
      await t.tap(find.byTooltip('기간·금액 필터'));
      await t.pumpAndSettle();
      await tap('기간 고르기');
      for (final day in ['5', '22']) {
        await t.tap(
          find.descendant(
            of: find.byType(DateRangePickerDialog),
            matching: find.text(day),
          ).first,
        );
        await t.pumpAndSettle();
      }
      await t.tap(
        find.descendant(
          of: find.byType(DateRangePickerDialog),
          matching: find.text('적용'),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('2월 5일 ~ 22일'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, '최대 금액'), '0');
      await tap('적용');
      expect(find.text('결과 1건 · 0원'), findsOneWidget);
      expect(find.text('기간·금액 적용 중'), findsOneWidget);
      await tap('결제액 미입력만');
      expect(find.text('2024년 2월 22일 (목) · Deli'), findsNothing);
      expect(find.text('2024년 2월 19일 (월) · Cafe'), findsOneWidget);
      await tap('지출 수정');
      await t.enterText(find.byType(TextField), '3500');
      await tap('지출 저장');
      expect(paid, 3500);
      expect(find.text('조건에 맞는 방문이 없어요.'), findsOneWidget);
      await tap('결제액 미입력만');
      await t.enterText(find.byType(TextField), ' TEA ');
      await t.pumpAndSettle();
      expect(find.text('결과 1건 · 3,500원'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'caf');
      await t.pumpAndSettle();
      await tap('2024년 2월 19일 (월) · Cafe');
      expect(find.text('2024년 2월 19일 (월) · 방문 2건'), findsOneWidget);
      expect(find.text('일 합계 · 5,000원'), findsOneWidget);
      expect(find.text('월 방문 3건 · 합계 5,000원'), findsOneWidget);
      expect(loads, 2);
    },
  );
  testWidgets(
    'calendar loads only the selected day photos and lists a payment once',
    (tester) async {
      final fetched = <String>[];
      var refreshed = false;
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((request) async {
          final path = request.url.path;
          if (path.startsWith('/v1/food-photos/')) {
            fetched.add(path.split('/').last);
            return http.Response('', 503);
          }
          if (path == '/v1/visits/v/reviews') {
            refreshed = true;
            return http.Response('{"items":[]}', 200);
          }
          if (path == '/v1/stores/s/menus')
            return http.Response('{"menus":[]}', 200);
          expect(path, '/v1/visits');
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'v2',
                  'storeName': 'Cafe',
                  'recordedDate': '2024-02-25',
                  'paidKrw': 2000,
                  'reviews': [
                    {
                      'menuName': 'Coffee',
                      'foodUploadId': 'coffee',
                      'stars': 3,
                    },
                  ],
                },
                {
                  'id': 'v',
                  'storeId': 's',
                  'storeName': 'Bistro',
                  'recordedDate': '2024-02-12',
                  'paidKrw': 5000,
                  'reviews': refreshed
                      ? []
                      : [
                          {
                            'menuName': 'Soup',
                            'foodUploadId': 'soup',
                            'stars': 5,
                          },
                          {
                            'menuName': 'Salad',
                            'foodUploadId': 'salad',
                            'stars': 4,
                          },
                        ],
                },
              ],
            }),
            200,
          );
        }),
      )..reviewsEnabled = true;
      await tester.pumpWidget(
        MaterialApp(
          home: VisitCalendar(api: api, initialMonth: '2024-02'),
        ),
      );
      await tester.pumpAndSettle();
      expect(fetched, ['coffee']);
      await tester.ensureVisible(find.text('사진 다시 불러오기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('사진 다시 불러오기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('12'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Salad'),
        80,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('5,000원'), findsOneWidget);
      expect(find.text('★ 5점'), findsOneWidget);
      expect(find.text('★ 4점'), findsOneWidget);
      expect(find.text('Coffee'), findsNothing);
      expect(fetched, ['coffee', 'coffee', 'soup', 'salad']);
      await tester.tap(find.text('Bistro'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('2024년 2월 12일 (월) · 방문 1건'), findsOneWidget);
      expect(find.text('리뷰 쓰기'), findsOneWidget);
      expect(find.text('Soup'), findsNothing);
      expect(find.text('Salad'), findsNothing);
    },
  );
  testWidgets('leap day, same day visits and empty month', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((request) async {
        final month = request.url.queryParameters['month'];
        expect(request.url.path, '/v1/visits');
        return http.Response(
          jsonEncode({
            'items': month == '2024-02'
                ? [
                    {
                      'recordedDate': '2024-02-29',
                      'storeName': 'Cafe',
                      'paidKrw': 0,
                    },
                    {
                      'recordedDate': '2024-02-29',
                      'storeName': 'Bakery',
                      'paidKrw': null,
                    },
                    {
                      'recordedDate': '2024-02-01',
                      'storeName': 'Deli',
                      'paidKrw': 2500,
                    },
                  ]
                : [],
          }),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: VisitCalendar(api: api, initialMonth: '2024-02'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2024년 2월 29일 (목) · 방문 2건'), findsOneWidget);
    expect(find.text('0원'), findsOneWidget);
    expect(find.text('결제액 미입력'), findsOneWidget);
    await tester.tap(find.byTooltip('이전 기록일'));
    await tester.pumpAndSettle();
    expect(find.text('2024년 2월 1일 (목) · 방문 1건'), findsOneWidget);
    await tester.tap(find.byTooltip('다음 기록일'));
    await tester.pumpAndSettle();
    expect(find.text('2024년 2월 29일 (목) · 방문 2건'), findsOneWidget);
    await tester.tap(find.text('2024년 2월'));
    await tester.pumpAndSettle();
    expect(find.text('방문 날짜로 이동'), findsOneWidget);
    Navigator.pop(tester.element(find.byType(DatePickerDialog)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();
    expect(find.text('Deli'), findsOneWidget);
    expect(find.text('Cafe'), findsNothing);
    await tester.tap(find.text('이전 달'));
    await tester.pumpAndSettle();
    expect(find.text('2024년 1월'), findsOneWidget);
    expect(find.text('이 달에 저장한 방문이 없어요.'), findsOneWidget);
  });
}
