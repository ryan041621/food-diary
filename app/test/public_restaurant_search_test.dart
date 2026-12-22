import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/naver_map.dart';
import 'package:food_diary/public_restaurant_search.dart';
import 'package:food_diary/store_requests.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );

  test('public row needs a name and an address and keeps a missing point', () {
    expect(
      publicRestaurant({'name': 'A', 'roadAddress': '', 'lotAddress': ''}),
      isNull,
    );
    final row = publicRestaurant({
      'name': ' A ',
      'roadAddress': '',
      'lotAddress': '서울 마포구 서교동 1',
      'category': '한식',
      'lat': null,
      'lng': null,
    })!;
    expect(row.name, 'A');
    expect(row.address, '서울 마포구 서교동 1');
    expect(row.point, isNull);
  });

  testWidgets(
    'public data fills the form, opens the map on its point and requires a map check',
    (t) async {
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final searches = <Uri>[], posts = <Json>[];
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((r) async {
          if (r.url.path == '/v1/search/public-restaurants') {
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
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (r.method == 'PUT') return http.Response('{}', 201);
          if (r.method == 'POST') {
            posts.add(jsonDecode(r.body) as Json);
            return http.Response('{}', 202);
          }
          return http.Response('{"items":[]}', 200);
        }),
      )..publicRestaurantsEnabled = true;
      MapPoint? center;
      late ValueChanged<MapPoint?> choose;
      await t.pumpWidget(
        MaterialApp(
          home: StoreRequests(
            api: api,
            initialName: '한옥집',
            pick: () async => MealPhoto('x.png', 'image/png', png),
            mapBuilder: (c, change) {
              center = c;
              choose = change;
              return const SizedBox(height: 200);
            },
          ),
        ),
      );
      String value(String label) => t
          .widget<TextField>(find.widgetWithText(TextField, label))
          .controller!
          .text;
      await t.tap(find.text('공공데이터에서 식당 찾아 채우기'));
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, '동네(선택) · 예: 마포구, 연남동, 시흥대로'),
        '금천구',
      );
      await t.tap(find.text('검색'));
      await t.pumpAndSettle();
      expect(searches.single.queryParameters, {'q': '한옥집', 'area': '금천구'});
      expect(find.text('출처: 행정안전부 일반음식점 인허가 정보(공공데이터포털)'), findsOneWidget);
      await t.tap(find.text('한옥집 숯불갈비'));
      await t.pumpAndSettle();
      expect(value('식당 이름'), '한옥집 숯불갈비');
      expect(value('식당 주소'), '서울특별시 금천구 시흥대로141길 71');
      expect(value('식당 위도'), '37.476078');
      expect(value('식당 경도'), '126.897673');
      await t.enterText(
        find.widgetWithText(TextField, '식당 이름'),
        '한옥집 숯불갈비 서울본점',
      );
      await t.tap(find.text('간판 사진 선택'));
      await t.pumpAndSettle();
      await t.tap(find.text('등록 검토 요청'));
      await t.pumpAndSettle();
      expect(posts, isEmpty);
      expect(find.textContaining('지도에서 위치 선택'), findsWidgets);
      await t.tap(find.text('지도에서 위치 선택'));
      await t.pumpAndSettle();
      expect(center, (lat: 37.476078, lon: 126.897673));
      expect(find.textContaining('공공데이터에 등록된 위치'), findsOneWidget);
      choose((lat: 37.47612, lon: 126.89771));
      await t.pumpAndSettle();
      await t.tap(find.text('이 위치 사용'));
      await t.pumpAndSettle();
      await t.tap(find.text('등록 검토 요청'));
      await t.pumpAndSettle();
      expect(posts.single['name'], '한옥집 숯불갈비 서울본점');
      expect(posts.single['lat'], 37.47612);
      expect(posts.single['lng'], 126.89771);
    },
  );

  testWidgets('search stays hidden when the Worker has no public data key', (
    t,
  ) async {
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((r) async => http.Response('{"items":[]}', 200)),
    );
    await t.pumpWidget(
      MaterialApp(
        home: StoreRequests(api: api, initialName: 'Cafe'),
      ),
    );
    expect(find.text('공공데이터에서 식당 찾아 채우기'), findsNothing);
  });
}
