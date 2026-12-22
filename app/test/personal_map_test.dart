import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_hub.dart';
import 'package:food_diary/diary_style.dart';
import 'package:food_diary/personal_map.dart';
import 'package:food_diary/public_store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

http.Response response(Json body) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
Json store(String id) => {
  'id': id,
  'name': '식당$id',
  'address': '주소$id',
  'lat': 37.5,
  'lon': 127.0,
};
void main() {
  Future<void> launch(WidgetTester t, Widget child) async {
    await t.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(theme: diaryTheme(), home: child));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String label) async {
    final f = find.text(label);
    await Scrollable.ensureVisible(t.element(f), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets(
    'monthly visits grouped by id, verified locations only, details and back',
    (t) async {
      final paths = <String>[];
      final api = DiaryApi(
        Uri.parse('https://example.test'),
        MockClient((r) async {
          paths.add(r.url.path);
          if (r.url.path == '/v1/visits')
            return response({
              'items': [
                for (final id in ['a', 'b', 'a'])
                  {
                    'storeId': id,
                    'storeName': '같은 이름',
                    'recordedDate': '2026-12-10',
                  },
              ],
            });
          if (r.url.path == '/v1/stores/a')
            return response({'store': store('a'), 'menus': []});
          expect(r.url.query, isEmpty);
          return response({
            'stores': [
              store('other'),
              store('a'),
              {...store('b'), 'lat': 0},
            ],
            'truncated': true,
          });
        }),
      );
      await launch(
        t,
        DiaryHub(api: api, saved: SavedStores('fixture'), favorites: false),
      );
      expect(paths, ['/v1/visits']);
      await tap(t, '방문 식당 지도');
      expect(find.text('전체 2곳 · 위치 확인 1곳'), findsOneWidget);
      expect(find.textContaining('일부만'), findsOneWidget);
      expect(find.textContaining('방문 2회'), findsOneWidget);
      expect(find.text('같은 이름'), findsOneWidget);
      expect(find.text('식당other'), findsNothing);
      await tap(t, '식당a');
      expect(find.byType(PublicStore), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('식당a'), findsOneWidget);
      expect(paths, ['/v1/visits', '/v1/search/map-stores', '/v1/stores/a']);
    },
  );

  testWidgets('filtered favorites exclude closed stores and private fields', (
    t,
  ) async {
    final saved = SavedStores('fixture')
      ..accept({
        'ids': ['a', 'b', 'c'],
        'details': {
          for (final id in ['a', 'b', 'c'])
            id: {
              ...store(id),
              'active': id != 'c',
              'note': '개인 메모',
              'tags': '',
              'plan': id == 'b' ? 'again' : 'want',
            },
        },
      });
    final requests = <String>[];
    final api = DiaryApi(
      Uri.parse('https://example.test'),
      MockClient((r) async {
        requests.add(r.url.toString());
        return response({
          'stores': [
            for (final id in ['a', 'b', 'c']) store(id),
          ],
        });
      }),
    );
    await launch(t, DiaryHub(api: api, saved: saved, favorites: true));
    await tap(t, '가고 싶어요');
    await tap(t, '즐겨찾기 지도');
    expect(find.text('전체 1곳 · 위치 확인 1곳'), findsOneWidget);
    expect(find.text('식당a'), findsOneWidget);
    expect(find.textContaining('개인 메모'), findsNothing);
    expect(requests, ['https://example.test/v1/search/map-stores']);
  });

  testWidgets('map failure, retry, paging and list-only mode', (t) async {
    int calls = 0;
    final api = DiaryApi(
      Uri.parse('https://example.test'),
      MockClient((r) async {
        if (++calls == 1) return http.Response('{}', 503);
        return response({
          'stores': [for (int i = 5; i >= 0; i--) store('$i')],
        });
      }),
    );
    await launch(
      t,
      Scaffold(
        body: PersonalMapButton(
          api: api,
          names: {for (int i = 0; i < 6; i++) '$i': '저장$i'},
        ),
      ),
    );
    await tap(t, '즐겨찾기 지도');
    expect(find.text('저장0'), findsOneWidget);
    await tap(t, '위치 다시 불러오기');
    expect(find.text('식당0'), findsOneWidget);
    expect(find.text('식당5'), findsNothing);
    await t.tap(find.byTooltip('다음 식당'));
    await t.pumpAndSettle();
    expect(find.text('식당5'), findsOneWidget);
    expect(find.text('식당0'), findsNothing);
    expect(calls, 2);
  });
}
