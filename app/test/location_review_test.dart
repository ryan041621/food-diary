import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/location_review.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('location requires valid coordinates and handles stale version', (
    t,
  ) async {
    t.view.physicalSize = const Size(800, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final writes = <Json>[];
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((r) async {
        expect(r.url.path, '/v1/admin/store-locations/a');
        if (r.method == 'PUT') {
          writes.add(jsonDecode(r.body) as Json);
          return http.Response(
            '{"message":"stale","code":"REVIEW_CHANGED"}',
            409,
          );
        }
        return http.Response(
          '{"province":"P","district":"D","town":"T","latitude":37,"longitude":127,"version":4}',
          200,
        );
      }),
    );
    await t.pumpWidget(
      MaterialApp(
        home: StoreLocation(
          api: api,
          store: const {'id': 'a', 'name': 'Cafe', 'address': 'Here'},
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'checked');
    for (final value in ['NaN', '37.5']) {
      await t.enterText(find.byType(TextField).at(3), value);
      await t.tap(find.text('위치 검토 완료'));
      await t.pumpAndSettle();
      if (value == 'NaN')
        expect(find.text('지역과 좌표, 확인 근거를 모두 확인해 주세요.'), findsOneWidget);
    }
    expect(writes, isEmpty);
    await t.tap(find.text('확정'));
    await t.pumpAndSettle();
    expect(writes.single['version'], 4);
    expect(writes.single['latitude'], 37.5);
    expect(find.text('다시 불러오기'), findsOneWidget);
  });
  testWidgets(
    'revisit allows approval only for eligible evidence with a reason',
    (t) async {
      final writes = <Json>[];
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((r) async {
          if (r.method == 'PUT') {
            expect(r.url.path, '/v1/admin/revisits/b');
            writes.add(jsonDecode(r.body) as Json);
            return http.Response('{}', 200);
          }
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'visitId': 'a',
                  'eligible': false,
                  'storeName': 'X',
                  'address': 'A',
                },
                if (writes.isEmpty)
                  {
                    'visitId': 'b',
                    'eligible': true,
                    'storeName': 'Y',
                    'address': 'B',
                    'minutesApart': 65,
                  },
              ],
            }),
            200,
          );
        }),
      );
      await t.pumpWidget(MaterialApp(home: RevisitQueue(api: api)));
      await t.pumpAndSettle();
      expect(find.text('일반 기록 유지'), findsNWidgets(2));
      await t.tap(find.text('재방문 인정'));
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, '심사 확정'))
            .onPressed,
        isNull,
      );
      await t.enterText(find.byType(TextField), ' checked ');
      await t.pumpAndSettle();
      await t.tap(find.text('심사 확정'));
      await t.pumpAndSettle();
      expect(writes.single, {'reason': 'checked', 'approve': true});
      expect(find.text('재방문 인정'), findsNothing);
    },
  );
}
