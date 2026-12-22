import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/report_queue.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('member appeal and moderator decision use the returned version', (
    tester,
  ) async {
    var filed = false;
    var decided = false;
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((r) async {
        if (r.method == 'POST') {
          expect(r.headers['Idempotency-Key'], isNotEmpty);
          if (r.url.path == '/v1/appeals') {
            expect(jsonDecode(r.body), {'sanctionId': 's', 'reason': 'case'});
            filed = true;
            return http.Response('{"id":"a","status":"pending"}', 202);
          }
          expect(r.url.path, '/v1/admin/appeals/a/actions');
          expect(jsonDecode(r.body), {
            'action': 'accept',
            'reason': 'valid',
            'expectedVersion': 2,
          });
          decided = true;
          return http.Response('{"status":"accept"}', 200);
        }
        return http.Response(
          jsonEncode({
            'items': decided
                ? []
                : [
                    {
                      'id': 's',
                      'kind': 'revoke_xp',
                      'xp': 40,
                      'reason': 'review',
                      'version': 2,
                      'createdAt': '2026-12-11T00:00:00Z',
                      if (filed) 'appealId': 'a',
                      if (filed) 'appeal': 'case',
                    },
                  ],
          }),
          200,
        );
      }),
    );
    Future<void> open(bool admin) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SanctionsPage(
            key: ValueKey(admin),
            api: api,
            admin: admin,
            canAct: admin,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    await open(false);
    expect(find.text('대상 XP · 40'), findsOneWidget);
    await tap('이의 신청하기');
    await tester.enterText(find.byType(TextField), 'case');
    await tap('보내기');
    expect(find.text('심사 대기 중'), findsOneWidget);
    await open(true);
    await tap('이의 수용');
    await tester.enterText(find.byType(TextField), 'valid');
    await tap('확인');
    expect(decided, isTrue);
    expect(find.text('심사할 이의 신청이 없어요.'), findsOneWidget);
  });
  testWidgets('read-only auditor and retry-safe decisions with audit trail', (
    tester,
  ) async {
    bool hidden = false;
    final keys = <String?>[];
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((r) async {
        if (r.method == 'POST') {
          expect(r.url.path, '/v1/admin/reports/r/actions');
          expect(jsonDecode(r.body), {
            'action': 'hide',
            'reason': 'spam',
            'expectedVersion': 1,
          });
          keys.add(r.headers['Idempotency-Key']);
          if (keys.length == 1) return http.Response('{}', 503);
          hidden = true;
          return http.Response('{"id":"r","version":2,"status":"closed"}', 200);
        }
        expect(r.url.path, '/v1/admin/reports');
        final closed = r.url.queryParameters['status'] == 'closed';
        return http.Response(
          jsonEncode({
            'items': hidden == closed
                ? [
                    {
                      'id': 'r',
                      'entityType': 'comment',
                      'content': 'test',
                      'version': hidden ? 2 : 1,
                      'createdAt': '2026-12-11T23:00:00Z',
                      'reason': 'abuse',
                      'canRestore': hidden,
                      'history': hidden
                          ? [
                              {
                                'action': 'hide',
                                'actor': 'staff',
                                'reason': 'spam',
                                'recordedAt': '2026-12-12T01:00:00Z',
                              },
                            ]
                          : [],
                    },
                  ]
                : [],
            'nextCursor': null,
          }),
          200,
        );
      }),
    );
    Future<void> open(bool canAct) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ReportQueue(key: ValueKey(canAct), api: api, canAct: canAct),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await open(false);
    expect(find.text('신고 사유 · abuse'), findsOneWidget);
    expect(find.text('숨김'), findsNothing);
    await open(true);
    await tap('숨김');
    await tap('확인');
    expect(keys, isEmpty);
    await tester.enterText(find.byType(TextField), 'spam');
    await tap('확인');
    expect(find.text('spam'), findsOneWidget);
    await tap('확인');
    expect(keys.length, 2);
    expect(keys.first, isNotNull);
    expect(keys.first, keys.last);
    expect(find.text('신고 내역이 없어요.'), findsOneWidget);
    await tap('처리 완료');
    await tap('처리 이력 1건');
    expect(find.text('숨김 · spam'), findsOneWidget);
    expect(find.text('숨김 해제'), findsOneWidget);
  });
  testWidgets(
    'hold and release preserve the open report and use its latest version',
    (tester) async {
      final events = <Json>[];
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((r) async {
          if (r.method == 'POST') {
            final body = jsonDecode(r.body) as Json;
            expect(body['expectedVersion'], events.length + 1);
            events.add({
              ...body,
              'actor': 'staff',
              'recordedAt': '2026-12-12T01:00:00Z',
            });
            return http.Response('{}', 200);
          }
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'r',
                  'entityType': 'review',
                  'content': 'review',
                  'version': events.length + 1,
                  'createdAt': '2026-12-11T23:00:00Z',
                  'reason': 'abuse',
                  'history': events,
                },
              ],
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(home: ReportQueue(api: api, canAct: true)),
      );
      await tester.pumpAndSettle();
      for (final label in ['방문 XP 보류', 'XP 보류 해제']) {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'check');
        await tester.tap(find.text('확인'));
        await tester.pumpAndSettle();
      }
      expect(events.map((e) => e['action']), ['hold_xp', 'release_xp']);
      expect(find.text('방문 XP 보류'), findsOneWidget);
      expect(find.text('처리 이력 2건'), findsOneWidget);
    },
  );
  testWidgets('photo hints load on demand and handle a change to private', (
    t,
  ) async {
    final reads = <String>[];
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((r) async {
        if (r.url.path == '/v1/admin/reports') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'r',
                  'entityType': 'review',
                  'content': 'review',
                  'version': 1,
                  'createdAt': '2026-12-11T23:00:00Z',
                  'reason': 'abuse',
                  'history': [],
                  'photoComparison': {
                    'reported': 'first',
                    'candidate': 'next',
                    'distance': 3,
                  },
                },
              ],
            }),
            200,
          );
        }
        expect(r.method, 'GET');
        reads.add(r.url.path);
        return http.Response('{}', 404);
      }),
    );
    for (final moderator in [false, true]) {
      await t.pumpWidget(
        MaterialApp(
          home: ReportQueue(
            key: ValueKey(moderator),
            api: api,
            canAct: moderator,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('유사 사진 비교'), moderator ? findsOneWidget : findsNothing);
    }
    expect(reads, isEmpty);
    await t.tap(find.text('유사 사진 비교'));
    await t.pumpAndSettle();
    expect(reads, ['/v1/reviews/first/photo', '/v1/reviews/next/photo']);
    expect(find.textContaining('사진을 확인할 수 없어요'), findsOneWidget);
    expect(find.textContaining('제재하지 마세요'), findsOneWidget);
  });
}
