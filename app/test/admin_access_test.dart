import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/admin_tools.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/location_review.dart';
import 'package:food_diary/menu_queue.dart';
import 'package:food_diary/store_management.dart';
import 'package:food_diary/store_requests.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('auditor sees history but no moderation or revisit controls', (
    tester,
  ) async {
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((_) async => throw StateError('unexpected request')),
    );
    for (final role in ['auditor', 'moderator']) {
      await tester.pumpWidget(
        MaterialApp(
          home: AdminTools(api: api, role: role),
        ),
      );
      await tester.pumpAndSettle();
      final canAct = role == 'moderator';
      expect(find.text(canAct ? '신고 검토' : '신고 감사'), findsOneWidget);
      expect(find.text(canAct ? '식당 정보 관리' : '식당 변경 이력'), findsOneWidget);
      for (final text in ['메뉴 제안 검토', '재방문 심사']) {
        expect(find.text(text), canAct ? findsOneWidget : findsNothing);
      }
    }
  });

  for (final route in ['menus', 'revisits', 'store-submissions', 'stores']) {
    testWidgets('$route clears the last staff response on access loss', (
      tester,
    ) async {
      var status = 200;
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((r) async {
          expect(r.url.path, '/v1/admin/$route');
          if (status != 200)
            return http.Response('{"message":"denied"}', status);
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'c',
                  'storeName': 'Confidential',
                  'name': 'Confidential',
                  'address': 'street',
                  'status': 'pending',
                  'boardIds': [],
                  'action': 'close',
                  'reviewer': 'staff',
                  'decidedAt': '2026-12-10T00:00:00Z',
                  'reason': 'reason',
                },
              ],
            }),
            200,
          );
        }),
      );
      final screen = switch (route) {
        'menus' => MenuQueue(api: api),
        'revisits' => RevisitQueue(api: api),
        'store-submissions' => StoreRequests(api: api, admin: true),
        _ => StoreManagement(api: api, canAct: false),
      };
      await tester.binding.setSurfaceSize(const Size(360, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: screen));
      await tester.pumpAndSettle();
      final refresh = route == 'stores'
          ? find.text('검색')
          : find.byIcon(Icons.refresh);
      final visible = find.textContaining('Confidential');
      for (final failure in [403, 401]) {
        expect(visible, findsOneWidget);
        status = failure;
        await tester.tap(refresh);
        await tester.pumpAndSettle();
        expect(find.text('denied'), findsOneWidget);
        expect(visible, findsNothing);
        status = 200;
        await tester.tap(refresh);
        await tester.pumpAndSettle();
      }
      expect(visible, findsOneWidget);
    });
  }
}
