import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/hosted_visits.dart';
import 'package:food_diary/diary_hub.dart';
import 'package:food_diary/visit_draft.dart';
import 'package:food_diary/social_login.dart';
import 'package:food_diary/legal_text.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final origin = Uri.parse('https://worker.example/');
  late DiaryApi api;
  late Uri sent;
  String? stored;
  int calls = 0, cleaned = 0;
  bool configOffline = false;
  bool existingMember = false;
  int withdrawals = 0;
  final consents = <Json>[], profiles = <Json>[];
  int accountStatus = 200;
  SocialLogin flow(String path) => SocialLogin(
    origin.resolve(path),
    (value) => stored = value,
    () {
      final value = stored;
      stored = null;
      return value;
    },
    (url) => sent = Uri.parse(url),
    () => cleaned++,
  );
  setUp(() {
    calls = cleaned = withdrawals = 0;
    existingMember = false;
    consents.clear();
    profiles.clear();
    accountStatus = 200;
    configOffline = false;
    stored = null;
    api = DiaryApi(
      origin,
      MockClient((r) async {
        if (r.url.path == '/visit-check/config' && configOffline) {
          return http.Response('{}', 503);
        }
        if (r.url.path == '/visit-check/config')
          return http.Response(
            jsonEncode({
              'project': 'https://project.supabase.co',
              'key': 'sb_publishable_test',
              'providers': ['google', 'unknown', 'custom:naver'],
            }),
            200,
          );
        if (r.url.path == '/v1/me') {
          expect(r.headers['Authorization'], 'Bearer fixture');
          if (r.method == 'PUT') {
            profiles.add(jsonDecode(r.body) as Json);
            return http.Response('{"id":"member","nickname":"me"}', 200);
          }
          if (existingMember) {
            return http.Response('{"id":"member","nickname":"me"}', 200);
          }
          return http.Response(
            '{"code":"PROFILE_REQUIRED","message":"nickname"}',
            404,
          );
        }
        if (r.url.path == '/auth/v1/user') {
          expect(r.url.host, 'project.supabase.co');
          expect(r.headers['Authorization'], 'Bearer fixture');
          expect(r.headers['apikey'], 'sb_publishable_test');
          if (r.method == 'PUT') {
            if (accountStatus != 200) return http.Response('{}', accountStatus);
            consents.add((jsonDecode(r.body) as Json)['data'] as Json);
          }
          return http.Response(
            '{"id":"member","user_metadata":{"full_name":"me"}}',
            accountStatus,
          );
        }
        if (r.url.path == '/v1/visits') {
          return http.Response('{"items":[]}', 200);
        }
        if (r.url.path == '/v1/me/withdrawal') {
          expect(r.method, 'PUT');
          expect(r.headers['Authorization'], 'Bearer fixture');
          expect(jsonDecode(r.body), {'challenge': 'ticket', 'confirm': true});
          withdrawals++;
          return http.Response('{"status":"processing"}', 202);
        }
        calls++;
        expect(cleaned, 1);
        expect(stored, isNull);
        expect(
          r.url.toString(),
          'https://project.supabase.co/auth/v1/token?grant_type=pkce',
        );
        expect(r.headers['apikey'], 'sb_publishable_test');
        final body = jsonDecode(r.body) as Json;
        expect(body['auth_code'], 'abc');
        final verifier = body['code_verifier'] as String;
        expect(verifier.length, 43);
        expect(sent.toString(), isNot(contains(verifier)));
        expect(
          sent.queryParameters['code_challenge'],
          base64Url
              .encode(sha256.convert(ascii.encode(verifier)).bytes)
              .replaceAll('=', ''),
        );
        return http.Response('{"access_token":"fixture"}', 200);
      }),
    );
  });
  test(
    'PKCE code consumed once and only configured providers can start',
    () async {
      final login = flow('/');
      expect(await login.initialize(api), false);
      expect(login.providers, ['google', 'custom:naver']);
      await expectLater(login.start(api, 'kakao'), throwsA(isA<ApiFailure>()));
      await login.start(api, 'custom:naver');
      expect(sent.queryParameters['provider'], 'custom:naver');
      expect(sent.queryParameters['redirect_to'], origin.toString());
      expect(await flow('/?code=abc').initialize(api), true);
      await expectLater(
        flow('/?code=abc').initialize(api),
        throwsA(isA<ApiFailure>()),
      );
      expect(calls, 1);
    },
  );
  for (final path in [
    '/?error=access_denied',
    '/#error=access_denied',
    '/?code=a&code=b',
    '/?code=expired',
  ]) {
    test('reject and clean $path', () async {
      await flow('/').start(api, 'google');
      if (path.contains('expired'))
        stored = jsonEncode({...jsonDecode(stored!) as Json, 'time': 1});
      await expectLater(flow(path).initialize(api), throwsA(isA<ApiFailure>()));
      expect(calls, 0);
      expect(stored, isNull);
      expect(cleaned, 1);
    });
  }
  testWidgets('retry configuration without redirect or second code exchange', (
    t,
  ) async {
    await flow('/').start(api, 'google');
    final callback = flow('/?code=abc');
    configOffline = true;
    await t.pumpWidget(
      MaterialApp(
        home: HostedVisits(api: api, social: callback),
      ),
    );
    await t.pumpAndSettle();
    expect(stored, isNull);
    expect(cleaned, 1);
    expect(calls, 0);
    configOffline = false;
    await t.tap(find.text('소셜 로그인 다시 시도'));
    await t.pumpAndSettle();
    expect(find.text('닉네임 (필수)'), findsOneWidget);
    expect(await callback.initialize(api), false);
    expect(cleaned, 1);
    expect(calls, 1);
  });
  test('discard interrupted login when another account signs in', () async {
    await flow('/').start(api, 'google', withdrawal: 'ticket');
    final callback = flow('/?code=abc');
    configOffline = true;
    await expectLater(callback.initialize(api), throwsA(isA<ApiFailure>()));
    callback.discardCallback();
    configOffline = false;
    expect(await callback.initialize(api), false);
    expect(callback.withdrawalChallenge, isNull);
    expect(calls, 0);
  });
  test('malformed saved verifier cannot initiate a token exchange', () async {
    for (final state in ['{', '[]', '{"time":1,"verifier":123}']) {
      stored = state;
      await expectLater(
        flow('/?code=abc').initialize(api),
        throwsA(isA<ApiFailure>()),
      );
    }
    expect(calls, 0);
  });
  testWidgets('social sign in uses required nickname screen', (t) async {
    await flow('/').start(api, 'google');
    await t.pumpWidget(
      MaterialApp(
        home: HostedVisits(api: api, social: flow('/?code=abc')),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('닉네임 (필수)'), findsOneWidget);
    expect(calls, 1);
  });
  for (final lookup in [200, 503]) {
    testWidgets('QA-135 first social login needs consent (lookup $lookup)', (
      t,
    ) async {
      await flow('/').start(api, 'google');
      accountStatus = lookup;
      await t.pumpWidget(
        MaterialApp(
          home: HostedVisits(api: api, social: flow('/?code=abc')),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
      }

      final boxes = find.byType(CheckboxListTile);
      expect(boxes, findsNWidgets(3));
      for (final box in t.widgetList<CheckboxListTile>(boxes)) {
        expect(box.value, false);
      }
      await t.enterText(find.byType(TextField).first, 'me');
      await tap(boxes.at(0));
      await tap(find.text('프로필 저장'));
      expect(find.text('이용약관에 동의해 주세요.'), findsOneWidget);
      expect(find.text('개인정보 처리방침에 동의해 주세요.'), findsOneWidget);
      expect(consents, isEmpty);
      expect(profiles, isEmpty);
      await tap(boxes.at(1));
      await tap(boxes.at(2));
      if (lookup != 200) {
        // The profile is not created while the consent cannot be stored.
        await tap(find.text('프로필 저장'));
        expect(profiles, isEmpty);
        expect(boxes, findsNWidgets(3));
        accountStatus = 200;
      }
      await tap(find.text('프로필 저장'));
      expect(consents.single['ageOver14'], true);
      expect(consents.single['termsVersion'], legalVersion);
      expect(consents.single['privacyVersion'], legalVersion);
      expect(
        DateTime.parse(consents.single['consentedAt'] as String).isUtc,
        true,
      );
      expect(profiles.single['nickname'], 'me');
      expect(boxes, findsNothing);
    });
  }
  testWidgets(
    'QA-135 existing member signs in with Google without consent again',
    (t) async {
      existingMember = true;
      await flow('/').start(api, 'google');
      await t.pumpWidget(
        MaterialApp(
          home: HostedVisits(api: api, social: flow('/?code=abc')),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('me님'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(consents, isEmpty);
    },
  );
  testWidgets(
    'social reauthentication returns to confirmation without submitting',
    (t) async {
      await flow('/').start(api, 'google', withdrawal: 'private-ticket');
      expect(sent.toString(), isNot(contains('private-ticket')));
      await t.pumpWidget(
        MaterialApp(
          home: HostedVisits(api: api, social: flow('/?code=abc')),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('회원 탈퇴 확정'), findsOneWidget);
      expect(calls, 1);
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      expect(find.text('닉네임 (필수)'), findsOneWidget);
    },
  );
  testWidgets('confirmed social withdrawal clears only the matching draft', (
    t,
  ) async {
    existingMember = true;
    final key = SavedStores('member').key;
    final other = SavedStores('other').key;
    final draft = VisitDraft(
      {'id': 'store', 'name': 'Cafe'},
      '2020-01-02',
      '3200',
    );
    for (final account in [key, other]) {
      VisitDraft.write(account, draft);
      addTearDown(() {
        VisitDraft.write(account, null);
      });
    }
    await flow('/').start(api, 'google', withdrawal: 'ticket');
    await t.pumpWidget(
      MaterialApp(
        home: HostedVisits(api: api, social: flow('/?code=abc')),
      ),
    );
    await t.pumpAndSettle();
    expect(withdrawals, 0);
    expect(VisitDraft.read(key)?.amount, '3200');
    await t.enterText(find.byType(TextField), '탈퇴');
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('회원 탈퇴 확정'));
    await t.tap(find.text('회원 탈퇴 확정'));
    await t.pumpAndSettle();
    expect(withdrawals, 1);
    expect(VisitDraft.read(key), isNull);
    expect(VisitDraft.read(other)?.amount, '3200');
    expect(find.text('로그인'), findsOneWidget);
  });
}
