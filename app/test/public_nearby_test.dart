import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_style.dart';
import 'package:food_diary/hosted_visits.dart';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

// UI-073 · QA-140: 앱에 없는 식당을 검색하면 공공데이터에서 가까운 순으로 먼저 보여 준다.
const utf8Json = {'content-type': 'application/json; charset=utf-8'};

void main() {
  for (final allowed in [true, false]) {
    testWidgets('home search shows nearby public restaurants: $allowed', (
      t,
    ) async {
      await t.binding.setSurfaceSize(const Size(400, 1600));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final writes = <Object>[];
      final searches = <Uri>[];
      var asked = 0;
      final client = MockClient((r) async {
        switch (r.url.path) {
          case '/visit-check/config':
            return http.Response(
              jsonEncode({
                'project': 'https://project.supabase.co',
                'key': 'sb_publishable_test',
                'reviewsEnabled': true,
                'photoPilot': true,
                'publicRestaurantsEnabled': true,
              }),
              200,
            );
          case '/auth/v1/token':
            return http.Response('{"access_token":"test"}', 200);
          case '/v1/me':
            return http.Response(
              '{"id":"m-near-$allowed","nickname":"Tester"}',
              200,
            );
          case '/v1/me/favorites':
            return http.Response('{"code":"SYNC_PENDING"}', 503);
          case '/v1/me/progress':
            return http.Response(
              '{"xp":0,"level":1,"todaySlotsUsed":0,"nextLevelXp":51,"missions":[]}',
              200,
            );
          case '/v1/visits':
            return http.Response('{"items":[]}', 200);
          case '/v1/search':
            return http.Response('{"stores":[]}', 200);
          case '/v1/search/public-restaurants':
            searches.add(r.url);
            return http.Response(
              jsonEncode({
                'source': 'mois_general_restaurants',
                'attribution': 'x',
                'total': 2,
                'scope': 'near',
                'items': [
                  {
                    'name': '김밥천국 구로점',
                    'roadAddress': '서울특별시 구로구 도림로 6-10',
                    'lotAddress': '',
                    'category': '분식',
                    'permitDate': null,
                    'lat': 37.4870,
                    'lng': 126.8890,
                  },
                  {
                    'name': '김밥천국',
                    'roadAddress': '서울특별시 금천구 가산디지털1로 181',
                    'lotAddress': '',
                    'category': '분식',
                    'permitDate': null,
                    'lat': 37.4806,
                    'lng': 126.8814,
                  },
                ],
              }),
              200,
              headers: utf8Json,
            );
          case '/v1/stores':
            writes.add(jsonDecode(r.body) as Object);
            return http.Response(
              '{"id":"s","name":"김밥천국","address":"서울특별시 금천구 가산디지털1로 181"}',
              201,
              headers: utf8Json,
            );
          default:
            throw StateError(r.url.path);
        }
      });
      const here = (latitude: 37.48123, longitude: 126.88071, accuracy: 20.0);
      await t.pumpWidget(
        MaterialApp(
          theme: diaryTheme(),
          home: HostedVisits(
            api: DiaryApi(Uri.parse('https://worker.example'), client),
            mapBuilder: (c, change) => const SizedBox(height: 200),
            locateQuiet: () async => allowed ? here : null,
            locateAsk: () async {
              asked++;
              return here;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        final f = find.text(label).last;
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      Finder field(String name) => find.widgetWithText(TextField, name);
      String value(String name) =>
          t.widget<TextField>(field(name)).controller!.text;
      await tap('로그인');
      await t.enterText(field('식당 이름, 주소, 메뉴 또는 가격'), '김밥천국');
      await t.tap(find.byTooltip('등록된 식당 검색'));
      await t.pumpAndSettle();
      if (!allowed) {
        // 권한이 없으면 묻지 않고 버튼을 보여 준다.
        expect(searches, isEmpty);
        expect(asked, 0);
        await tap('내 위치에서 가까운 곳 찾기');
        expect(asked, 1);
      }
      // 위치는 약 1km 단위로만 보낸다.
      expect(searches.single.queryParameters, {
        'q': '김밥천국',
        'lat': '37.48',
        'lng': '126.88',
      });
      expect(find.text('가까운 식당'), findsOneWidget);
      // 기기에서 정확한 거리로 다시 정렬한다.
      final first = t.getTopLeft(find.text('김밥천국').first).dy;
      final second = t.getTopLeft(find.text('김밥천국 구로점')).dy;
      expect(first, lessThan(second));
      await tap('김밥천국');
      expect(value('식당 이름'), '김밥천국');
      expect(value('식당 주소'), '서울특별시 금천구 가산디지털1로 181');
      expect(find.text('공공데이터에서 찾아 채웠어요.'), findsOneWidget);
      expect(find.text('이 위치로 등록돼요.'), findsOneWidget);
      expect(searches, hasLength(1));
      await tap('등록하고 선택');
      expect(writes, [
        {
          'name': '김밥천국',
          'address': '서울특별시 금천구 가산디지털1로 181',
          'lat': 37.4806,
          'lng': 126.8814,
          'fromPublic': true,
        },
      ]);
    });
  }
}
