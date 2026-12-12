import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/visit_calendar.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
      await tester.ensureVisible(find.text('Salad'));
      await tester.pumpAndSettle();
      expect(find.text('5000원'), findsOneWidget);
      expect(find.text('★ 5점'), findsOneWidget);
      expect(find.text('★ 4점'), findsOneWidget);
      expect(find.text('Coffee'), findsNothing);
      expect(fetched, ['coffee', 'coffee', 'soup', 'salad']);
      await tester.tap(find.text('Bistro'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('12일 · 방문 1건'), findsOneWidget);
      expect(find.text('Soup'), findsNothing);
      expect(find.text('Salad'), findsNothing);
    },
  );
  testWidgets('leap day, same day visits and empty month', (tester) async {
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
    expect(find.text('29일 · 방문 2건'), findsOneWidget);
    expect(find.text('0원'), findsOneWidget);
    expect(find.text('결제액 미입력'), findsOneWidget);
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();
    expect(find.text('Deli'), findsOneWidget);
    expect(find.text('Cafe'), findsNothing);
    await tester.tap(find.text('이전 달'));
    await tester.pumpAndSettle();
    expect(find.text('2024-01'), findsOneWidget);
    expect(find.text('이 달에 저장한 방문이 없어요.'), findsOneWidget);
  });
}
