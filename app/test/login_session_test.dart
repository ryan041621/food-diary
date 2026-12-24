import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/favorite_memory.dart';
import 'package:food_diary/hosted_visits.dart';
import 'package:food_diary/login_session.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

/// 갱신할 때마다 토큰이 바뀌는 가상 인증 서버.
class Server {
  var issued = 0;
  var expiresIn = 3600;
  var refreshStatus = 200;
  var offline = false;
  var member = 'alice';
  Completer<void>? hold;
  final refreshed = <String>[];
  final revoked = <String?>[];
  final calls = <String>[];
  String? rejected;

  http.Response json(Object value, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(value)), status);

  Json tokens() {
    issued++;
    return {
      'access_token': 'access$issued',
      'refresh_token': 'refresh$issued',
      'expires_in': expiresIn,
      'user': {
        'id': member,
        'email': '$member@example.org',
        'app_metadata': {
          'providers': ['email'],
        },
      },
    };
  }

  late final client = MockClient((r) async {
    if (offline) throw http.ClientException('offline');
    switch (r.url.path) {
      case '/visit-check/config':
        return json({
          'project': 'https://project.supabase.co',
          'key': 'sb_publishable_test',
        });
      case '/auth/v1/token':
        if (r.url.queryParameters['grant_type'] == 'refresh_token') {
          refreshed.add(jsonDecode(r.body)['refresh_token'] as String);
          await hold?.future;
          if (refreshStatus != 200) return json({}, refreshStatus);
        }
        return json(tokens());
      case '/auth/v1/logout':
        expect(r.url.queryParameters['scope'], 'local');
        revoked.add(r.headers['Authorization']);
        return http.Response('', 204);
    }
    final token = r.headers['Authorization'];
    calls.add('${r.method} ${r.url.path} $token');
    if (token != null && token == rejected) {
      return json({'code': 'UNAUTHORIZED', 'message': 'expired'}, 401);
    }
    return json(switch (r.url.path) {
      '/v1/me' => {'id': member, 'nickname': member},
      '/v1/me/favorites' => {'ids': [], 'details': {}},
      '/v1/visits' => {'items': []},
      '/v1/me/progress' => {'xp': 0, 'level': 1, 'todaySlotsUsed': 0, 'nextLevelXp': 51, 'missions': []},
      _ => {},
    });
  });

  DiaryApi api({bool persist = true}) => DiaryApi(
    Uri.parse('https://worker.example'),
    client,
    persist: persist,
  );
}

Json? stored(String? Function(String) read) =>
    jsonDecode(read(LoginSession.key) ?? 'null') as Json?;

