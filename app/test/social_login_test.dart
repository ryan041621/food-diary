import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/hosted_visits.dart';
import 'package:food_diary/social_login.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final origin = Uri.parse('https://worker.example/');
  late DiaryApi api;
  late Uri sent;
  String? stored;
  int calls = 0, cleaned = 0;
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
    calls = cleaned = 0;
    stored = null;
    api = DiaryApi(
      origin,
      MockClient((r) async {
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
          return http.Response(
            '{"code":"PROFILE_REQUIRED","message":"nickname"}',
            404,
          );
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
}
