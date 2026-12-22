import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/withdrawal.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final cancel in [true, false]) {
    testWidgets(
      'password reauthentication and explicit confirmation, cancel=$cancel',
      (t) async {
        int logins = 0, requests = 0;
        bool? result;
        final api = DiaryApi(
          Uri.parse('https://worker.example'),
          MockClient((r) async {
            switch (r.url.path) {
              case '/visit-check/config':
                return http.Response(
                  '{"project":"https://project.supabase.co","key":"sb_publishable_test"}',
                  200,
                );
              case '/auth/v1/token':
                expect(r.url.host, 'project.supabase.co');
                expect(
                  jsonDecode(r.body)['password'],
                  logins == 0 ? 'first' : 'again',
                );
                return http.Response(
                  '{"access_token":"session${++logins}"}',
                  200,
                );
              case '/v1/me/withdrawal-challenge':
                expect(r.headers['Authorization'], 'Bearer session1');
                expect(r.body, '{}');
                return http.Response('{"challenge":"ticket"}', 200);
              case '/v1/me/withdrawal':
                expect(r.headers['Authorization'], 'Bearer session2');
                expect(jsonDecode(r.body), {
                  'confirm': true,
                  'challenge': 'ticket',
                });
                requests++;
                return http.Response('{"status":"processing"}', 202);
              case '/v1/me':
                expect(
                  r.headers['Authorization'],
                  cancel ? 'Bearer session1' : null,
                );
                return http.Response('{}', 200);
              default:
                throw StateError('unexpected call');
            }
          }),
        );
        await api.loginWithPassword('test@example.org', 'first');
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => TextButton(
                  onPressed: () async {
                    result = await Navigator.push<bool>(
                      ctx,
                      MaterialPageRoute<bool>(
                        builder: (_) =>
                            Withdrawal(api: api, email: 'test@example.org'),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        Future<void> tap(String text) async {
          await t.ensureVisible(find.text(text));
          await t.tap(find.text(text));
          await t.pumpAndSettle();
        }

        await tap('open');
        await t.enterText(find.byType(TextField), 'again');
        await tap('비밀번호로 다시 인증');
        expect(
          t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNull,
        );
        expect(requests, 0);
        if (cancel) {
          await tap('취소');
        } else {
          await t.enterText(find.byType(TextField), '탈퇴');
          await t.pumpAndSettle();
          await tap('회원 탈퇴 확정');
        }
        expect(result, !cancel);
        expect(requests, cancel ? 0 : 1);
        await api.get('/me');
      },
    );
  }
}
