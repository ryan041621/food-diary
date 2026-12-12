import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/store_menus.dart';
import 'package:food_diary/menu_queue.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );
  testWidgets(
    'menu board pages survive submission failure and retry in order',
    (tester) async {
      final uploads = <String>[];
      final keys = <String?>[];
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((req) async {
          if (req.method == 'PUT') {
            expect(req.url.path, startsWith('/v1/menu-boards/'));
            uploads.add(req.url.pathSegments.last);
            return http.Response('{}', 201);
          }
          if (req.method == 'POST') {
            expect(req.url.path, '/v1/menu-submissions');
            final data = jsonDecode(req.body);
            expect(data['menuBoardUploadIds'], uploads.take(2).toList());
            expect(data['candidate'], {'name': 'Soup', 'priceKrw': 4000});
            keys.add(req.headers['Idempotency-Key']);
            return http.Response('{}', keys.length == 1 ? 503 : 202);
          }
          return http.Response(
            '{"menus":[],"priceProposalsEnabled":true,"submitted":[]}',
            200,
          );
        }),
      )..reviewsEnabled = true;
      await tester.pumpWidget(
        MaterialApp(
          home: StoreMenus(
            api: api,
            store: {'id': 's', 'name': 'Cafe'},
            pickPhoto: () async => MealPhoto('a.png', 'image/png', png),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Soup');
      await tester.enterText(find.byType(TextField).last, '4000');
      Future<void> press(String label) async {
        final f = find.textContaining(label).first;
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await press('메뉴판 사진 추가');
      await press('메뉴판 사진 추가');
      await press('빼기');
      await press('메뉴판 사진 추가');
      await press('메뉴 제안');
      expect(find.text('메뉴판 사진 추가 (2/6)'), findsOneWidget);
      await press('메뉴 제안');
      expect(uploads.length, 4);
      expect(uploads.toSet().length, 2);
      expect(keys.length, 2);
      expect(keys.first, keys.last);
      expect(find.text('메뉴판 사진 추가 (0/6)'), findsOneWidget);
    },
  );
  testWidgets('menu moderation shows evidence and records a reason', (
    tester,
  ) async {
    var decided = false;
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((req) async {
        if (req.url.path == '/v1/menu-boards/p')
          return http.Response.bytes(png, 200);
        if (req.method == 'POST') {
          expect(req.url.path, '/v1/admin/menus/c');
          expect(jsonDecode(req.body), {'approve': true, 'reason': 'ok'});
          decided = true;
          return http.Response('{}', 200);
        }
        return http.Response(
          jsonEncode({
            'items': decided
                ? []
                : [
                    {
                      'id': 'c',
                      'name': 'Soup',
                      'storeName': 'Cafe',
                      'address': 'Seoul',
                      'boardIds': ['p'],
                      'priceKrw': 1000,
                      'agreements': 1,
                      'disagreements': 0,
                    },
                  ],
          }),
          200,
        );
      }),
    );
    await tester.pumpWidget(MaterialApp(home: MenuQueue(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cafe · Soup'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.text('승인'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ok');
    await tester.tap(find.text('결정 저장'));
    await tester.pumpAndSettle();
    expect(decided, isTrue);
    expect(find.text('Cafe · Soup'), findsNothing);
  });
}
