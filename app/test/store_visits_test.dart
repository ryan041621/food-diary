import 'package:food_diary/naver_map.dart';

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_navigation.dart';
import 'package:food_diary/diary_style.dart';
import 'package:food_diary/personal_map.dart';
import 'package:food_diary/public_store.dart';
import 'package:food_diary/store_visits.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const store = {'id': 'a', 'name': 'Cafe', 'address': 'Seoul'};
const rows = [
  {
    'id': 'one',
    'recordedDate': '2026-12-16',
    'storeId': 'a',
    'storeName': 'Cafe',
    'paidKrw': 1000,
    'reviews': [
      {'menuName': 'Tea', 'stars': 4, 'foodUploadId': 'private1'},
      {'menuName': 'Gone', 'stars': 2},
    ],
  },
  {
    'id': 'two',
    'recordedDate': '2026-12-15',
    'storeId': 'a',
    'storeName': 'Cafe',
    'paidKrw': 0,
  },
  {
    'id': 'three',
    'recordedDate': '2026-12-12',
    'storeId': 'a',
    'storeName': 'Cafe',
    'paidKrw': null,
  },
  {
    'id': 'other',
    'recordedDate': '2026-12-15',
    'storeId': 'b',
    'storeName': 'Cafe',
    'paidKrw': 90000,
    'reviews': [
      {'menuName': 'Other', 'stars': 5, 'foodUploadId': 'wrong'},
    ],
  },
];
http.Response ok(Json data) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), 200);

class Fixture {
  final requests = <String>[];
  bool saved = false, hidden = false;
  String? draft;
  Json? chosen;
  late final api = DiaryApi(
    Uri.parse('https://worker.example'),
    MockClient((req) async {
      final path = req.url.path;
      requests.add(path);
      expect(req.method, 'GET');
      if (path == '/v1/visits') return ok({'items': rows});
      if (path == '/v1/stores/a') return ok({'store': store, 'menus': []});
      if (path == '/v1/search/map-stores')
        return ok({
          'stores': [
            {...store, 'lat': 37, 'lon': 127},
          ],
        });
      if (path == '/v1/food-photos/private1') return http.Response('', 404);
      throw StateError(path);
    }),
  )..reviewsEnabled = true;
  late final member = VisitAccess(
    api: api,
    months: () => ['2026-12'],
    saved: (id) => saved,
    favorite: (id, value) async {
      expect(id, 'a');
      saved = value;
    },
    draft: () => draft,
    prepare: (s) => chosen = s,
    hideCosts: () => hidden,
  );
  late final owner = DiaryDestinations(
    available: () => true,
    open: (_) {},
    access: member,
  );
  Future<void> launch(WidgetTester t, Widget widget) async {
    await t.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        theme: diaryTheme(),
        home: Builder(
          builder: (context) {
            owner.attach(Navigator.of(context));
            return Scaffold(body: ListView(children: [widget]));
          },
        ),
      ),
    );
    addTearDown(owner.detach);
    await t.pumpAndSettle();
  }
}

