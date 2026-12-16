import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/naver_map.dart';
import 'package:food_diary/store_map_picker.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const address = '서울특별시 예시구 예시로141길 71 1층';
  const result = <String, dynamic>{
    'title': '<b>Test Cafe</b>',
    'roadAddress': '서울 예시구 예시로141길 71',
    'mapx': '1271000000',
    'mapy': '371000000',
  };
  test('match the building, not a prefix, other district or sub-number', () {
    expect(matchesStoreAddress(address, result), isTrue);
    for (final other in [
      '서울 예시구 예시로141길 710',
      '서울 예시구 예시로141길 71-1',
      '서울 다른구 예시로141길 71',
      '인천 예시구 예시로141길 71',
      '',
    ]) {
      expect(matchesStoreAddress(other, result), isFalse);
    }
  });

  for (final mode in ['matched', 'multiple', 'draft', 'limited', 'failed']) {
    testWidgets('location lookup $mode', (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final calls = <String>[];
      final api = DiaryApi(
        Uri.parse('https://example.org'),
        MockClient((r) async {
          expect(r.method, 'GET');
          expect(r.url.path, '/v1/search/naver');
          calls.add(r.url.queryParameters['q']!);
          if (mode == 'limited')
            return http.Response('{"code":"RATE_LIMITED"}', 429);
          if (mode == 'failed') return http.Response('{}', 503);
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'items': [
                  if (calls.length == 1) ...[
                    result,
                    if (mode == 'multiple')
                      {...result, 'title': 'Second', 'mapy': '372000000'},
                  ],
                ],
              }),
            ),
            200,
          );
        }),
      )..naverEnabled = true;
      MapPoint? center, applied;
      late ValueChanged<MapPoint?> select;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StoreMapButton(
              api: api,
              address: () => address,
              storeName: () => 'Test Cafe',
              autoSearch: mode != 'draft',
              onApply: (v) => applied = v,
              mapBuilder: (p, f) {
                center = p;
                select = f;
                return const SizedBox(height: 220);
              },
            ),
          ),
        ),
      );
      Future<void> tap(String text) async {
        await t.ensureVisible(find.text(text));
        await t.pumpAndSettle();
        await t.tap(find.text(text));
        await t.pumpAndSettle();
      }

      await tap('지도에서 위치 선택');
      if (mode == 'draft') {
        expect(calls, isEmpty);
        await t.tap(find.byTooltip('위치 검색'));
        await t.pumpAndSettle();
      }
      expect(calls, ['Test Cafe']);
      if (mode == 'multiple') {
        expect(center, isNull);
        await tap('Second');
        expect(center, (lat: 37.2, lon: 127.1));
      } else if (mode == 'limited' || mode == 'failed') {
        expect(
          find.textContaining(mode == 'limited' ? '한도' : '실패'),
          findsOneWidget,
        );
        expect(center, regionCenter(address));
      } else {
        expect(center, (lat: 37.1, lon: 127.1));
      }
      expect(applied, isNull);
      await t.ensureVisible(find.text('이 위치 사용'));
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, '이 위치 사용'))
            .onPressed,
        isNull,
      );
      select((lat: 37.121, lon: 127.122));
      await t.pumpAndSettle();
      if (mode == 'draft') {
        await t.ensureVisible(find.byType(TextField));
        await t.enterText(find.byType(TextField), 'Other');
        await t.testTextInput.receiveAction(TextInputAction.search);
        await t.pumpAndSettle();
        expect(calls, ['Test Cafe', 'Other']);
        expect(find.textContaining('검색 결과가 없어요'), findsOneWidget);
        expect(
          t
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, '이 위치 사용'),
              )
              .onPressed,
          isNull,
        );
        return;
      }
      await tap('이 위치 사용');
      expect(applied, (lat: 37.121, lon: 127.122));
      expect(calls, ['Test Cafe']);
    });
  }
}
