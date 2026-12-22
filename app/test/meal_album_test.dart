import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/photo_preview.dart';
import 'package:food_diary/visit_calendar.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'loads visible photos only, retries one failure and hides disabled album',
    (t) async {
      final fetched = <String>[];
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((r) async {
          if (r.url.path == '/v1/visits') {
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'id': 'a',
                    'recordedDate': '2024-02-22',
                    'storeName': 'A',
                    'paidKrw': null,
                  },
                  {
                    'id': 'b',
                    'recordedDate': '2024-02-20',
                    'storeName': 'B',
                    'paidKrw': 500,
                    'reviews': List.generate(
                      80,
                      (i) => {
                        'menuName': 'Dish $i',
                        'foodUploadId': 'p$i',
                        'stars': 5,
                      },
                    ),
                  },
                ],
              }),
              200,
            );
          }
          expect(r.url.path, startsWith('/v1/food-photos/'));
          fetched.add(r.url.path);
          return http.Response('', 503);
        }),
      );
      Future<void> render() async {
        await t.pumpWidget(
          MaterialApp(
            home: VisitCalendar(
              key: UniqueKey(),
              api: api,
              initialMonth: '2024-02',
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      await render();
      expect(find.text('사진첩'), findsNothing);
      api.reviewsEnabled = true;
      await render();
      expect(fetched, isEmpty);
      await t.tap(find.text('사진첩'));
      await t.pumpAndSettle();
      expect(find.text('사진 80장 · 방문 1건'), findsOneWidget);
      final count = fetched.length;
      expect(count, inInclusiveRange(1, 8));
      await t.tap(find.text('사진 다시 불러오기').first);
      await t.pumpAndSettle();
      expect(fetched.length, count + 1);
      expect(fetched.last, fetched.first);
      await t.drag(find.byType(CustomScrollView), const Offset(0, -550));
      await t.pumpAndSettle();
      expect(fetched.length, greaterThan(count + 1));
      expect(fetched, isNot(contains('/v1/food-photos/p79')));
    },
  );
  testWidgets(
    'monthly photos filter, zoom, open review and refresh on return',
    (t) async {
      t.view.physicalSize = const Size(360, 740);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      bool edited = false;
      final photos = <String>[];
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((r) async {
          final path = r.url.path;
          if (path.startsWith('/v1/food-photos/')) {
            photos.add(path);
            return http.Response.bytes(
              base64Decode(
                'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
              ),
              200,
            );
          }
          if (path == '/v1/visits/v/reviews') {
            edited = true;
            return http.Response('{"items":[]}', 200);
          }
          if (path == '/v1/stores/s/menus')
            return http.Response('{"menus":[]}', 200);
          expect(path, '/v1/visits');
          return http.Response(
            jsonEncode({
              'items': [
                if (r.url.queryParameters['month'] == '2024-02')
                  {
                    'id': 'v',
                    'storeName': 'Cafe',
                    'storeId': 's',
                    'recordedDate': '2024-02-11',
                    'paidKrw': 2000,
                    'reviews': [
                      if (!edited)
                        {'menuName': 'Tea', 'foodUploadId': 'a', 'stars': 5},
                      {
                        'menuName': 'Cake',
                        'foodUploadId': 'b',
                        'stars': edited ? 5 : 4,
                      },
                      {'menuName': 'Milk', 'foodUploadId': 'c', 'stars': 3},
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

      await tap('사진첩');
      expect(find.text('사진 3장 · 방문 1건'), findsOneWidget);
      await tap('4점 이상');
      expect(find.text('사진 2장 · 방문 1건'), findsOneWidget);
      await tap('최근순');
      await tap('별점 높은 순');
      await t.tap(find.text('넘겨보기'));
      await t.pumpAndSettle();
      expect(find.text('Tea · ★ 5'), findsOneWidget);
      expect(
        t.widget<PhotoPreview>(find.byType(PhotoPreview).first).fit,
        BoxFit.contain,
      );
      await t.drag(find.byType(PageView), const Offset(-650, 0));
      await t.pumpAndSettle();
      expect(find.text('Cake · ★ 4'), findsOneWidget);
      expect(find.text('2 / 2'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap('5점');
      expect(find.text('사진 1장 · 방문 1건'), findsOneWidget);
      for (final term in [' cafe ', 'TEA', 'cake']) {
        await t.enterText(find.byType(TextField), term);
        await t.pumpAndSettle();
        expect(
          find.text('Tea'),
          term == 'cake' ? findsNothing : findsOneWidget,
        );
      }
      expect(find.text('조건에 맞는 사진이 없어요.'), findsOneWidget);
      await t.tap(find.byTooltip('검색어 지우기'));
      await t.pumpAndSettle();
      final before = photos.length;
      await t.tap(find.byTooltip('Tea 사진 확대'));
      await t.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tap('닫기');
      expect(photos.length, before);
      await tap('Tea');
      expect(edited, isTrue);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Tea'), findsNothing);
      expect(find.text('사진 2장 · 방문 1건'), findsOneWidget);
      await tap('5점');
      expect(find.text('사진 1장 · 방문 1건'), findsOneWidget);
      expect(find.text('Cake'), findsOneWidget);
      expect(find.text('Milk'), findsNothing);
      expect(find.text('Tea'), findsNothing);
      await tap('전체');
      expect(find.text('사진 2장 · 방문 1건'), findsOneWidget);
      await tap('이전 달');
      expect(find.text('이 달에 저장한 음식 사진이 없어요.'), findsOneWidget);
      await tap('달력 보기');
      expect(find.text('방문 달력'), findsOneWidget);
    },
  );
}
