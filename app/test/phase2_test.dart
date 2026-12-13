import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_hub.dart';
import 'package:food_diary/visit_editor.dart';
import 'package:food_diary/visit_filters.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const id = '11111111-1111-4111-8111-111111111111';
  test('day and price boundaries include zero but skip missing amounts', () {
    const filters = VisitFilters(start: 2, end: 4, minimum: 0, maximum: 1000);
    bool includes(int d, int? paid) =>
        filters.includes({'recordedDate': '2026-01-0$d', 'paidKrw': paid});
    expect(includes(1, 1), false);
    expect(includes(2, 0), true);
    expect(includes(4, 1000), true);
    expect(includes(3, null), false);
    expect(includes(3, 1001), false);
  });
  test(
    'imports favorites after SQL and does not resurrect a remote deletion',
    () async {
      final saved = SavedStores('migrate')..toggle(id);
      bool pending = true;
      int writes = 0;
      final api = DiaryApi(
        Uri.parse('https://app.example'),
        MockClient((r) async {
          if (pending) return http.Response('{"code":"SYNC_PENDING"}', 503);
          if (r.method == 'PUT') {
            writes++;
            expect(jsonDecode(r.body), {'storeId': id, 'saved': true});
            return http.Response(
              jsonEncode({
                'ids': [id],
              }),
              200,
            );
          }
          return http.Response('{"ids":[]}', 200);
        }),
      );
      await saved.sync(api);
      expect(saved.read(), {id});
      pending = false;
      await saved.sync(api);
      expect(saved.read(), {id});
      expect(saved.legacy(), isEmpty);
      await saved.sync(api);
      expect(saved.read(), isEmpty);
      expect(writes, 1);
    },
  );
  for (final remove in [false, true]) {
    testWidgets('visit edit confirmation remove=$remove', (t) async {
      final requests = <http.Request>[];
      final api = DiaryApi(
        Uri.parse('https://app.example'),
        MockClient((r) async {
          requests.add(r);
          return http.Response('{}', 200);
        }),
      );
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => Navigator.push(
                ctx,
                MaterialPageRoute<bool>(
                  builder: (_) => VisitEditor(
                    api: api,
                    visit: {
                      'id': 'v',
                      'storeId': id,
                      'storeName': 'Cafe',
                      'canMove': true,
                      'recordedDate': '2026-01-01',
                      'expenseVersion': 3,
                    },
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        await t.ensureVisible(find.text(label));
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      await tap('open');
      if (remove) {
        await tap('방문 삭제');
        await tap('취소');
        expect(requests, isEmpty);
        await tap('방문 삭제');
        await tap('삭제');
      } else {
        await t.enterText(find.byType(TextField).last, 'only me');
        await tap('방문 정보 저장');
      }
      expect(requests.single.method, remove ? 'DELETE' : 'PUT');
      expect(jsonDecode(requests.single.body), {
        'version': 3,
        if (!remove) ...{
          'recordedDate': '2026-01-01',
          'storeId': id,
          'privateNote': 'only me',
        },
      });
    });
  }
}