Future<void> press(WidgetTester t, Finder finder) async {
  await Scrollable.ensureVisible(t.element(finder), alignment: .4);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

void main() {
  test('failed month retries without duplicating successful months', () async {
    final calls = <String>[];
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((r) async {
        final m = r.url.queryParameters['month']!;
        calls.add(m);
        return calls.length == 2
            ? http.Response('{}', 503)
            : ok({
                'items': [
                  {'storeId': 'a', 'month': m},
                ],
              });
      }),
    );
    final history = VisitMonths([
      '2026-08',
      '2026-09',
      '2026-11',
      '2026-12',
      '2026-12',
      'bad',
      '2026-10',
    ]);
    await expectLater(
      history.load(api, () => true),
      throwsA(isA<ApiFailure>()),
    );
    expect(history.cursor, 1);
    await history.load(api, () => true);
    expect(history.more, isTrue);
    await history.load(api, () => true);
    expect(history.rows, hasLength(5));
    expect(calls, [
      '2026-12',
      '2026-11',
      '2026-11',
      '2026-10',
      '2026-09',
      '2026-08',
    ]);
  });
  testWidgets('guest can copy the address and never fetches private data', (
    t,
  ) async {
    final f = Fixture();
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      },
    );
    await t.pumpWidget(
      MaterialApp(
        home: PublicStore(api: f.api, id: 'a'),
      ),
    );
    await t.pumpAndSettle();
    await press(t, find.byTooltip('주소 복사'));
    expect(copied, 'Seoul');
    expect(find.text('여기서 먹었어요'), findsNothing);
    expect(find.byTooltip('즐겨찾기 추가'), findsNothing);
    expect(f.requests, ['/v1/stores/a']);
  });
  testWidgets(
    'store summary counts visits once and isolates photos, favorites and draft on mobile',
    (t) async {
      final f = Fixture()..draft = 'other';
      await f.launch(
        t,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => openPublicStore(context, f.api, 'a'),
            child: const Text('open'),
          ),
        ),
      );
      await press(t, find.text('open'));
      expect(find.text('방문 3회 · 최근 12월 16일 (수)'), findsOneWidget);
      expect(find.text('누적 지출 1,000원 · 미입력 1건'), findsOneWidget);
      expect(f.requests, isNot(contains('/v1/food-photos/private1')));
      await press(t, find.text('내 메뉴와 사진 2건'));
      expect(find.text('Tea'), findsOneWidget);
      expect(f.requests, contains('/v1/food-photos/private1'));
      expect(f.requests, isNot(contains('/v1/food-photos/wrong')));
      await t.tap(find.byTooltip('즐겨찾기 추가'));
      await t.pumpAndSettle();
      expect(f.saved, isTrue);
      await t.tap(find.byTooltip('즐겨찾기 해제'));
      await t.pumpAndSettle();
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      expect(f.saved, isTrue);
      await t.tap(find.byTooltip('즐겨찾기 해제'));
      await t.pumpAndSettle();
      await t.tap(find.text('해제'));
      await t.pumpAndSettle();
      expect(f.saved, isFalse);
      await t.tap(find.text('여기서 먹었어요'));
      await t.pumpAndSettle();
      await t.tap(find.text('계속 작성'));
      await t.pumpAndSettle();
      expect(f.chosen, isNull);
      await t.tap(find.text('여기서 먹었어요'));
      await t.pumpAndSettle();
      await t.tap(find.text('작성 취소 후 이동'));
      await t.pumpAndSettle();
      expect(f.chosen, store);
      expect(find.text('open'), findsOneWidget);
    },
  );
  testWidgets('personal map starts an unsaved visit from verified store only', (
    t,
  ) async {
    final f = Fixture();
    await f.launch(
      t,
      PersonalMapButton(api: f.api, names: const {'a': 'Cafe', 'b': 'Else'}),
    );
    await press(t, find.text('즐겨찾기 지도'));
    await press(t, find.byTooltip('이 식당 방문 기록하기'));
    expect(f.chosen, store);
  });
  testWidgets(
    'frequent stores show on the home and check the selected store',
    (t) async {
      final f = Fixture();
      await f.launch(t, FrequentStores(api: f.api, months: const ['2026-12']));
      expect(find.text('자주 가는 식당'), findsOneWidget);
      expect(find.text('Cafe'), findsNWidgets(2));
      await press(t, find.text('Cafe').first);
      expect(f.requests.where((p) => !p.contains('photos')), [
        '/v1/visits',
        '/v1/stores/a',
      ]);
      expect(f.chosen, store);
    },
  );
  testWidgets(
    'previous menu matches the same store and current menu catalog only',
    (t) async {
      final f = Fixture();
      String? chosen;
      await f.launch(
        t,
        PastMenus(
          access: f.member,
          visit: const {
            'storeId': 'a',
            'recordedDate': '2026-12-17',
            'id': 'new',
          },
          menus: const [
            {'id': 'menu', 'name': 'Tea'},
            {'id': 'wrong', 'name': 'Other'},
          ],
          onPick: (id) => chosen = id,
        ),
      );
      expect(f.requests, isEmpty);
      await press(t, find.text('이전 방문 메뉴 불러오기'));
      expect(find.textContaining('Gone'), findsNothing);
      expect(find.textContaining('Other'), findsNothing);
      await press(t, find.text('Tea · 12월 16일 (수)'));
      expect(chosen, 'menu');
      expect(f.requests, ['/v1/visits']);
    },
  );

  testWidgets(
    'hiding costs keeps totals private and same-day menus exclude newer visits',
    (t) async {
      final f = Fixture()..hidden = true;
      await f.launch(
        t,
        Column(
          children: [
            StoreVisits(access: f.member, id: 'a'),
            PastMenus(
              access: f.member,
              visit: const {
                'storeId': 'a',
                'recordedDate': '2026-12-16',
                'id': 'one',
              },
              menus: const [
                {'id': 'menu', 'name': 'Tea'},
              ],
              onPick: (_) => fail('must not pick current visit'),
            ),
          ],
        ),
      );
      expect(find.text('지출 가림'), findsOneWidget);
      expect(find.textContaining('1,000원'), findsNothing);
      await press(t, find.text('이전 방문 메뉴 불러오기'));
      expect(find.text('다시 선택할 수 있는 이전 메뉴가 없어요.'), findsOneWidget);
    },
  );

  testWidgets('map search uses a bundled external link icon', (t) async {
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: NaverMapButton('Cafe'))),
    );
    expect(find.byIcon(Icons.open_in_new), findsOneWidget);
    expect(find.text('네이버 지도에서 검색'), findsOneWidget);
  });
}
