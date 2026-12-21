import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/guest_search.dart';
import 'package:food_diary/favorite_details.dart';
import 'package:food_diary/naver_search.dart';
import 'package:food_diary/naver_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('restaurant card shows both addresses but sends just the name', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const name = '한옥집 숯불갈비 서울본점';
    const road = '서울 금천구 시흥대로141길 71 1층';
    const lot = '서울 금천구 독산동 144-10 1층';
    const query = '독산동 맛집';
    final api = DiaryApi(
      Uri.parse('https://example.org'),
      MockClient(
        (_) async => http.Response(
          jsonEncode({
            'items': [
              {
                'title': '<b>한옥집</b> 숯불갈비 서울본점',
                'roadAddress': road,
                'address': lot,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: NaverSearch(api: api, query: query),
      ),
    );
    await tester.pumpAndSettle();
    for (final label in [name, road, lot]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(
      tester.widget<NaverMapButton>(find.byType(NaverMapButton).first).name,
      query,
    );
    final button = find.descendant(
      of: find.byType(Card),
      matching: find.byType(NaverMapButton),
    );
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      'https://map.naver.com/p/search/${Uri.encodeComponent(name)}',
    );
  });

  testWidgets('small favorite card passes only store name to map', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = DiaryApi(
      Uri.parse('https://example.org'),
      MockClient((_) async => throw StateError('unexpected request')),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FavoriteDetails(
            api: api,
            ids: const ['a', 'b'],
            details: {
              for (final id in ['a', 'b'])
                id: <String, dynamic>{
                  'name': 'Cafe',
                  'address': 'City 3',
                  'plan': 'saved',
                  'active': id == 'a',
                  'tags': 'friends',
                  'note': 'personal',
                },
            },
            onChanged: (_) {},
          ),
        ),
      ),
    );
    expect(find.byType(NaverMapButton), findsOneWidget);
    await tester.tap(find.byType(NaverMapButton));
    await tester.pumpAndSettle();
    expect(find.text('https://map.naver.com/p/search/Cafe'), findsOneWidget);
    await tester.tap(find.text('닫기'));
    await tester.pumpAndSettle();
    expect(find.byType(FavoriteDetails), findsOneWidget);
  });

  test('map search is one encoded segment on Naver', () {
    final uri = naverMapUri('  서울 / #1?x=2 & 커피  ')!;
    expect(uri.origin, 'https://map.naver.com');
    expect(uri.pathSegments, ['p', 'search', '서울 / #1?x=2 & 커피']);
    expect(uri.hasQuery || uri.hasFragment, false);
    expect(naverMapUri('..'), isNull);
  });
  test('local coordinates and straight-line distance', () {
    final point = naverPoint({'mapx': '1270000000', 'mapy': '375000000'})!;
    expect(point, (lat: 37.5, lon: 127.0));
    expect(naverPoint({'mapx': '375000000', 'mapy': '1270000000'}), isNull);
    expect(naverPoint({'mapx': 'xxx'}), isNull);
    expect(
      distanceLabel((latitude: 37.51, longitude: 127, accuracy: 5), point),
      '약 1.1km',
    );
  });
  testWidgets(
    'guest map fallback, explicit provider search and back preserve results',
    (tester) async {
      final paths = <String>[];
      final api = DiaryApi(
        Uri.parse('https://example.org'),
        MockClient((r) async {
          paths.add(r.url.path);
          return http.Response(
            r.url.path == '/v1/search' ? '{"stores":[]}' : '{"items":[]}',
            200,
          );
        }),
      );
      await tester.pumpWidget(MaterialApp(home: GuestSearch(api: api)));
      Future<void> search() async {
        await tester.enterText(find.byType(TextField), '서울');
        await tester.pump();
        await tester.tap(find.text('검색'));
        await tester.pumpAndSettle();
      }

      await search();
      expect(find.byType(NaverMapButton), findsOneWidget);
      final open = find.text('네이버 지역 검색에서 따로 보기');
      expect(open, findsNothing);
      api.naverEnabled = true;
      await search();
      // No registered stores: Naver results are fetched once and shown inline.
      expect(paths, ['/v1/search', '/v1/search', '/v1/search/naver']);
      expect(find.textContaining('검색 결과가 없어요'), findsOneWidget);
      await tester.tap(find.text('네이버 지역 검색 전체 보기 · 지도'));
      await tester.pumpAndSettle();
      expect(find.text('네이버 지역 검색 결과가 없어요.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('서울'), findsOneWidget);
      expect(paths, [
        '/v1/search',
        '/v1/search',
        '/v1/search/naver',
        '/v1/search/naver',
      ]);
    },
  );
  testWidgets(
    'distance is opt-in and local, permission denial preserves list',
    (tester) async {
      var calls = 0, locations = 0;
      final api = DiaryApi(
        Uri.parse('https://example.org'),
        MockClient((r) async {
          calls++;
          return http.Response(
            jsonEncode({
              'items': [
                {'title': 'Cafe', 'mapx': '1270000000', 'mapy': '375000000'},
              ],
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: NaverSearch(
            api: api,
            query: 'Cafe',
            locate: () async {
              if (++locations == 1) return null;
              return (latitude: 37.5, longitude: 127.0, accuracy: 5.0);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(locations, 0);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('내 위치에서 거리 보기'));
        await tester.pumpAndSettle();
        if (i == 0) expect(find.textContaining('위치 권한'), findsOneWidget);
        expect(find.text('Cafe'), findsOneWidget);
      }
      expect(find.text('직선거리 약 0m'), findsOneWidget);
      await tester.tap(find.text('거리 숨기기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('직선거리'), findsNothing);
      expect(calls, 1);
    },
  );
}
