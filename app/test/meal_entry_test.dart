import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_style.dart';
import 'package:food_diary/hosted_visits.dart';
import 'package:food_diary/visit_reviews.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class Server {
  Server(this.member);
  final String member;
  final log = <String>[];
  final visits = <Json>[], reviews = <http.Request>[];
  final visitKeys = <String?>[];
  int photoStatus = 201, reviewStatus = 201, visitStatus = 201;
  int menuStatus = 200;
  http.Response ok(Object data, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(data)), status);
  late final api = DiaryApi(
    Uri.parse('https://worker.example'),
    MockClient((r) async {
      final path = r.url.path;
      if (r.method != 'GET' && path.startsWith('/v1/'))
        log.add('${r.method} $path');
      if (path.startsWith('/v1/food-photos/'))
        return r.method == 'GET'
            ? http.Response.bytes(png, 200)
            : ok({}, photoStatus);
      if (path.endsWith('/menus'))
        return ok({
          'submitted': [],
          'menus': [
            if (path.contains('/s/')) {'id': 'soup', 'name': '된장찌개'},
            if (path.contains('/b/')) {'id': 'bun', 'name': '단팥빵'},
          ],
        }, menuStatus);
      switch (path) {
        case '/visit-check/config':
          return ok({
            'project': 'https://example.supabase.co',
            'key': 'sb_publishable_test',
            'reviewsEnabled': true,
          });
        case '/auth/v1/token':
          return ok({'access_token': 'fixture'});
        case '/v1/me':
          return ok({'id': member, 'nickname': '봄'});
        case '/v1/me/progress':
          return ok({
            'xp': 40,
            'level': 1,
            'todaySlotsUsed': 0,
            'nextLevelXp': 51,
            'missions': [],
          });
        case '/v1/me/favorites':
          return ok({'ids': []});
        case '/v1/search':
          return ok({
            'stores': [
              {'id': 's', 'name': '김치집', 'address': '서울 마포구'},
              {'id': 'b', 'name': '빵집', 'address': '서울 중구'},
            ],
          });
        case '/v1/visits':
          if (r.method == 'GET') return ok({'items': []});
          visitKeys.add(r.headers['Idempotency-Key']);
          if (visitStatus != 201) return ok({}, visitStatus);
          visits.add(jsonDecode(utf8.decode(r.bodyBytes)) as Json);
          return ok({'id': 'v'}, 201);
        case '/v1/visits/v':
          return ok({
            'id': 'v',
            'storeId': 's',
            'storeName': '김치집',
            'recordedDate': '2026-12-01',
          });
        case '/v1/visits/v/reviews':
          return ok({'items': []});
        case '/v1/reviews':
          reviews.add(r);
          return ok({
            'xpGranted': 40,
            'missionXp': 10,
            'xpStatus': 'awarded',
          }, reviewStatus);
      }
      throw StateError(path);
    }),
  );
}

