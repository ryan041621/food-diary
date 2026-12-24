import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/address_region.dart';
import 'package:food_diary/admin_tools.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_hub.dart';
import 'package:food_diary/favorite_memory.dart';
import 'package:food_diary/hosted_visits.dart';
import 'package:food_diary/location_review.dart';
import 'package:food_diary/store_directions.dart';
import 'package:food_diary/store_suggestions.dart';
import 'package:food_diary/visit_draft.dart';
import 'package:food_diary/won.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const cafe = {'name': 'Cafe', 'id': 'a', 'address': '서울 금천구 독산동 1'};
final base = Uri.parse('https://worker.example');
http.Response ok(Json data) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), 200);

void main() {
  test('address is partial and never infers a town from a street', () {
    expect(addressRegion('서울 금천구 시흥대로141길 71 1층'), {
      'province': '서울특별시',
      'district': '금천구',
    });
    expect(addressRegion('서울특별시 금천구 시흥대로141길 71 (독산동, 가게)')['town'], '독산동');
    expect(addressRegion('경기 수원시 영통구 영통1동 1'), {
      'province': '경기도',
      'district': '수원시 영통구',
      'town': '영통1동',
    });
    expect(addressRegion('가게 주소 아무개'), isEmpty);
  });
  test('draft isolates accounts, preserves retry identity and discards expired data', () {
    final token = requestKey();
    VisitDraft.write(
      'one',
      VisitDraft(
        {...cafe, 'lat': 37, 'secret': 'drop'},
        '2025-01-01',
        '1,000',
        retry: token,
      ),
    );
    expect(VisitDraft.read('two'), isNull);
    final saved = VisitDraft.read('one')!;
    expect(saved.store, cafe);
    expect(saved.retry, token);
    expect(saved.amount, '1,000');
    final data = jsonDecode(readSession('one.visit')!) as Json;
    data['expires'] = 0;
    writeSession('one.visit', jsonEncode(data));
    expect(VisitDraft.read('one'), isNull);
    expect(readSession('one.visit'), isNull);
    writeSession('one.visit', 'not valid');
    expect(VisitDraft.read('one'), isNull);
  });
  test(
    'directions have a projected destination and no origin or user details',
    () {
      final uri = naverDirections('한옥집, /서울본점', (
        lat: 37.476078,
        lon: 126.897673,
      ));
      expect(uri.host, 'map.naver.com');
      expect(uri.pathSegments.take(3), ['p', 'directions', '-']);
      final dest = uri.pathSegments[3].split(',');
      expect(double.parse(dest.first), closeTo(14126190, 100));
      expect(double.parse(dest[1]), closeTo(4505700, 1000));
      expect(dest.skip(2), ['한옥집 서울본점', '-']);
      expect(uri.hasQuery, isFalse);
      expect(paymentLabel(0), '0원');
      expect(paymentLabel(null), '결제액 미입력');
      expect(visitLabel(' A   B ', '2026-12-17'), 'A B · 12월 17일 (목)');
    },
  );
  testWidgets('only the newest registered-store response is selectable', (
    t,
  ) async {
    final pending = <String, Completer<http.Response>>{};
    final api = DiaryApi(
      base,
      MockClient((r) {
        expect(r.url.path, '/v1/search');
        return (pending[r.url.queryParameters['q']!] = Completer()).future;
      }),
    );
    String? picked;
    var cleared = false;
    Future<void> query(String q) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StoreSuggestions(
              api: api,
              query: q,
              recent: const [cafe],
              clear: () => cleared = true,
              onPick: (s) => picked = s['name'],
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 351));
    }

    await query('김');
    expect(pending, isEmpty);
    await query('김치');
    await query('김치집');
    expect(pending.keys, ['김치', '김치집']);
    pending['김치집']!.complete(
      ok({
        'stores': [cafe],
      }),
    );
    await t.pumpAndSettle();
    pending['김치']!.complete(ok({'stores': []}));
    await t.pumpAndSettle();
    await t.tap(find.text('Cafe'));
    expect(picked, 'Cafe');
    await query('');
    await t.tap(find.text('전체 지우기'));
    expect(cleared, isTrue);
  });
  testWidgets(
    'directions only appear for the requested verified store on demand',
    (t) async {
      int hits = 0;
      final api = DiaryApi(
        base,
        MockClient((r) async {
          hits++;
          expect(r.url.path, '/v1/search/map-stores');
          expect(r.url.query, isEmpty);
          return ok({
            'stores': [
              {...cafe, 'lat': 37, 'lon': 127},
            ],
          });
        }),
      );
      for (final id in ['wrong', 'a']) {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StoreDirections(key: ValueKey(id), api: api, id: id),
            ),
          ),
        );
        expect(find.text('네이버 지도 길찾기'), findsNothing);
        expect(hits, id == 'a' ? 1 : 0);
        await t.tap(find.text('지도 · 길찾기'));
        await t.pumpAndSettle();
        expect(
          find.text('네이버 지도 길찾기'),
          id == 'a' ? findsOneWidget : findsNothing,
        );
      }
    },
  );
  testWidgets('moderator tools do not expose actions to an auditor', (t) async {
    final api = DiaryApi(base, MockClient((r) async => ok({})));
    for (final role in ['auditor', 'moderator']) {
      await t.pumpWidget(
        MaterialApp(
          home: AdminTools(api: api, role: role),
        ),
      );
      expect(
        find.text('식당 정보 관리'),
        role == 'moderator' ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('재방문 심사'),
        role == 'moderator' ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('신고 감사'),
        role == 'moderator' ? findsNothing : findsOneWidget,
      );
    }
  });
  testWidgets(
    'location fills address, validates, confirms and acknowledges save',
    (t) async {
      t.view.physicalSize = const Size(360, 1500);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final writes = <Json>[];
      final api = DiaryApi(
        base,
        MockClient((r) async {
          if (r.method == 'PUT')
            writes.add(jsonDecode(utf8.decode(r.bodyBytes)) as Json);
          return ok({'version': 1, 'latitude': 37, 'longitude': 127});
        }),
      );
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<bool>(
                    builder: (_) => StoreLocation(api: api, store: cafe),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.text('독산동'), findsOneWidget);
      await t.tap(find.text('위치 검토 완료'));
      await t.pumpAndSettle();
      expect(find.textContaining('지역과 좌표, 확인 근거'), findsOneWidget);
      await t.tap(find.text('지도에서 상호와 주소 대조'));
      await t.pumpAndSettle();
      expect(find.textContaining('지역과 좌표, 확인 근거'), findsNothing);
      await t.tap(find.text('위치 검토 완료'));
      await t.pumpAndSettle();
      expect(writes, isEmpty);
      await t.tap(find.text('확정'));
      await t.pumpAndSettle();
      expect(writes.single['reason'], '지도에서 상호와 주소 대조');
      expect(find.text('Cafe 위치를 저장했어요.'), findsOneWidget);
    },
  );
  testWidgets(
    'same tab login restores form without posting, sign out removes it',
    (t) async {
      t.view.physicalSize = const Size(600, 2600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final account = SavedStores('member').key;
      VisitDraft.write(account, VisitDraft(cafe, '2025-01-01', '12000'));
      int posts = 0;
      final api = DiaryApi(
        base,
        MockClient((r) async {
          switch (r.url.path) {
            case '/visit-check/config':
              return ok({
                'project': 'https://project.supabase.co',
                'key': 'sb_publishable_test',
              });
            case '/auth/v1/token':
              return ok({'access_token': 'fixture'});
            case '/v1/me':
              return ok({'id': 'member', 'nickname': 'Ryan'});
            case '/v1/me/progress':
              return ok({
                'xp': 50,
                'level': 1,
                'todaySlotsUsed': 1,
                'nextLevelXp': 51,
                'missions': [],
              });
            case '/v1/me/favorites':
              return ok({'ids': []});
            case '/v1/visits':
              if (r.method == 'POST') posts++;
              return ok({'items': []});
          }
          return ok({});
        }),
      );
      await t.pumpWidget(MaterialApp(home: HostedVisits(api: api)));
      await t.enterText(find.byType(TextField).first, 'test@example.org');
      await t.enterText(find.byType(TextField).at(1), 'fixture');
      await t.tap(find.text('로그인'));
      await t.pumpAndSettle();
      expect(find.text('관리 도구'), findsNothing);
      expect(find.text('방문 날짜 · 2025년 1월 1일 (수)'), findsOneWidget);
      expect(find.text('저장할 금액 · 12,000원'), findsOneWidget);
      expect(find.text('날짜와 결제액은 이 탭에 임시저장돼요.'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, '결제액 (원, 선택)'), '0');
      expect(VisitDraft.read(account)!.amount, '0');
      await t.tap(find.byTooltip('작성 닫기'));
      await t.pumpAndSettle();
      await t.tap(find.text('작성하던 기록 되돌리기'));
      await t.pumpAndSettle();
      expect(VisitDraft.read(account)!.amount, '0');
      await t.tap(find.byTooltip('작성 닫기'));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('Lv.'));
      await t.pumpAndSettle();
      await t.tap(find.text('로그아웃'));
      await t.pumpAndSettle();
      expect(VisitDraft.read(account), isNull);
      expect(posts, 0);
    },
  );
}
