import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/visit_reviews.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('review validation, retry, XP, visibility and deletion', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final items = <Json>[];
    String? photo;
    final api = DiaryApi(
      Uri.parse('https://example.org'),
      MockClient((request) async {
        final path = request.url.path;
        if (path == '/v1/stores/s/menus')
          return http.Response('{"menus":[{"id":"m","name":"Soup"}]}', 200);
        if (path == '/v1/visits/v/reviews')
          return http.Response(jsonEncode({'items': items}), 200);
        if (path.startsWith('/v1/food-photos/')) {
          if (request.method == 'GET') return http.Response.bytes(png, 200);
          photo ??= request.url.pathSegments.last;
          expect(request.url.pathSegments.last, photo);
          return http.Response('{}', 201);
        }
        if (path == '/v1/reviews') {
          requests.add(request);
          final data = jsonDecode(request.body);
          expect(data['foodUploadId'], photo);
          expect(data['visibility'], 'private');
          expect(data['stars'], 4);
          if (requests.length == 1) return http.Response('{}', 503);
          items.add({...data, 'id': 'r', 'menuName': 'Soup'});
          return http.Response(
            '{"xpGranted":40,"missionXp":10,"xpStatus":"awarded"}',
            201,
          );
        }
        expect(path, '/v1/reviews/r');
        if (request.method == 'DELETE') {
          items.clear();
        } else {
          expect(request.method, 'PATCH');
          final patch = jsonDecode(request.body);
          if (patch.containsKey('stars')) {
            expect(patch['oldStars'], 4);
            items.single['stars'] = patch['stars'];
            items.single['body'] = patch['body'];
          } else {
            items.single['visibility'] = patch['visibility'];
          }
        }
        return http.Response('{}', 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: VisitReviews(
          api: api,
          visit: const {
            'id': 'v',
            'storeId': 's',
            'storeName': 'Cafe',
            'recordedDate': '2026-12-11',
          },
          pickPhoto: () async =>
              MealPhoto('food.png', 'image/png', Uint8List.fromList(png)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final finder = find.text(label);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap('비공개 리뷰 저장');
    expect(find.textContaining('대표 메뉴, 별점'), findsOneWidget);
    expect(requests, isEmpty);
    await tap('Soup');
    await tester.tap(find.byTooltip('4점'));
    await tester.pumpAndSettle();
    await tap('음식 사진 1장 선택');
    await tap('비공개 리뷰 저장');
    await tap('비공개 리뷰 저장');
    expect(requests.length, 2);
    expect(
      requests.first.headers['Idempotency-Key'],
      requests.last.headers['Idempotency-Key'],
    );
    expect(find.textContaining('+40 XP'), findsOneWidget);
    expect(find.textContaining("미션 +10 XP"), findsOneWidget);
    await tap('공개로 변경');
    await tap('확인');
    expect(items.single['visibility'], 'public');
    await tap('리뷰 수정');
    await tester.tap(find.byTooltip('수정 5점'));
    await tester.enterText(
      find.widgetWithText(TextField, '한줄평 수정'),
      'excellent',
    );
    await tap('수정 저장');
    expect(items.single['stars'], 5);
    expect(items.single['body'], 'excellent');
    expect(items.single['visibility'], 'public');
    await tap('삭제');
    await tap('확인');
    expect(items, isEmpty);
  });

  for (final scenario in ['denied', 'replace', 'failure', 'verified']) {
    testWidgets('optional GPS capture $scenario', (tester) async {
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
      final photo = MealPhoto('test.png', 'image/png', png);
      int saved = 0, verified = 0;
      String? uploadId;
      final api = DiaryApi(
        Uri.parse('https://example.org'),
        MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/menus'))
            return http.Response('{"menus":[{"id":"m","name":"Soup"}]}', 200);
          if (path.endsWith('/capture-token'))
            return http.Response('{"token":"ticket"}', 201);
          if (path.contains('/food-photos/')) return http.Response('{}', 201);
          if (path == '/v1/reviews') {
            saved++;
            final body = jsonDecode(req.body) as Json;
            expect(body.containsKey('latitude'), isFalse);
            uploadId = body['foodUploadId'] as String;
            return http.Response('{"xpGranted":40}', 201);
          }
          if (path.endsWith('/verification')) {
            verified++;
            expect(saved, 1);
            expect(req.method, 'PUT');
            expect(jsonDecode(req.body)['uploadId'], uploadId);
            return http.Response(
              '{"verification":"verified"}',
              scenario == 'failure' ? 503 : 200,
            );
          }
          return http.Response('{"items":[]}', 200);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: VisitReviews(
            api: api,
            visit: {
              'id': 'v',
              'storeId': 's',
              'storeName': 'Cafe',
              'recordedDate': koreanDate(DateTime.now()),
            },
            pickPhoto: () async => photo,
            capture: () async => (
              photo: photo,
              position: scenario == 'denied'
                  ? null
                  : <String, dynamic>{
                      'latitude': 37,
                      'longitude': 127,
                      'accuracyM': 4,
                    },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        if (finder.evaluate().isEmpty)
          await tester.drag(find.byType(ListView), const Offset(0, -350));
        await tester.pumpAndSettle();
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Soup'));
      await tap(find.byTooltip('4점'));
      await tap(find.text('위치 사용에 동의하고 촬영'));
      if (scenario == 'replace') await tap(find.text('사진 교체'));
      await tap(find.text('비공개 리뷰 저장'));
      expect(saved, 1);
      expect(verified, ['verified', 'failure'].contains(scenario) ? 1 : 0);
      if (scenario == 'failure')
        expect(find.textContaining('리뷰는 저장됐어요'), findsOneWidget);
      if (scenario == 'verified') expect(find.text('인증된 방문'), findsOneWidget);
    });
  }
}
