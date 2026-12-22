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
      final keys = <String?>[];
      final reactions = <String>[];
      Json? report;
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
                            'tags': ['Clean', 'Good'],
                          },
                        ],
                  'nextCursor': null,
                }),
                200,
              );
            case '/v1/reviews/r/photo':
              photos++;
              return http.Response('', 404);
            case '/v1/members/a/follow':
            case '/v1/reviews/r/like':
              reactions.add(request.method);
              return http.Response('', 204);
            case '/v1/reviews/r/comments':
              if (request.method == 'GET')
                return http.Response('{"items":[],"nextCursor":null}', 200);
              keys.add(request.headers['Idempotency-Key']);
              if (keys.length == 1) return http.Response('{}', 503);
              return http.Response(
                '{"id":"c","memberId":"b","nickname":"Reader","body":"Great"}',
                201,
              );
            case '/v1/reports':
              report = jsonDecode(request.body) as Json;
              return http.Response('{"id":"s","status":"pending"}', 202);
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
      expect(find.text('Clean · Good'), findsOneWidget);
      expect(find.text('차단'), findsNothing);
      expect(find.text('Writer · 12월 12일 (토)'), findsOneWidget);
      expect(find.text('Soup · ★ 5점'), findsOneWidget);
      expect(photos, 1);
      await tap('좋아요 0');
      expect(find.text('로그인하면 좋아요를 남길 수 있어요.'), findsOneWidget);
      expect(reactions, isEmpty);
      await tester.enterText(find.byType(TextField), '서울 & 카페');
      await tester.tap(find.byTooltip('리뷰 검색'));
      await tester.pumpAndSettle();
      expect(query, '서울 & 카페');
      await open('b');
      await tap('좋아요 0');
      await tap('좋아요 취소 1');
      await tap('팔로우');
      await tap('팔로우 취소');
      expect(reactions, ['PUT', 'DELETE', 'PUT', 'DELETE']);
      await tap('댓글');
      await tester.enterText(find.byType(TextField), 'Great');
      await tap('등록');
      expect(find.text('Great'), findsOneWidget);
      await tap('등록');
      expect(keys.length, 2);
      expect(keys.first, isNotNull);
      expect(keys.first, keys.last);
      expect(find.text('Reader'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('차단'), findsNothing);
      await tester.tap(find.byTooltip('더보기'));
      await tester.pumpAndSettle();
      await tap('신고');
      await tester.enterText(find.byType(TextField).last, 'spam');
      await tap('신고 접수');
      expect(report, {
        'entityType': 'review',
        'entityId': 'r',
        'reason': 'spam',
      });
      await tester.tap(find.byTooltip('더보기'));
      await tester.pumpAndSettle();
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
  testWidgets(
    'neighborhood filter keeps search and cursor, cancellation preserves prior region',
    (tester) async {
      final queries = <Map<String, String>>[];
      final api = DiaryApi(
        Uri.parse('https://example.org'),
        MockClient((req) async {
          final params = req.url.queryParameters;
          if (req.url.path == '/v1/ranking-regions') {
            final name = switch (params['parentId']) {
              null => 'Seoul',
              'Seoul' => 'Jung',
              _ => 'Myeong',
            };
            return http.Response(
              jsonEncode({
                'items': [
                  {'name': name, 'id': name},
                ],
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/photo')) return http.Response('', 404);
          expect(req.url.path, '/v1/feed');
          queries.add(params);
          final first =
              params.containsKey('regionId') && !params.containsKey('cursor');
          return http.Response(
            jsonEncode({
              'items': [
                if (first)
                  {
                    'id': 'r',
                    'memberId': 'a',
                    'nickname': 'Writer',
                    'menuName': 'Tea',
                    'stars': 5,
                    'storeName': 'Cafe',
                    'createdAt': '2026-12-11T18:00:00Z',
                  },
              ],
              'nextCursor': first ? 'next' : null,
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(MaterialApp(home: PublicFeed(api: api)));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tester.enterText(find.byType(TextField), 'Tea & Coffee');
      await tap(find.byTooltip('동네 선택'));
      for (final name in ['Seoul', 'Jung', 'Myeong']) {
        await tap(find.text(name));
      }
      expect(queries.last, {'q': 'Tea & Coffee', 'regionId': 'Myeong'});
      await tap(find.byTooltip('동네 선택'));
      await tap(find.text('닫기'));
      expect(queries.length, 2);
      await tap(find.text('리뷰 더 보기'));
      expect(queries.last, {
        'q': 'Tea & Coffee',
        'regionId': 'Myeong',
        'cursor': 'next',
      });
      await tap(find.text('전국 보기'));
      expect(queries.last, {'q': 'Tea & Coffee'});
    },
  );

  testWidgets('no verified regions leaves address search available', (
    tester,
  ) async {
    final api = DiaryApi(
      Uri.parse('https://example.org'),
      MockClient((req) async => http.Response('{"items":[]}', 200)),
    );
    await tester.pumpWidget(MaterialApp(home: PublicFeed(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('동네 선택'));
    await tester.pumpAndSettle();
    expect(find.textContaining('주소를 입력'), findsOneWidget);
    await tester.tap(find.text('닫기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '서울');
    expect(find.text('서울'), findsOneWidget);
  });
}
