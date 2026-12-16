import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/visit_reviews.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final tagging in [false, true]) {
    testWidgets(
      'review validation, retry, XP, visibility and deletion (tags $tagging)',
      (tester) async {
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
              return http.Response(
                '{"submitted":[],"menus":[{"id":"m","name":"Soup"}]}',
                200,
              );
            if (path == '/v1/visits/v/reviews')
              return http.Response(
                jsonEncode({
                  'items': items,
                  if (tagging) 'tagOptions': ['Clean', 'Good'],
                }),
                200,
              );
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
              expect(data.containsKey('tags'), tagging);
              if (tagging) expect(data['tags'], ['Clean']);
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
                expect(patch.containsKey('tags'), tagging);
                if (tagging) {
                  expect(patch['oldTags'], ['Clean']);
                  expect(patch['tags'], ['Good']);
                  items.single['tags'] = patch['tags'];
                }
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
          if (finder.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              finder,
              180,
              scrollable: find.byType(Scrollable).first,
            );
          }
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
        if (tagging) await tap('Clean');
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
        if (tagging) {
          for (final label in ['Clean', 'Good']) {
            final chip = find.descendant(
              of: find.byType(AlertDialog),
              matching: find.text(label),
            );
            await tester.ensureVisible(chip);
            await tester.pumpAndSettle();
            await tester.tap(chip);
            await tester.pumpAndSettle();
          }
        }
        await tap('수정 저장');
        expect(items.single['stars'], 5);
        expect(items.single['body'], 'excellent');
        expect(items.single['visibility'], 'public');
        await tap('삭제');
        await tap('확인');
        expect(items, isEmpty);
      },
    );
  }
  for (final state in [null, 'no_location', 'not_today', 'closed']) {
    testWidgets('pilot without eligible GPS keeps menus and draft ($state)', (
      tester,
    ) async {
      final api = DiaryApi(
        Uri.parse('https://example.org'),
        MockClient((req) async {
          if (req.url.path.endsWith('/menus'))
            return http.Response(
              '{"submitted":[],"menus":[{"id":"m","name":"Soup"}]}',
              200,
            );
          expect(req.url.path, '/v1/visits/v/reviews');
          return http.Response(
            jsonEncode({'items': [], if (state != null) 'gpsStatus': state}),
            200,
          );
        }),
      )..photoPilot = true;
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
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('위치 사용에 동의하고 촬영'), findsNothing);
      expect(find.text('음식 사진 1장 선택'), findsOneWidget);
      if (state == 'no_location')
        expect(find.textContaining('식당 위치가 등록되면'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'draft');
      await tester.ensureVisible(find.text('식당 메뉴 제안하기'));
      await tester.tap(find.text('식당 메뉴 제안하기'));
      await tester.pumpAndSettle();
      expect(find.text('Cafe 메뉴'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('draft'), findsOneWidget);
    });
  }
  for (final scenario in [
    'denied',
    'replace',
    'failure',
    'cancelRetry',
    'permanentFailure',
    'alreadyVerified',
    'verified',
    'inaccurate',
    'pilot',
  ]) {
    testWidgets('optional GPS capture $scenario', (tester) async {
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
      final photo = MealPhoto('test.png', 'image/png', png);
      int saved = 0, verified = 0, uploaded = 0;
      final attempts = <http.Request>[];
      String? uploadId;
      final api = DiaryApi(
        Uri.parse('https://example.org'),
        MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/menus'))
            return http.Response(
              '{"submitted":[],"menus":[{"id":"m","name":"Soup"}]}',
              200,
            );
          if (path.endsWith('/capture-token'))
            return http.Response('{"token":"ticket"}', 201);
          if (path.contains('/food-photos/')) {
            if (req.method == 'PUT') uploaded++;
            return http.Response('{}', 201);
          }
          if (path == '/v1/reviews') {
            saved++;
            final body = jsonDecode(req.body) as Json;
            expect(body.containsKey('latitude'), isFalse);
            uploadId = body['foodUploadId'] as String;
            return http.Response('{"xpGranted":40}', 201);
          }
          if (path.endsWith('/verification')) {
            attempts.add(req);
            verified++;
            expect(saved, 1);
            expect(req.method, 'PUT');
            expect(jsonDecode(req.body)['uploadId'], uploadId);
            return http.Response(
              '{"verification":"verified"}',
              scenario == 'permanentFailure'
                  ? 409
                  : [
                          'failure',
                          'cancelRetry',
                          'alreadyVerified',
                        ].contains(scenario) &&
                        verified == 1
                  ? 503
                  : 200,
            );
          }
          return http.Response(
            scenario == 'alreadyVerified' && verified > 0
                ? '{"items":[],"verification":"verified","gpsStatus":"closed"}'
                : scenario == 'pilot' || scenario == 'inaccurate'
                ? '{"items":[],"gpsStatus":"ready"}'
                : '{"items":[]}',
            200,
          );
        }),
      );
      api.photoPilot = scenario == 'pilot' || scenario == 'inaccurate';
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
                      'accuracyM': scenario == 'inaccurate' ? 51 : 4,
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
      expect(
        verified,
        [
              'verified',
              'failure',
              'cancelRetry',
              'permanentFailure',
              'alreadyVerified',
              'pilot',
            ].contains(scenario)
            ? 1
            : 0,
      );
      if (scenario == 'failure') {
        expect(find.textContaining('리뷰는 저장됐어요'), findsOneWidget);
        await tap(find.text('방문 인증만 다시 시도'));
        expect(find.text('인증된 방문'), findsOneWidget);
        expect(attempts, hasLength(2));
        expect(attempts.first.body, attempts.last.body);
        expect(attempts.first.headers['Idempotency-Key'], isNotNull);
        expect(
          attempts.first.headers['Idempotency-Key'],
          attempts.last.headers['Idempotency-Key'],
        );
      }
      if (scenario == 'alreadyVerified') {
        expect(find.textContaining('인증 결과를 확인하지'), findsNothing);
        expect(find.textContaining('방문 인증 완료'), findsOneWidget);
      }
      if (scenario == 'cancelRetry') {
        await tap(find.text('인증 재시도 취소'));
        expect(attempts, hasLength(1));
      }
      expect(saved, 1);
      expect(uploaded, 1);
      expect(find.text('방문 인증만 다시 시도'), findsNothing);
      if (scenario == 'verified') expect(find.text('인증된 방문'), findsOneWidget);
    });
  }
}
