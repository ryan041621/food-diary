import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_style.dart';
import 'package:food_diary/hosted_visits.dart';
import 'package:food_diary/naver_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

// 운영(사진 시범)에서는 신청 화면 대신 바로 등록 양식이 열린다(QA-130-TC07).
const utf8Json = {'content-type': 'application/json; charset=utf-8'};

void main() {
  for (final enabled in [true, false]) {
    testWidgets('direct registration public data fill: $enabled', (t) async {
      await t.binding.setSurfaceSize(const Size(400, 1400));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final writes = <Object>[];
      MapPoint? center;
      late ValueChanged<MapPoint?> choose;
      final searches = <Uri>[];
      final client = MockClient((r) async {
        switch (r.url.path) {
          case '/visit-check/config':
            return http.Response(
              jsonEncode({
                'project': 'https://project.supabase.co',
                'key': 'sb_publishable_test',
                'reviewsEnabled': true,
                'photoPilot': true,
                'publicRestaurantsEnabled': enabled,
              }),
              200,
            );
          case '/auth/v1/token':
            return http.Response('{"access_token":"test"}', 200);
          case '/v1/me':
            return http.Response(
              '{"id":"m-public-$enabled","nickname":"Tester"}',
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
                'total': 1,
                'items': [
                  {
                    'name': '한옥집 숯불갈비',
                    'roadAddress': '서울특별시 금천구 시흥대로141길 71',
                    'lotAddress': '',
                    'category': '한식',
                    'permitDate': '2024-01-02',
                    'lat': 37.476078,
                    'lng': 126.897673,
                  },
                ],
              }),
              200,
              headers: utf8Json,
            );
          case '/v1/stores':
            writes.add(jsonDecode(r.body) as Object);
            return http.Response(
              '{"id":"s","name":"한옥집 숯불갈비","address":"서울특별시 금천구 시흥대로141길 71"}',
              201,
              headers: utf8Json,
            );
          default:
            throw StateError(r.url.path);
        }
      });
      await t.pumpWidget(
        MaterialApp(
          theme: diaryTheme(),
          home: HostedVisits(
            api: DiaryApi(Uri.parse('https://worker.example'), client),
            mapBuilder: (c, change) {
              center = c;
              choose = change;
              return const SizedBox(height: 200);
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
      await t.enterText(field('식당 이름, 주소, 메뉴 또는 가격'), '한옥집');
      await t.tap(find.byTooltip('등록된 식당 검색'));
      await t.pumpAndSettle();
      await tap('새 식당 등록');
      expect(value('식당 이름'), '한옥집');
      const button = '공공데이터에서 식당 찾아 채우기';
      if (!enabled) {
        expect(find.text(button), findsNothing);
        return;
      }
      await tap(button);
      await t.enterText(field('동네(선택) · 예: 마포구, 연남동, 시흥대로'), '금천구');
      await tap('검색');
      expect(searches.single.queryParameters, {'q': '한옥집', 'area': '금천구'});
      await tap('한옥집 숯불갈비');
      expect(value('식당 이름'), '한옥집 숯불갈비');
      expect(value('식당 주소'), '서울특별시 금천구 시흥대로141길 71');
      expect(writes, isEmpty);
      await tap('등록하고 선택');
      expect(writes, isEmpty);
      expect(find.textContaining('실제 식당 위치를 한 번 확인'), findsOneWidget);
      await tap('지도에서 위치 선택');
      expect(center, (lat: 37.476078, lon: 126.897673));
      choose((lat: 37.47612, lon: 126.89771));
      await t.pumpAndSettle();
      await tap('이 위치 사용');
      expect(
        find.textContaining('지도에서 확인한 위치 · 37.47612, 126.89771'),
        findsOneWidget,
      );
      await tap('등록하고 선택');
      expect(writes, [
        {
          'name': '한옥집 숯불갈비',
          'address': '서울특별시 금천구 시흥대로141길 71',
          'lat': 37.47612,
          'lng': 126.89771,
          'fromPublic': true,
        },
      ]);
    });
  }
}
