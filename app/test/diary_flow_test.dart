import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/date_label.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/hosted_visits.dart';
import 'package:food_diary/legal_page.dart';
import 'package:food_diary/legal_text.dart';
import 'package:food_diary/social_login.dart';
import 'package:food_diary/diary_style.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('email confirmation removes the session without affecting PKCE', () {
    int cleaned = 0;
    final root = Uri.parse('https://worker.example/');
    expect(
      loginPage(
        root.resolve('#type=signup&access_token=fixture'),
        () => cleaned++,
      ),
      root,
    );
    final code = root.resolve('?code=abc');
    expect(loginPage(code, () => cleaned++), code);
    expect(cleaned, 1);
  });

  const config =
      '{"project":"https://project.supabase.co","key":"sb_publishable_test","reviewsEnabled":true}';
  Future<void> launch(WidgetTester t, MockClient client) async {
    await t.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        theme: diaryTheme(),
        home: HostedVisits(
          api: DiaryApi(Uri.parse('https://worker.example'), client),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String label) async {
    final f = find.text(label);
    await Scrollable.ensureVisible(t.element(f), alignment: .45);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> search(WidgetTester t) async {
    final f = find.byTooltip('등록된 식당 검색');
    await Scrollable.ensureVisible(t.element(f), alignment: .45);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets(
    'mobile signup validates confirmation, handles limits and returns without login',
    (t) async {
      int attempts = 0;
      await launch(
        t,
        MockClient((req) async {
          if (req.url.path == '/visit-check/config')
            return http.Response(config, 200);
          expect(
            req.url.toString(),
            'https://project.supabase.co/auth/v1/signup?redirect_to=https%3A%2F%2Fworker.example%2F',
          );
          expect(req.followRedirects, isFalse);
          expect(jsonDecode(req.body), {
            'email': 'new@example.org',
            'password': 'sample-password',
            'data': {
              'ageOver14': true,
              'termsVersion': legalVersion,
              'privacyVersion': legalVersion,
            },
          });
          attempts++;
          return attempts == 1
              ? http.Response('{}', 429)
              : http.Response('{"id":"member"}', 200);
        }),
      );
      await tap(t, '이메일로 회원가입');
      await t.enterText(find.byType(TextFormField).at(0), 'new@example.org');
      await t.enterText(find.byType(TextFormField).at(1), 'sample-password');
      await tap(t, '가입 요청');
      expect(find.text('비밀번호가 일치하지 않아요.'), findsOneWidget);
      expect(attempts, 0);
      await t.enterText(find.byType(TextFormField).last, 'sample-password');
      // QA-132: nothing is pre-checked and each missing consent blocks signup.
      await tap(t, '가입 요청');
      expect(find.text('만 14세 이상만 가입할 수 있어요.'), findsOneWidget);
      expect(find.text('이용약관에 동의해 주세요.'), findsOneWidget);
      expect(find.text('개인정보 처리방침에 동의해 주세요.'), findsOneWidget);
      await tap(t, '만 14세 이상이에요 (필수)');
      await tap(t, '이용약관에 동의해요 (필수)');
      await tap(t, '가입 요청');
      expect(find.text('만 14세 이상만 가입할 수 있어요.'), findsNothing);
      expect(find.text('개인정보 처리방침에 동의해 주세요.'), findsOneWidget);
      expect(attempts, 0);
      await t.tap(find.text('보기').last);
      await t.pumpAndSettle();
      expect(find.text('시행일 $legalVersion'), findsOneWidget);
      expect(find.text('1. 총칙'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, '개인정보 처리방침에 동의해요 (필수)');
      await tap(t, '가입 요청');
      expect(find.textContaining('요청이 많아요'), findsOneWidget);
      await tap(t, '가입 요청');
      expect(find.textContaining('가입 요청을 보냈어요'), findsOneWidget);
      expect(find.text('new@example.org'), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField).last).controller!.text,
        isEmpty,
      );
      expect(attempts, 2);
    },
  );
  testWidgets('QA-132 legal documents open from login and fit a small phone', (
    t,
  ) async {
    await launch(t, MockClient((_) async => http.Response(config, 200)));
    await tap(t, '이용약관');
    expect(find.text('제1조 목적'), findsOneWidget);
    await t.scrollUntilVisible(
      find.text('부칙'),
      600,
      scrollable: find.byType(Scrollable).last,
    );
    await t.pageBack();
    await t.pumpAndSettle();
    await tap(t, '개인정보 처리방침');
    await t.scrollUntilVisible(
      find.text('13. 처리방침 변경'),
      600,
      scrollable: find.byType(Scrollable).last,
    );
    expect(t.takeException(), isNull);
    for (final document in LegalDocument.values) {
      expect(document.text, isNot(contains('[')));
      expect(document.text, isNot(contains('|')));
    }
  });
  testWidgets(
    'mobile record shortcut, store selection, save once, open review and start again',
    (t) async {
      int saves = 0;
      final keys = <String?>{};
      final today = koreanDate(DateTime.now());
      final yesterday = koreanDate(
        DateTime.now().subtract(const Duration(days: 1)),
      );
      await launch(
        t,
        MockClient((r) async {
          switch (r.url.path) {
            case '/visit-check/config':
              return http.Response(config, 200);
            case '/auth/v1/token':
              return http.Response('{"access_token":"test"}', 200);
            case '/v1/me':
              return http.Response(
                '{"id":"m","nickname":"ALongNicknameForSmallPhone"}',
                200,
              );
            case '/v1/me/favorites':
              return http.Response('{"code":"SYNC_PENDING"}', 503);
            case '/v1/me/progress':
              return http.Response(
                '{"xp":0,"level":1,"todaySlotsUsed":0,"nextLevelXp":51,"missions":[]}',
                200,
              );
            case '/v1/search':
              if (r.url.queryParameters['q'] == 'Bakery') {
                return http.Response(
                  '{"stores":[{"id":"b","name":"Bread","address":"City"}]}',
                  200,
                );
              }
              return http.Response(
                '{"stores":[{"id":"s","name":"Cafe","address":"City"}]}',
                200,
              );
            case '/v1/visits':
              if (r.method == 'POST') {
                keys.add(r.headers['Idempotency-Key']);
                expect(jsonDecode(r.body), {
                  'storeId': 's',
                  'recordedDate': saves == 0 ? yesterday : today,
                  'paidKrw': saves == 0 ? 15000 : null,
                });
                saves++;
                return http.Response('{"id":"v"}', 201);
              }
              return http.Response(
                '{"items":[],"monthSummary":{"month":"2026-12","visitCount":0,"withAmount":0,"paidKrw":0}}',
                200,
              );
            case '/v1/visits/v':
              return http.Response(
                '{"id":"v","storeId":"s","storeName":"Cafe","recordedDate":"2026-12-01"}',
                200,
              );
            case '/v1/visits/v/reviews':
              return http.Response('{"items":[]}', 200);
            case '/v1/stores/s/menus':
              return http.Response('{"menus":[{"id":"a","name":"Soup"}]}', 200);
            default:
              throw StateError(r.url.path);
          }
        }),
      );
      await tap(t, '로그인');
      await t.tap(find.text('기록하기'));
      await t.pumpAndSettle();
      expect(find.text('오늘 어디서 드셨어요?').hitTestable(), findsOneWidget);
      expect(find.text('결제액 (원, 선택)'), findsNothing);
      await search(t);
      await tap(t, 'Cafe');
      await tap(t, '식당 바꾸기');
      await search(t);
      await tap(t, 'Cafe');
      final amount = find.widgetWithText(TextField, '결제액 (원, 선택)');
      final dates = find.byTooltip('방문 날짜 빠른 선택');
      await Scrollable.ensureVisible(t.element(dates), alignment: .45);
      await t.pumpAndSettle();
      await t.tap(dates);
      await t.pumpAndSettle();
      await tap(t, '어제');
      await t.enterText(amount, '15000');
      await tap(t, '방문만 저장');
      expect(find.text('방문만 저장'), findsNothing);
      await tap(t, '사진과 리뷰 남기기');
      expect(find.text('Soup'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      final next = find.widgetWithText(TextField, '다른 식당 검색');
      expect(t.widget<TextField>(next).controller!.text, isEmpty);
      await tap(t, '같은 식당 재방문');
      expect(find.byTooltip('식당 정보 및 공유'), findsOneWidget);
      expect(t.widget<TextField>(amount).controller!.text, isEmpty);
      expect(find.text('방금 저장한 방문 열기'), findsNothing);
      expect(find.text('방문 날짜 · ${dayLabel(today)}'), findsOneWidget);
      expect(saves, 1);
      await tap(t, '방문만 저장');
      await t.enterText(next, 'Bakery');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      await tap(t, 'Bread');
      expect(find.text('Bread'), findsOneWidget);
      expect(t.widget<TextField>(amount).controller!.text, isEmpty);
      expect(saves, 2);
      expect(keys.whereType<String>(), hasLength(2));
    },
  );
  for (final mode in ['direct', 'nearby', 'review']) {
    testWidgets('Naver registration shortcut: $mode, no provider data copied', (
      t,
    ) async {
      final writes = <Object>[];
      var searches = 0;
      await launch(
        t,
        MockClient((r) async {
          switch (r.url.path) {
            case '/visit-check/config':
              return http.Response(
                jsonEncode({
                  ...jsonDecode(config) as Json,
                  'naverEnabled': true,
                  'photoPilot': mode != 'review',
                }),
                200,
              );
            case '/auth/v1/token':
              return http.Response('{"access_token":"test"}', 200);
            case '/v1/me':
              // Each scenario starts a new account without a previous tab draft.
              return http.Response('{"id":"m-$mode","nickname":"Tester"}', 200);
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
            case '/v1/search/naver':
              searches++;
              return http.Response(
                '{"items":[{"title":"External","roadAddress":"Road","mapx":"1270000000","mapy":"375000000"}]}',
                200,
              );
            case '/v1/stores':
            case '/v1/store-submissions':
              writes.add(jsonDecode(r.body));
              return http.Response(
                '{"id":"s","name":"My Cafe","address":"City"}',
                201,
              );
            default:
              throw StateError(r.url.path);
          }
        }),
      );
      await tap(t, '로그인');
      Finder field(String name) => find.widgetWithText(TextField, name);
      String value(String name) =>
          t.widget<TextField>(field(name)).controller!.text;
      if (mode == 'nearby') {
        await tap(t, '내 주변 식당 찾기');
        await t.enterText(field('동네와 음식 이름'), 'City food');
        await tap(t, '네이버 지역 검색');
      } else {
        await t.enterText(field('식당 이름, 주소, 메뉴 또는 가격'), 'Cafe');
        await search(t);
        await tap(t, '네이버 지역 검색에서 따로 보기');
      }
      expect(find.text('External'), findsOneWidget);
      await tap(t, '새 식당 등록');
      expect(value('식당 이름'), mode == 'nearby' ? '' : 'Cafe');
      expect(value('식당 주소'), isEmpty);
      expect(writes, isEmpty);
      expect(find.text('네이버 지역 검색 · 선택한 식당'), findsOneWidget);
      expect(find.text('External'), findsOneWidget);
      expect(find.text('Road'), findsOneWidget);
      if (mode == 'review') {
        await t.ensureVisible(field('식당 주소'));
        await t.pumpAndSettle();
        expect(value('식당 위도'), isEmpty);
        expect(value('식당 경도'), isEmpty);
        await t.pageBack();
        await t.pumpAndSettle();
        expect(find.text('External'), findsOneWidget);
      } else {
        expect(field('식당 이름').hitTestable(), findsOneWidget);
        await tap(t, '등록하고 선택');
        expect(writes, isEmpty);
        if (mode == 'nearby') {
          await t.enterText(field('식당 이름'), 'My Cafe');
          await t.enterText(field('식당 주소'), 'City');
        } else {
          await tap(t, '이름과 주소 한 번에 입력');
          final pair = find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          );
          await t.enterText(pair, 'My Cafe');
          await tap(t, '입력란에 적용');
          expect(find.textContaining('두 줄을 입력'), findsOneWidget);
          await t.enterText(pair, 'My Cafe\r\nCity');
          await tap(t, '입력란에 적용');
          expect(value('식당 이름'), 'My Cafe');
          expect(value('식당 주소'), 'City');
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
          expect(find.text('식당 등록을 취소할까요?'), findsOneWidget);
          await tap(t, '계속 작성');
          expect(value('식당 주소'), 'City');
          await tap(t, '네이버 지역 검색에서 따로 보기');
          await tap(t, '새 식당 등록');
          expect(value('식당 이름'), 'My Cafe');
          expect(value('식당 주소'), 'City');
          expect(writes, isEmpty);
        }
        await tap(t, '등록하고 선택');
        expect(writes, [
          {'name': 'My Cafe', 'address': 'City'},
        ]);
        expect(find.text('My Cafe'), findsOneWidget);
      }
      expect(searches, {'direct': 3, 'review': 2}[mode] ?? 1);
      if (mode == 'direct') {
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.text('My Cafe'), findsNothing);
        expect(find.text('오늘 어디서 드셨어요?'), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.text('푸드다이어리를 나갈까요?'), findsOneWidget);
        await tap(t, '계속 사용');
      }
    });
  }
}
