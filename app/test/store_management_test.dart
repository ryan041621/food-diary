import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/store_management.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final mode in ['merge', 'move', 'close', 'audit']) {
    testWidgets('store management $mode', (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final changes = <http.Request>[];
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((req) async {
          if (req.method == 'POST') {
            changes.add(req);
            return http.Response('{}', 200);
          }
          if (req.url.path == '/v1/admin/stores')
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'id': 'h',
                    'name': 'Closed',
                    'address': 'Old',
                    'reviewer': 'Joe',
                    'reason': 'verified',
                    'action': 'close',
                    'decidedAt': '2026-12-01T01:00:00Z',
                  },
                ],
              }),
              200,
            );
          expect(mode, isNot('audit'));
          expect(req.url.path, '/v1/search');
          return http.Response(
            jsonEncode({
              'stores': [
                {'id': 'a', 'name': 'Cafe', 'address': 'First'},
                {'id': 'b', 'name': 'Bistro', 'address': 'Second'},
              ],
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => Navigator.push(
                  ctx,
                  MaterialPageRoute<bool>(
                    builder: (_) =>
                        StoreManagement(api: api, canAct: mode != 'audit'),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await tap('open');
      expect(find.text('폐업 · Closed'), findsOneWidget);
      if (mode == 'audit') {
        expect(find.text('Cafe'), findsNothing);
        expect(find.text('변경 내용 확인'), findsNothing);
        return;
      }
      await tap('Cafe');
      // Nothing irreversible is chosen for the reviewer.
      expect(find.text('변경 내용 확인'), findsNothing);
      if (mode == 'merge') {
        await tap('중복 병합');
        await tap('Bistro');
      }
      if (mode == 'close') await tap('폐업');
      if (mode == 'move') {
        await tap('주소 이전');
        await tester.enterText(find.byType(TextField).first, 'Third');
      }
      await tester.enterText(find.byType(TextField).last, 'verified');
      await tap('변경 내용 확인');
      await tap('취소');
      expect(changes, isEmpty);
      await tap('변경 내용 확인');
      await tap('변경 확정');
      expect(changes.single.url.path, '/v1/admin/stores/a');
      expect(changes.single.headers['Idempotency-Key'], isNotEmpty);
      expect(jsonDecode(changes.single.body), {
        'action': mode,
        'reason': 'verified',
        if (mode == 'merge') 'targetId': 'b',
        if (mode == 'move') 'address': 'Third',
      });
      expect(find.text('open'), findsOneWidget);
    });
  }
}
