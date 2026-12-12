import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/report_queue.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
}