void main() {
  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Finder menu(String name) => find.widgetWithText(ChoiceChip, name);

  Future<void> pick(WidgetTester t, String store) async {
    await t.enterText(find.byType(TextField).first, '식당');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    await tap(t, find.text(store).first);
  }

  Future<void> open(
    WidgetTester t,
    Server server, {
    Size size = const Size(390, 844),
  }) async {
    await t.binding.setSurfaceSize(size);
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        theme: diaryTheme(),
        home: HostedVisits(
          api: server.api,
          pickPhoto: () async =>
              MealPhoto('food.png', 'image/png', Uint8List.fromList(png)),
        ),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, find.text('로그인'));
  }

  Future<void> fill(WidgetTester t) async {
    await tap(t, find.text('음식 사진 넣기'));
    await tap(t, menu('된장찌개'));
    await tap(t, find.byTooltip('5점'));
  }

  testWidgets('one save sends the visit, the photo and a private review', (
    t,
  ) async {
    final server = Server('one');
    await open(t, server);
    await pick(t, '김치집');
    expect(find.text('방문만 저장'), findsOneWidget);
    await fill(t);
    await t.enterText(find.widgetWithText(TextField, '한줄평 (선택)'), ' 진해요 ');
    await tap(t, find.text('한 번에 저장'));

    expect(server.log, hasLength(3));
    expect(server.log[0], 'POST /v1/visits');
    expect(server.log[1], startsWith('PUT /v1/food-photos/'));
    expect(server.log[2], 'POST /v1/reviews');
    expect(server.visits.single, {
      'storeId': 's',
      'recordedDate': koreanDate(DateTime.now()),
      'paidKrw': null,
    });
    expect(jsonDecode(utf8.decode(server.reviews.single.bodyBytes)), {
      'visitId': 'v',
      'menuId': 'soup',
      'foodUploadId': server.log[1].split('/').last,
      'stars': 5,
      'body': '진해요',
      'visibility': 'private',
    });
    expect(
      find.text('방문과 리뷰를 저장했어요. +40 XP · 미션 +10 XP'),
      findsOneWidget,
    );
    expect(find.text('남긴 리뷰 보기 · 공개하기'), findsOneWidget);
    expect(find.text('사진과 리뷰 남기기'), findsNothing);

    // The next record starts empty.
    await tap(t, find.text('같은 식당 재방문'));
    expect(find.text('음식 사진 넣기'), findsOneWidget);
    expect(find.text('방문만 저장'), findsOneWidget);
    expect(t.widget<ChoiceChip>(menu('된장찌개')).selected, isFalse);
  });

  testWidgets('an unfinished review asks once and can save the visit only', (
    t,
  ) async {
    final server = Server('two');
    await open(t, server);
    await pick(t, '김치집');
    await tap(t, find.byTooltip('4점'));
    await tap(t, find.text('한 번에 저장'));
    expect(find.text('방문만 저장할까요?'), findsOneWidget);
    expect(find.textContaining('사진·메뉴가 더 필요해요'), findsOneWidget);
    await tap(t, find.text('계속 작성'));
    expect(server.log, isEmpty);

    await tap(t, find.text('한 번에 저장'));
    await tap(t, find.text('방문만 저장하기'));
    expect(server.log, ['POST /v1/visits']);

    // What was filled in opens on the review screen.
    await tap(t, find.text('사진과 리뷰 이어서 저장하기'));
    expect(find.byType(VisitReviews), findsOneWidget);
    expect(find.textContaining('맛있어요'), findsWidgets);
  });

  testWidgets('a failed review keeps its photo and is sent again unchanged', (
    t,
  ) async {
    final server = Server('three')..reviewStatus = 503;
    await open(t, server);
    await pick(t, '김치집');
    await fill(t);
    await tap(t, find.text('한 번에 저장'));
    expect(find.textContaining('방문은 저장했고 리뷰는 아직이에요'), findsOneWidget);
    expect(server.visits, hasLength(1));

    // Moving on would lose the photo, so it asks first.
    await tap(t, find.text('같은 식당 재방문'));
    expect(find.text('저장하지 못한 리뷰가 있어요'), findsOneWidget);
    await tap(t, find.text('돌아가기'));

    server.reviewStatus = 201;
    await tap(t, find.text('사진과 리뷰 이어서 저장하기'));
    await t.scrollUntilVisible(
      find.text('비공개 리뷰 저장'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(t, find.text('비공개 리뷰 저장'));
    expect(server.visits, hasLength(1));
    expect(server.reviews, hasLength(2));
    expect(
      server.reviews.map((r) => r.headers['Idempotency-Key']).toSet(),
      hasLength(1),
    );
    expect(
      server.reviews
          .map((r) => jsonDecode(utf8.decode(r.bodyBytes))['foodUploadId'])
          .toSet(),
      hasLength(1),
    );
  });

  testWidgets('a failed visit keeps everything and retries with the same key', (
    t,
  ) async {
    final server = Server('four')..visitStatus = 503;
    await open(t, server);
    await pick(t, '김치집');
    await fill(t);
    await tap(t, find.text('한 번에 저장'));
    expect(server.log, ['POST /v1/visits']);
    expect(find.text('사진 바꾸기'), findsOneWidget);
    server.visitStatus = 201;
    await tap(t, find.text('한 번에 저장'));
    expect(server.visitKeys, hasLength(2));
    expect(server.visitKeys.toSet(), hasLength(1));
    expect(server.reviews, hasLength(1));
  });

  testWidgets('closing can be undone and another store keeps the photo', (
    t,
  ) async {
    final server = Server('five');
    await open(t, server);
    await pick(t, '김치집');
    await fill(t);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('오늘 어디서 드셨어요?'), findsOneWidget);
    await tap(t, find.text('작성하던 기록 되돌리기'));
    expect(find.text('사진 바꾸기'), findsOneWidget);
    expect(t.widget<ChoiceChip>(menu('된장찌개')).selected, isTrue);

    await tap(t, find.text('식당 바꾸기'));
    await pick(t, '빵집');
    expect(find.text('사진 바꾸기'), findsOneWidget);
    expect(menu('된장찌개'), findsNothing);
    expect(t.widget<ChoiceChip>(menu('단팥빵')).selected, isFalse);
    expect(server.log, isEmpty);
  });

  testWidgets('an expired login signs out without keeping the photo', (
    t,
  ) async {
    final server = Server('six')..photoStatus = 401;
    await open(t, server);
    await pick(t, '김치집');
    await fill(t);
    await tap(t, find.text('한 번에 저장'));
    expect(find.text('비밀번호'), findsOneWidget);
    expect(find.text('사진 바꾸기'), findsNothing);
    expect(server.reviews, isEmpty);
  });

  testWidgets('small screen with large text fits, menus can be loaded again', (
    t,
  ) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final server = Server('seven')..menuStatus = 503;
    await open(t, server, size: const Size(320, 640));
    expect(t.takeException(), isNull);
    await pick(t, '김치집');
    server.menuStatus = 200;
    await tap(t, find.text('메뉴 다시 불러오기'));
    await fill(t);
    expect(t.takeException(), isNull);
    await tap(t, find.text('한 번에 저장'));
    expect(server.reviews, hasLength(1));
    expect(t.takeException(), isNull);
  });
}
