import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/naver_search.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final status in [200, 429, 503]) {
    testWidgets('external results remain separate, status $status', (
      tester,
    ) async {
      var calls = 0;
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((request) async {
          expect(request.url.path, '/v1/search/naver');
          expect(request.url.queryParameters['q'], '서울 & 카페');
          calls++;
          return http.Response(
            jsonEncode({
              'source': 'naver_search',
              'items': [
                {'title': '<b>첫째</b>', 'link': 'javascript:alert(1)'},
                {'title': '둘째', 'link': 'https://example.com/store'},
              ],
            }),
            status,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: NaverSearch(api: api, query: '서울 & 카페'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('출처 네이버'), findsOneWidget);
      expect(calls, 1);
      expect(find.text('새 식당 등록'), findsNothing);
      if (status == 200) {
        expect(
          tester.getTopLeft(find.text('첫째')).dy,
          lessThan(tester.getTopLeft(find.text('둘째')).dy),
        );
        expect(find.textContaining('javascript:'), findsNothing);
        expect(
          find.textContaining('https://example.com/store'),
          findsOneWidget,
        );
      } else {
        expect(
          find.textContaining(status == 429 ? '한도' : '사용할 수 없어요'),
          findsOneWidget,
        );
        expect(find.text('첫째'), findsNothing);
      }
    });
  }

  for (final status in [200, 429, 503]) {
    testWidgets('member can start registration without results ($status)', (
      t,
    ) async {
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((r) async => http.Response('{"items":[]}', status)),
      );
      RegistrationRequest? result;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await Navigator.push<RegistrationRequest>(
                    context,
                    MaterialPageRoute<RegistrationRequest>(
                      builder: (_) => NaverSearch(
                        api: api,
                        query: 'Cafe',
                        canRegister: true,
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.tap(find.text('새 식당 등록'));
      await t.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.reference, isNull);
    });
  }
}
