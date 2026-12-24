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
  for (final (enabled, noPoint) in [
    (true, false),
    (false, false),
    (true, true),
  ]) {
    testWidgets(
      'direct registration public data fill: $enabled, no point: $noPoint',
      (t) async {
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
                '{"id":"m-public-$enabled-$noPoint","nickname":"Tester"}',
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
              // '한옥집'은 1곳(바로 채움), 동네를 넣으면 2곳(회원이 고름).
              final many = r.url.queryParameters.containsKey('area');
              return http.Response(
                jsonEncode({
                  'source': 'mois_general_restaurants',
                  'attribution': 'x',
                  'total': many ? 2 : 1,
                  'items': [
                    if (many)
                      {
                        'name': '한옥집 본점',
                        'roadAddress': '서울특별시 금천구 독산로 1',
                        'lotAddress': '',
                        'category': '한식',
                        'permitDate': null,
                        'lat': 37.47,
                        'lng': 126.89,
                      },
                    {
                      'name': '한옥집 숯불갈비',
                      'roadAddress': '서울특별시 금천구 시흥대로141길 71',
                      'lotAddress': '',
                      'category': '한식',
                      'permitDate': '2024-01-02',
                      'lat': noPoint ? null : 37.476078,
                      'lng': noPoint ? null : 126.897673,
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
        const button = '공공데이터에서 식당 찾아 채우기';
        if (!enabled) {
          expect(value('식당 이름'), '한옥집');
          expect(find.text(button), findsNothing);
          expect(searches, isEmpty);
          return;
        }
        // 등록을 열면 회원이 입력한 검색어로 바로 찾고, 1곳이면 채운다.
        expect(searches.single.queryParameters, {'q': '한옥집'});
        expect(value('식당 이름'), '한옥집 숯불갈비');
        expect(value('식당 주소'), '서울특별시 금천구 시흥대로141길 71');
        expect(find.text('공공데이터에서 찾아 채웠어요.'), findsOneWidget);
        expect(find.text('출처: 행정안전부 일반음식점 인허가 정보(공공데이터포털)'), findsOneWidget);
        if (noPoint) {
          // 공공데이터에 위치가 없을 때만 지도에서 핀을 찍는다.
          expect(find.textContaining('공공데이터에 위치가 없어요'), findsOneWidget);
          await tap('등록하고 선택');
          expect(writes, isEmpty);
          await tap('지도에서 위치 선택');
          choose((lat: 37.47612, lon: 126.89771));
          await t.pumpAndSettle();
          await tap('이 위치 사용');
          expect(
            find.textContaining('지도에서 찍은 위치 · 37.47612, 126.89771'),
            findsOneWidget,
          );
          await tap('등록하고 선택');
          expect(writes, [
            {
              'name': '한옥집 숯불갈비',
              'address': '서울특별시 금천구 시흥대로141길 71',
              'lat': 37.47612,
              'lng': 126.89771,
              'fromPublic': false,
            },
          ]);
          return;
        }
        // 자동으로 채우면 직접 입력 안내와 지도 핀 단계는 보이지 않는다(UI-072).
        expect(find.text('이름과 주소 한 번에 입력'), findsNothing);
        expect(find.text('지도에서 위치 선택'), findsNothing);
        expect(find.text('이 위치로 등록돼요.'), findsOneWidget);
        // 여러 곳이면 채우지 않고 고르게 한다.
        await tap('다른 식당 찾기');
        await t.enterText(field('동네(선택) · 예: 마포구, 연남동, 시흥대로'), '금천구');
        await tap('검색');
        expect(searches.last.queryParameters, {'q': '한옥집', 'area': '금천구'});
        expect(find.text('한옥집 본점'), findsOneWidget);
        expect(value('식당 이름'), '한옥집 숯불갈비');
        await tap('한옥집 숯불갈비');
        expect(value('식당 이름'), '한옥집 숯불갈비');
        expect(value('식당 주소'), '서울특별시 금천구 시흥대로141길 71');
        expect(writes, isEmpty);
        expect(center, isNull);
        // 위치가 다르면 알리기만 하고 등록은 그대로 된다. 운영자가 검토한다.
        await tap('위치가 달라요');
        expect(find.textContaining('운영자에게 알려 확인할게요'), findsOneWidget);
        await tap('알림 취소');
        expect(find.text('이 위치로 등록돼요.'), findsOneWidget);
        await tap('위치가 달라요');
        await tap('등록하고 선택');
        expect(writes, [
          {
            'name': '한옥집 숯불갈비',
            'address': '서울특별시 금천구 시흥대로141길 71',
            'lat': 37.476078,
            'lng': 126.897673,
            'fromPublic': true,
            'wrongLocation': true,
          },
        ]);
      },
    );
  }
}
