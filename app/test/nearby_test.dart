import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/nearby.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('location stays local and radius, pages and selection agree', (
    tester,
  ) async {
    var calls = 0, locations = 0;
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((request) async {
        expect(
          request.url.toString(),
          'https://worker.example/v1/search/map-stores',
        );
        calls++;
        return http.Response(
          jsonEncode({
            'stores': [
              for (final i in [60, 40, 20, 9, 8, 7, 6, 5, 4, 1])
                {
                  'id': '$i',
                  'name': 'Cafe $i',
                  'address': 'Street',
                  'lat': 37 + i / 1000,
                  'lon': 127,
                },
            ],
            'truncated': true,
          }),
          200,
        );
      }),
    );
    Json? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selected = await Navigator.push<Json>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => Nearby(
                      api: api,
                      locate: () async {
                        locations++;
                        return (
                          latitude: 37.0,
                          longitude: 127.0,
                          accuracy: 1.0,
                        );
                      },
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String s) async {
      await tester.ensureVisible(find.text(s));
      await tester.tap(find.text(s));
      await tester.pumpAndSettle();
    }

    await tap('open');
    expect(locations, 0);
    await tap('현재 위치로 찾기');
    expect(find.textContaining('1,000곳'), findsOneWidget);
    expect(find.textContaining('반경 안 6곳'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Cafe 1')).dy,
      lessThan(tester.getTopLeft(find.text('Cafe 4')).dy),
    );
    await tester.ensureVisible(find.byTooltip('다음 식당'));
    await tester.tap(find.byTooltip('다음 식당'));
    await tester.pumpAndSettle();
    expect(find.text('Cafe 8'), findsOneWidget);
    await tap('5km');
    expect(find.textContaining('반경 안 9곳'), findsOneWidget);
    await tap('3km');
    expect(find.textContaining('반경 안 8곳'), findsOneWidget);
    await tap('500m');
    expect(find.textContaining('반경 안 2곳'), findsOneWidget);
    expect(calls, 1);
    expect(locations, 1);
    await tap('Cafe 1');
    expect(selected, {'id': '1', 'name': 'Cafe 1', 'address': 'Street'});
  });
  testWidgets(
    'denial skips lookup, retry handles pending SQL and empty results',
    (tester) async {
      var calls = 0, locations = 0;
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((_) async {
          calls++;
          return http.Response(
            '{"stores":[],"truncated":false}',
            calls == 1 ? 503 : 200,
          );
        }),
      )..naverEnabled = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Nearby(
            api: api,
            locate: () async => ++locations == 1
                ? null
                : (latitude: 37.0, longitude: 127.0, accuracy: 1.0),
          ),
        ),
      );
      for (final text in ['권한', '불러오지', '확인된 식당이 없어요']) {
        await tester.tap(find.text('현재 위치로 찾기'));
        await tester.pumpAndSettle();
        expect(find.textContaining(text), findsOneWidget);
        expect(find.text('네이버 지역 검색'), findsOneWidget);
        expect(calls, locations - 1);
      }
    },
  );
}
