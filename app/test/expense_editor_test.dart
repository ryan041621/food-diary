import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/expense_editor.dart';
import 'package:food_diary/leave_guard.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );
  for (final mode in ['replace', 'delete', 'payment', 'conflict', 'back']) {
    testWidgets('private expense $mode', (tester) async {
      final uploads = <String>[];
      final patches = <Json>[];
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((req) async {
          if (req.method == 'PUT') {
            expect(req.url.path, startsWith('/v1/receipts/'));
            uploads.add(req.url.pathSegments.last);
            return http.Response('{}', uploads.length == 1 ? 503 : 201);
          }
          if (req.url.path == '/v1/receipts/old')
            return http.Response.bytes(png, 200);
          expect(req.url.path, '/v1/visits/v');
          if (req.method == 'PATCH') {
            expect(req.headers['If-Match'], '"2"');
            patches.add(jsonDecode(req.body) as Json);
            return http.Response('{}', mode == 'conflict' ? 409 : 200);
          }
          return http.Response(
            '{"id":"v","storeName":"Cafe","paidKrw":300,"recordedDate":"2026-01-02","expenseVersion":2,"receiptUploadId":"old"}',
            200,
          );
        }),
      )..reviewsEnabled = mode != 'payment';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => Navigator.push(
                  ctx,
                  MaterialPageRoute<bool>(
                    builder: (_) => ExpenseEditor(
                      api: api,
                      visitId: 'v',
                      pickPhoto: () async =>
                          MealPhoto('p.png', 'image/png', png),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        final f = find.text(label);
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      if (mode == 'back') {
        await tester.binding.setSurfaceSize(const Size(320, 680));
        addTearDown(() => tester.binding.setSurfaceSize(null));
      }
      await tap('open');
      if (mode == 'back') {
        expect(LeaveGuard.pending, isFalse);
        await tester.enterText(find.byType(TextField), '12000');
        expect(LeaveGuard.pending, isTrue);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tap('계속 작성');
        expect(find.text('12000'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tap('작성 취소 후 뒤로가기');
        expect(find.text('open'), findsOneWidget);
        expect(LeaveGuard.pending, isFalse);
        expect(patches, isEmpty);
        return;
      }
      await tester.enterText(find.byType(TextField), '-1');
      await tap('지출 저장');
      expect(patches, isEmpty);
      await tester.enterText(
        find.byType(TextField),
        mode == 'delete' ? '' : '0',
      );
      if (mode == 'replace') {
        await tap('영수증 교체');
        await tap('지출 저장');
        expect(patches, isEmpty);
      }
      if (mode == 'delete') {
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -200),
        );
        await tester.pumpAndSettle();
        await tap('영수증 삭제');
        await tap('지출 저장');
        await tap('취소');
        expect(patches, isEmpty);
      }
      await tap('지출 저장');
      if (mode == 'delete') await tap('삭제');
      if (mode == 'conflict') {
        await tap('수정 내용 버리고 다시 불러오기');
        expect(find.text('300'), findsOneWidget);
      } else {
        expect(find.text('open'), findsOneWidget);
      }
      if (mode == 'replace') {
        expect(uploads.length, 2);
        expect(uploads.first, uploads.last);
      }
      expect(patches.single, {
        'paidKrw': mode == 'delete' ? null : 0,
        if (mode == 'replace') 'receiptUploadId': uploads.last,
        if (mode == 'delete') 'receiptUploadId': null,
      });
    });
  }
}
