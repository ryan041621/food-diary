import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/location_review.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'store position is opt-in, accurate, editable and never auto-saved',
    (t) async {
      int reads = 0;
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((req) async {
          expect(req.method, 'GET');
          return http.Response(
            '{"latitude":37,"longitude":127,"version":2}',
            200,
          );
        }),
      );
      await t.pumpWidget(
        MaterialApp(
          home: StoreLocation(
            api: api,
            store: const {'id': 'a', 'name': 'Cafe', 'address': 'Here'},
            locate: () async {
              reads++;
              if (reads == 1) return null;
              return (
                latitude: 37.55,
                longitude: 126.99,
                accuracy: reads == 2 ? 80.0 : 5.0,
              );
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(reads, 0);
      for (int i = 1; i <= 3; i++) {
        await t.tap(find.text('현재 위치로 좌표 채우기'));
        await t.pumpAndSettle();
        expect(reads, i);
        expect(
          t.widget<TextField>(find.byType(TextField).at(3)).controller!.text,
          i == 3 ? '37.550000' : '37',
        );
      }
      expect(find.textContaining('아직 저장되지'), findsOneWidget);
    },
  );
  testWidgets('location requires valid coordinates and handles stale version', (
    t,
  ) async {
    t.view.physicalSize = const Size(800, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final writes = <Json>[];
    bool denied = false;
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((r) async {
        expect(r.url.path, '/v1/admin/store-locations/a');
        if (denied) return http.Response('{"message":"denied"}', 403);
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
    expect(find.text('checked'), findsOneWidget);
    denied = true;
    await t.tap(find.text('다시 불러오기'));
    await t.pumpAndSettle();
    expect(find.text('denied'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('위치 검토 완료'), findsNothing);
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
  testWidgets('a member location candidate fills coordinates only on request', (
    t,
  ) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((req) async {
        expect(req.method, 'GET');
        return http.Response(
          jsonEncode({
            'version': 0,
            'candidate': {
              'latitude': 37.47612,
              'longitude': 126.89771,
              'fromPublic': true,
              'count': 2,
            },
          }),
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
    String value(String label) => t
        .widget<TextField>(find.widgetWithText(TextField, label))
        .controller!
        .text;
    expect(value('위도'), isEmpty);
    expect(find.textContaining('위치 후보 2건'), findsOneWidget);
    expect(find.textContaining('공공데이터 위치에서 시작'), findsOneWidget);
    await t.tap(find.text('후보 위치로 좌표 채우기'));
    await t.pumpAndSettle();
    expect(value('위도'), '37.476120');
    expect(value('경도'), '126.897710');
    expect(find.textContaining('아직 저장되지 않았어요'), findsOneWidget);
  });
}
