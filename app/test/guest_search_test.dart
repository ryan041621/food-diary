import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/guest_search.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'guest can search without reviews and fallback stays labelled and deduplicated',
    (tester) async {
      final calls = <String>[];
      final api = DiaryApi(
        Uri.parse('https://example.org'),
        MockClient((req) async {
          calls.add(req.url.path);
          expect(req.headers['Authorization'], isNull);
          if (req.url.path == '/v1/feed') {
            expect(req.url.queryParameters['q'], '서울 & Cafe');
            final review = {
              'storeId': 's',
              'storeName': 'Cafe',
              'menuName': 'Tea',
            };
            return http.Response(
              jsonEncode({
                'items': [review, review],
              }),
              200,
            );
          }
          if (req.url.path == '/v1/stores/s')
            return http.Response(
              '{"store":{"id":"s","name":"Cafe","address":"City","reviewCount":0},"menus":[]}',
              200,
            );
          switch (req.url.queryParameters['q']) {
            case '서울 & Cafe':
              return http.Response('{"code":"GUEST_SEARCH_PENDING"}', 503);
            case 'error':
              return http.Response('{"message":"Offline"}', 503);
            default:
              return http.Response(
                '{"stores":[{"id":"s","name":"Cafe","address":"City","menu":"Tea","price":0}]}',
                200,
              );
          }
        }),
      );
      await tester.pumpWidget(MaterialApp(home: GuestSearch(api: api)));
      Future<void> search(String text) async {
        await tester.enterText(find.byType(TextField), text);
        await tester.pump();
        await tester.tap(find.text('검색'));
        await tester.pumpAndSettle();
      }

      await search('   ');
      expect(calls, isEmpty);
      await search('서울 & Cafe');
      expect(find.textContaining('최신 공개 리뷰'), findsOneWidget);
      expect(find.text('Cafe'), findsOneWidget);
      await search('error');
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('Cafe'), findsNothing);
      await search('Tea');
      expect(find.textContaining('최신 공개 리뷰'), findsNothing);
      expect(find.text('City · Tea · 0원'), findsOneWidget);
      await tester.tap(find.text('Cafe'));
      await tester.pumpAndSettle();
      expect(find.textContaining('공개 리뷰 0개'), findsOneWidget);
      expect(calls, [
        '/v1/search',
        '/v1/feed',
        '/v1/search',
        '/v1/search',
        '/v1/stores/s',
      ]);
    },
  );

  testWidgets('empty registered results show Naver results inline', (
    tester,
  ) async {
    final calls = <String>[];
    final api = DiaryApi(
      Uri.parse('https://example.org'),
      MockClient((req) async {
        calls.add(req.url.path);
        if (req.url.path == '/v1/search/naver') {
          expect(req.url.queryParameters['q'], '강남 김밥');
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'title': '<b>김밥</b>천국',
                  'category': '분식',
                  'roadAddress': '서울 강남구 1',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{"stores":[]}', 200);
      }),
    )..naverEnabled = true;
    await tester.pumpWidget(MaterialApp(home: GuestSearch(api: api)));
    await tester.enterText(find.byType(TextField), '강남 김밥');
    await tester.pump();
    await tester.tap(find.text('검색'));
    await tester.pumpAndSettle();
    expect(calls, ['/v1/search', '/v1/search/naver']);
    expect(find.textContaining('등록된 식당은 없어요'), findsOneWidget);
    expect(find.text('김밥천국'), findsOneWidget);
    expect(find.text('분식\n서울 강남구 1'), findsOneWidget);
    expect(find.textContaining('검색 결과가 없어요'), findsNothing);
    await tester.enterText(find.byType(TextField), '강남');
    await tester.pump();
    expect(find.text('김밥천국'), findsNothing);
  });
}