void main() {
  late Server server;
  setUp(() {
    server = Server();
    for (final key in [LoginSession.key, 'food-diary.keep-login']) {
      writeSaved(key, null);
      writeSession(key, null);
    }
  });

  test('다시 열면 바뀐 갱신 토큰으로 이어지고 비밀번호·접근 토큰은 저장하지 않는다', () async {
    await server.api().loginWithPassword('alice@example.org', 'secret');
    for (final raw in [
      readSaved(LoginSession.key)!,
      readSession(LoginSession.key)!,
    ]) {
      expect(raw, isNot(contains('secret')));
      expect(raw, isNot(contains('access1')));
      expect(raw, isNot(contains('@')));
    }
    writeSession(LoginSession.key, null); // 앱이나 브라우저를 껐다 켠 상태
    final next = server.api();
    expect(next.hasSavedLogin, isTrue);
    expect(await next.restore(), isTrue);
    expect(next.passwordEmail, 'alice@example.org');
    expect(server.refreshed, ['refresh1']);
    expect(stored(readSaved)!['refresh'], 'refresh2');
    await next.get('/me');
    expect(server.calls.single, 'GET /v1/me Bearer access2');
  });

  test('유지하지 않으면 같은 탭의 새로고침에서만 이어진다', () async {
    await server.api().loginWithPassword('a', 'b');
    final api = server.api()..keepLogin = false;
    await api.loginWithPassword('a', 'b');
    expect(readSaved(LoginSession.key), isNull);
    expect(await server.api().restore(), isTrue);
    expect(readSaved(LoginSession.key), isNull);
    writeSession(LoginSession.key, null);
    expect(await server.api().restore(), isFalse);
  });

  test('연결 오류와 서버 장애는 로그인을 지우지 않고 만료는 지운다', () async {
    await server.api().loginWithPassword('a', 'b');
    server.offline = true;
    final api = server.api();
    await expectLater(api.restore(), throwsA(isA<http.ClientException>()));
    server
      ..offline = false
      ..refreshStatus = 503;
    await expectLater(
      api.restore(),
      throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 503)),
    );
    expect(api.hasSavedLogin, isTrue);
    server.refreshStatus = 400;
    await expectLater(
      api.restore(),
      throwsA(isA<ApiFailure>().having((e) => e.code, 'code', 'SESSION_ENDED')),
    );
    expect(readSaved(LoginSession.key), isNull);
    expect(readSession(LoginSession.key), isNull);
  });

  test('만료가 가까우면 동시에 보낸 요청도 한 번만 갱신한다', () async {
    server.expiresIn = 30;
    final api = server.api();
    await api.loginWithPassword('a', 'b');
    server.expiresIn = 3600;
    await Future.wait([api.get('/me'), api.get('/visits')]);
    expect(server.refreshed, ['refresh1']);
    expect(server.calls, everyElement(endsWith('Bearer access2')));
  });

  test('서버가 401을 주면 한 번 갱신해 같은 요청을 다시 보낸다', () async {
    final api = server.api();
    await api.loginWithPassword('a', 'b');
    server.rejected = 'Bearer access1';
    await api.post('/visits', {'storeId': 'x'}, 'key');
    expect(server.calls, [
      'POST /v1/visits Bearer access1',
      'POST /v1/visits Bearer access2',
    ]);
    server.rejected = 'Bearer access2';
    server.refreshStatus = 400;
    await expectLater(
      api.get('/me'),
      throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 401)),
    );
    expect(readSaved(LoginSession.key), isNull);
  });

  test('로그아웃은 기기 값을 지우고 인증 서버의 로그인도 끝낸다', () async {
    final api = server.api();
    await api.loginWithPassword('a', 'b');
    api.signOut();
    expect(api.hasSavedLogin, isFalse);
    await pumpEventQueue();
    expect(server.revoked, ['Bearer access1']);

    server.expiresIn = -1;
    await api.loginWithPassword('a', 'b');
    api.signOut();
    await pumpEventQueue();
    expect(server.revoked.last, 'Bearer access3');
  });

  test('갱신 중 로그아웃하면 늦게 온 응답이 로그인을 되살리지 않는다', () async {
    await server.api().loginWithPassword('a', 'b');
    final api = server.api();
    server.hold = Completer();
    final restoring = api.restore();
    await pumpEventQueue();
    api.signOut(revoke: false);
    server.hold!.complete();
    expect(await restoring, isFalse);
    expect(api.hasSavedLogin, isFalse);
  });

  test('다른 탭의 최신 토큰은 같은 계정일 때만 쓴다', () async {
    final first = server.api();
    await first.loginWithPassword('a', 'b');
    final old = readSession(LoginSession.key);
    await Future<void>.delayed(const Duration(milliseconds: 3));
    await server.api().restore(); // 다른 탭이 refresh2로 갱신
    writeSession(LoginSession.key, old);
    await Future<void>.delayed(const Duration(milliseconds: 3));
    await server.api().restore();
    expect(server.refreshed, ['refresh1', 'refresh2']);

    // 다른 탭에서 bob이 로그인해도 이 탭은 alice를 유지하고 bob을 덮지 않는다.
    final alice = readSession(LoginSession.key);
    server.member = 'bob';
    await server.api().loginWithPassword('b', 'b');
    writeSession(LoginSession.key, alice);
    server.member = 'alice';
    final tab = server.api();
    await tab.restore();
    expect(server.refreshed.last, 'refresh3');
    expect(stored(readSaved)!['user'], 'bob');
    tab.signOut();
    expect(stored(readSaved)!['user'], 'bob');
  });

  test('다른 탭에서 로그아웃했으면 되살린 탭도 로그인하지 않는다', () async {
    await server.api().loginWithPassword('a', 'b');
    writeSaved(LoginSession.key, null);
    expect(await server.api().restore(), isFalse);
  });

  test('탈퇴 재인증용 로그인은 저장하지 않는다', () async {
    await server.api(persist: false).loginWithPassword('a', 'b');
    expect(readSaved(LoginSession.key), isNull);
    expect(readSession(LoginSession.key), isNull);
  });

  Future<void> open(WidgetTester tester, {bool restore = true}) async {
    tester.view.physicalSize = const Size(400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        home: HostedVisits(api: server.api(), restore: restore),
      ),
    );
  }

  testWidgets('로그인한 뒤 다시 열면 로그인 화면 없이 홈이 열린다', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField).at(0), 'alice@example.org');
    await tester.enterText(find.byType(TextField).at(1), 'secret');
    await tester.tap(find.text('로그인'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('홈 바로가기'), findsOneWidget);

    server.hold = Completer();
    await open(tester);
    await tester.pump();
    expect(find.text('로그인 상태를 확인하고 있어요'), findsOneWidget);
    expect(find.text('비밀번호'), findsNothing);
    server.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.byTooltip('홈 바로가기'), findsOneWidget);

    // 다른 탭의 로그아웃 뒤에는 저장된 다른 계정으로 넘어가지 않는다.
    await open(tester, restore: false);
    await tester.pumpAndSettle();
    expect(find.text('비밀번호'), findsOneWidget);
  });

  testWidgets('연결이 끊기면 다시 시도하고, 만료되면 로그인 화면으로 간다', (tester) async {
    await server.api().loginWithPassword('a', 'b');
    server.offline = true;
    await open(tester);
    await tester.pumpAndSettle();
    expect(find.text('연결을 확인하고 다시 시도해 주세요.'), findsOneWidget);
    expect(find.text('비밀번호'), findsNothing);
    server.offline = false;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('홈 바로가기'), findsOneWidget);

    server.refreshStatus = 400;
    await open(tester);
    await tester.pumpAndSettle();
    expect(find.text('로그인이 만료되었어요. 다시 로그인해 주세요.'), findsOneWidget);
    expect(find.text('비밀번호'), findsOneWidget);
  });

  testWidgets('로그인 상태 유지하기를 끄면 기기에 저장하지 않고 선택을 기억한다', (tester) async {
    await open(tester);
    await tester.tap(find.text('로그인 상태 유지하기'));
    await tester.pumpAndSettle();
    expect(find.text('앱을 완전히 닫으면 다시 로그인해요'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), 'secret');
    await tester.tap(find.text('로그인'));
    await tester.pumpAndSettle();
    expect(readSaved(LoginSession.key), isNull);
    writeSession(LoginSession.key, null);
    await open(tester);
    await tester.pumpAndSettle();
    expect(find.text('앱을 완전히 닫으면 다시 로그인해요'), findsOneWidget);
  });
}
