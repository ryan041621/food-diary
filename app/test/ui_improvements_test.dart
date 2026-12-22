import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/admin_tools.dart';
import 'package:food_diary/date_label.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_style.dart';
import 'package:food_diary/nearby.dart';
import 'package:food_diary/page_layout.dart';
import 'package:food_diary/pinned_items.dart';
import 'package:food_diary/report_queue.dart';
import 'package:food_diary/visit_reviews.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

http.Response json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

DiaryApi api(Future<http.Response> Function(http.Request) handler) =>
    DiaryApi(Uri.parse('https://example.org'), MockClient(handler));

Future<void> show(WidgetTester t, Widget page) async {
  t.view.physicalSize = const Size(400, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: diaryTheme(), home: page));
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, String label) async {
  await t.tap(find.text(label));
  await t.pumpAndSettle();
}

void main() {
  test('dates read naturally and keep the year only when it differs', () {
    final now = DateTime.utc(2026, 12, 22);
    expect(dayLabel('2026-12-17', now: now), '12월 17일 (목)');
    expect(dayLabel('2025-12-17', now: now), '2025년 12월 17일 (수)');
    expect(monthLabel('2026-12'), '2026년 12월');
    expect(friendlyDates('2020-01 · 2020-01-02'), '2020년 1월 · 2020년 1월 2일 (목)');
    expect(dayLabel('미정'), '미정');
  });

  test('pins stay per account and per screen', () {
    PinnedItems('me', 'reports')
      ..toggle('지출이 큰 날')
      ..toggle('단골')
      ..toggle('단골');
    expect(PinnedItems('me', 'reports').items, {'지출이 큰 날'});
    expect(PinnedItems('you', 'reports').items, isEmpty);
    expect(PinnedItems('me', 'comparisons').items, isEmpty);
  });

  testWidgets('the character count waits until the limit is near', (t) async {
    final field = TextEditingController();
    addTearDown(field.dispose);
    await show(
      t,
      Scaffold(
        body: TextField(
          controller: field,
          maxLength: 10,
          buildCounter: lateCounter,
        ),
      ),
    );
    await t.enterText(find.byType(TextField), '12345678');
    await t.pump();
    expect(find.text('8 / 10'), findsNothing);
    await t.enterText(find.byType(TextField), '123456789');
    await t.pump();
    expect(find.text('9 / 10'), findsOneWidget);
  });

  testWidgets('a typed menu saves a private review that cannot be published', (
    t,
  ) async {
    final items = <Json>[];
    Json? sent;
    final source = api((r) async {
      final path = r.url.path;
      if (path.endsWith('/menus')) return json({'menus': [], 'submitted': []});
      if (path == '/v1/visits/v/reviews')
        return json({'customMenu': true, 'items': items});
      if (path == '/v1/reviews') {
        sent = jsonDecode(r.body) as Json;
        items.add({
          'id': 'r',
          'menuName': sent!['menuName'],
          'menuPending': true,
          'stars': sent!['stars'],
          'body': '',
          'visibility': 'private',
          'foodUploadId': sent!['foodUploadId'],
        });
        return json({'id': 'r', 'xpGranted': 40, 'xpStatus': 'granted'}, 201);
      }
      if (r.method == 'PUT') return json({});
      return http.Response.bytes(
        png,
        200,
        headers: {'content-type': 'image/png'},
      );
    });
    await show(
      t,
      VisitReviews(
        api: source,
        visit: const {
          'id': 'v',
          'storeId': 's',
          'storeName': '새 식당',
          'recordedDate': '2024-02-01',
        },
        pickPhoto: () async => MealPhoto('a.png', 'image/png', png),
      ),
    );
    await tap(t, '비공개 리뷰 저장');
    expect(sent, isNull);
    await t.enterText(find.widgetWithText(TextField, '먹은 메뉴 이름'), ' 고기국수 ');
    await t.tap(find.byTooltip('5점'));
    await t.pumpAndSettle();
    await tap(t, '음식 사진 1장 선택');
    await tap(t, '비공개 리뷰 저장');
    expect(sent!['menuName'], '고기국수');
    expect(sent!.containsKey('menuId'), isFalse);
    expect(sent!['visibility'], 'private');
    // The written review comes first and the empty form is closed.
    expect(find.text('고기국수 · 5점'), findsOneWidget);
    expect(find.textContaining('승인되면 공개할 수 있어요'), findsOneWidget);
    expect(find.text('공개로 변경'), findsNothing);
    expect(find.text('비공개 리뷰 저장'), findsNothing);
    await tap(t, '다른 메뉴 리뷰 추가');
    expect(find.text('비공개 리뷰 저장'), findsOneWidget);
  });

  testWidgets('an empty radius offers the nearest wider one with results', (
    t,
  ) async {
    await show(
      t,
      Nearby(
        api: api(
          (_) async => json({
            'truncated': false,
            'stores': [
              {
                'id': 'a',
                'name': '먼 식당',
                'address': '서울',
                'lat': 37.52,
                'lon': 127,
              },
            ],
          }),
        )..naverEnabled = true,
        guest: true,
        locate: () async => (latitude: 37.5, longitude: 127.0, accuracy: 10.0),
      ),
    );
    await tap(t, '현재 위치로 찾기');
    expect(find.text('먼 식당'), findsNothing);
    await tap(t, '3km로 넓히기 · 1곳');
    expect(find.text('먼 식당'), findsOneWidget);
    await tap(t, '네이버 지역 검색');
    expect(find.text('동네나 음식 이름을 입력해 주세요'), findsOneWidget);
  });

  testWidgets('a sanction shows what it was about before the appeal', (
    t,
  ) async {
    await show(
      t,
      SanctionsPage(
        api: api(
          (_) async => json({
            'items': [
              {
                'id': 's',
                'kind': 'warn',
                'reason': '욕설',
                'createdAt': '2024-02-02T00:00:00Z',
                'target': {
                  'type': 'comment',
                  'storeName': '김치집',
                  'menuName': '찌개',
                  'body': '내 댓글',
                  'createdAt': '2024-02-01T00:00:00Z',
                },
              },
            ],
          }),
        ),
      ),
    );
    expect(find.textContaining('댓글 · 김치집 · 찌개'), findsOneWidget);
    await tap(t, '이의 신청하기');
    expect(find.text('이의 신청하기'), findsNWidgets(2));
    expect(find.textContaining('“내 댓글”'), findsNWidgets(2));
    expect(find.text('보내기'), findsOneWidget);
  });

  for (final ready in [true, false]) {
    testWidgets('admin menu counts waiting work when the server can: $ready', (
      t,
    ) async {
      await show(
        t,
        AdminTools(
          role: 'moderator',
          api: api(
            (_) async => ready
                ? json({'reports': 2, 'appeals': 1, 'menus': 0, 'revisits': 3})
                : json({'code': 'COUNTS_PENDING'}, 503),
          ),
        ),
      );
      expect(find.text(ready ? '신고 검토 2 · 이의 1' : '신고 검토'), findsOneWidget);
      expect(find.text('메뉴 제안 검토'), findsOneWidget);
      expect(find.text(ready ? '재방문 심사 3' : '재방문 심사'), findsOneWidget);
    });
  }

  testWidgets(
    'a reported public photo is shown and heavy actions stand apart',
    (t) async {
      final paths = <String>[];
      await show(
        t,
        ReportQueue(
          canAct: true,
          api: api((r) async {
            paths.add(r.url.path);
            if (r.url.path.endsWith('/photo'))
              return http.Response.bytes(
                png,
                200,
                headers: {'content-type': 'image/png'},
              );
            return json({
              'items': [
                {
                  'id': 'a',
                  'entityType': 'review',
                  'reason': '사진이 달라요',
                  'content': '맛있어요',
                  'createdAt': '2024-02-01T00:00:00Z',
                  'photoReviewId': 'r1',
                  'version': 1,
                  'history': [],
                },
                {
                  'id': 'b',
                  'entityType': 'review',
                  'reason': '비공개로 바뀜',
                  'content': null,
                  'createdAt': '2024-02-01T00:00:00Z',
                  'version': 1,
                  'history': [],
                },
              ],
            });
          }),
        ),
      );
      expect(paths.where((p) => p.endsWith('/photo')), [
        '/v1/reviews/r1/photo',
      ]);
      expect(find.widgetWithText(FilledButton, '조치 없이 종결'), findsNWidgets(2));
      expect(find.text('제재'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, '커뮤니티 이용 제한'), findsOneWidget);
    },
  );
}
