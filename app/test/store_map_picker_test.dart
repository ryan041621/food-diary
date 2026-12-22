import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/location_review.dart';
import 'package:food_diary/naver_map.dart';
import 'package:food_diary/store_map_picker.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('only exact, in-range pin messages are accepted', () {
    expect(parsePickedLocation('food-location:37.123456,127.123456'), (
      lat: 37.123456,
      lon: 127.123456,
    ));
    for (final msg in [
      'food-pin:1',
      'food-location:clear',
      'food-location:NaN,127.123456',
      'food-location:37.123456,133.000000',
      'food-location:37.123456,127.123456x',
      'food-location:40.123456,127.123456',
    ]) {
      expect(parsePickedLocation(msg), isNull);
    }
    expect(regionCenter('서울특별시 금천구'), regionCenter('서울 종로구'));
    expect(regionCenter('unknown'), isNull);
  });

  testWidgets(
    'small screen: choose, move, cancel, apply, retain manual confirmation',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final requests = <String>[];
      final api = DiaryApi(
        Uri.parse('https://example.org'),
        MockClient((r) async {
          requests.add(r.method);
          return http.Response(
            '{"latitude":37,"longitude":127,"version":2}',
            200,
          );
        }),
      );
      late ValueChanged<MapPoint?> choose;
      await t.pumpWidget(
        MaterialApp(
          home: StoreLocation(
            api: api,
            store: const {'id': 'a', 'name': 'Cafe', 'address': '서울 예시로'},
            locate: () async => throw StateError('unexpected GPS'),
            mapBuilder: (center, change) {
              expect(center, regionCenter('서울'));
              choose = change;
              return const SizedBox(height: 300);
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String text) async {
        await t.ensureVisible(find.text(text));
        await t.pumpAndSettle();
        await t.tap(find.text(text));
        await t.pumpAndSettle();
      }

      String value(String label) => t
          .widget<TextField>(find.widgetWithText(TextField, label))
          .controller!
          .text;
      await tap('지도에서 위치 선택');
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, '이 위치 사용'))
            .onPressed,
        isNull,
      );
      choose((lat: 37.11, lon: 127.1));
      await t.pumpAndSettle();
      await tap('취소');
      expect(value('위도'), '37');
      await tap('지도에서 위치 선택');
      choose((lat: 37.11, lon: 127.1));
      choose((lat: 37.22, lon: 127.2));
      await t.pumpAndSettle();
      await tap('이 위치 사용');
      expect(find.textContaining('아직 저장되지'), findsOneWidget);
      await t.ensureVisible(find.text('위도'));
      await t.pumpAndSettle();
      expect(value('위도'), '37.220000');
      expect(value('경도'), '127.200000');
      expect(value('위치 확인 근거'), isEmpty);
      expect(requests, ['GET']);
    },
  );
}
