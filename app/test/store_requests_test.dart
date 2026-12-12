import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/store_requests.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );
  testWidgets(
    'store submission reuses evidence and request key after a lost response',
    (t) async {
      t.view.physicalSize = const Size(800, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final keys = <String?>[], ids = <String>[];
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((r) async {
          if (r.method == 'PUT') {
            expect(r.url.path, startsWith('/v1/store-evidence/'));
            ids.add(r.url.pathSegments.last);
            return http.Response('{}', 201);
          }
          expect(r.url.path, '/v1/store-submissions');
          if (r.method == 'POST') {
            keys.add(r.headers['Idempotency-Key']);
            expect(jsonDecode(r.body), {
              'name': 'Cafe',
              'address': 'Road',
              'lat': 37,
              'lng': 127,
              'evidenceUploadId': ids.first,
            });
            return http.Response('{}', keys.length == 1 ? 503 : 202);
          }
          return http.Response(
            '{"items":[{"id":"a","name":"Cafe","address":"Road","status":"pending"}]}',
            200,
          );
        }),
      );
      await t.pumpWidget(
        MaterialApp(
          home: StoreRequests(
            api: api,
            initialName: 'Cafe',
            pick: () async => MealPhoto('x.png', 'image/png', png),
          ),
        ),
      );
      for (final (i, value) in ['Road', '37', '127'].indexed) {
        await t.enterText(find.byType(TextField).at(i + 1), value);
      }
      await t.tap(find.text('등록 검토 요청'));
      await t.pumpAndSettle();
      expect(keys, isEmpty);
      await t.tap(find.text('간판 사진 선택'));
      await t.pumpAndSettle();
      for (int i = 0; i < 2; i++) {
        await t.tap(find.text('등록 검토 요청'));
        await t.pumpAndSettle();
      }
      expect(keys, hasLength(2));
      expect(keys.first, isNotEmpty);
      expect(keys.first, keys.last);
      expect(ids.first, ids.last);
      expect(find.text('Cafe · 검토 중'), findsOneWidget);
    },
  );
  testWidgets(
    'correction sends only original store fields and shows the change',
    (t) async {
      t.view.physicalSize = const Size(800, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      const old = {'id': 'abc', 'name': 'Cafe', 'address': 'Road'};
      final posts = <Json>[];
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((r) async {
          if (r.method == 'PUT') return http.Response('{}', 201);
          if (r.method == 'POST') {
            posts.add(jsonDecode(r.body) as Json);
            return http.Response('{}', 202);
          }
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'a',
                  'name': 'Updated',
                  'address': 'Road',
                  'status': 'pending',
                  'correctionOf': old,
                },
              ],
            }),
            200,
          );
        }),
      );
      await t.pumpWidget(
        MaterialApp(
          home: StoreRequests(
            api: api,
            correctionOf: {...old, 'price': 2000},
            pick: () async => MealPhoto('x.png', 'image/png', png),
          ),
        ),
      );
      await t.tap(find.text('수정 검토 요청'));
      await t.pumpAndSettle();
      expect(find.textContaining('수정할 식당'), findsOneWidget);
      for (final (i, value) in ['Updated', 'Road', '37', '127'].indexed) {
        await t.enterText(find.byType(TextField).at(i), value);
      }
      await t.tap(find.text('간판 사진 선택'));
      await t.pumpAndSettle();
      await t.tap(find.text('수정 검토 요청'));
      await t.pumpAndSettle();
      expect(posts.single['correctionOf'], old);
      expect(posts.single['name'], 'Updated');
      await t.tap(find.text('Updated · 검토 중'));
      await t.pumpAndSettle();
      expect(find.text('수정 전 · Cafe · Road'), findsOneWidget);
      expect(find.text('수정 후 · Updated · Road'), findsOneWidget);
    },
  );
  testWidgets('moderator records a reason and reloads history', (t) async {
    bool done = false;
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((r) async {
        if (r.url.path == '/v1/store-evidence/p')
          return http.Response.bytes(png, 200);
        if (r.method == 'PUT') {
          expect(r.url.path, '/v1/admin/store-submissions/a');
          expect(jsonDecode(r.body), {'reason': 'verified', 'approve': true});
          done = true;
          return http.Response('{}', 200);
        }
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 'a',
                'name': 'Cafe',
                'address': 'Road',
                'status': done ? 'accepted' : 'pending',
                if (!done) 'evidenceUploadId': 'p',
              },
            ],
          }),
          200,
        );
      }),
    );
    await t.pumpWidget(MaterialApp(home: StoreRequests(api: api, admin: true)));
    await t.pumpAndSettle();
    await t.tap(find.text('Cafe · 검토 중'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('승인'));
    await t.tap(find.text('승인'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'verified');
    await t.pumpAndSettle();
    await t.tap(find.text('결정 저장'));
    await t.pumpAndSettle();
    expect(find.text('Cafe · 승인'), findsOneWidget);
    expect(done, true);
  });
}
