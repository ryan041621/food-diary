import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/public_feed.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'guest search and signed-in block and unblock refresh the public feed',
    (tester) async {
      bool blocked = false;
      String? query;
      int photos = 0;
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((request) async {
          switch (request.url.path) {
            case '/v1/feed':
              query = request.url.queryParameters['q'];
              return http.Response(
                jsonEncode({
                  'items': blocked
                      ? []
                      : [
                          {
                            'id': 'r',
                            'memberId': 'a',
                            'nickname': 'Writer',
                            'menuName': 'Soup',
                            'stars': 5,
                            'storeName': 'Cafe',
                            'createdAt': '2026-12-11T18:00:00Z',
                            'body': 'Delicious',
                          },
                        ],
                  'nextCursor': null,
                }),
                200,
              );
            case '/v1/reviews/r/photo':
              photos++;
              return http.Response('', 404);
            case '/v1/me/blocks':
              return http.Response(
                jsonEncode({
                  'items': blocked
                      ? [
                          {'id': 'a', 'nickname': 'Writer'},
                        ]
                      : [],
                }),
                200,
              );
            case '/v1/members/a/block':
              blocked = request.method == 'PUT';
              return http.Response('', 204);
            default:
              throw StateError(request.url.path);
          }
        }),
      );
      Future<void> open(String? viewer) async {
        await tester.pumpWidget(
          MaterialApp(
            home: PublicFeed(key: ValueKey(viewer), api: api, viewer: viewer),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await open(null);
      expect(find.text('차단'), findsNothing);
      expect(find.text('Writer · 2026-12-12'), findsOneWidget);
      expect(find.text('Soup · ★ 5점'), findsOneWidget);
      expect(photos, 1);
      await tester.enterText(find.byType(TextField), '서울 & 카페');
      await tester.tap(find.byTooltip('리뷰 검색'));
      await tester.pumpAndSettle();
      expect(query, '서울 & 카페');
      await open('b');
      await tap('차단');
      await tap('확인');
      expect(blocked, isTrue);
      expect(find.text('Delicious'), findsNothing);
      await tap('차단 관리');
      await tap('차단 해제');
      await tap('확인');
      expect(blocked, isFalse);
      await tap('리뷰 보기');
      expect(find.text('Delicious'), findsOneWidget);
    },
  );
}
