import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/visit_calendar.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('leap day, same day visits and empty month', (tester) async {
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((request) async {
        final month = request.url.queryParameters['month'];
        expect(request.url.path, '/v1/visits');
        return http.Response(
          jsonEncode({
            'items': month == '2024-02'
                ? [
                    {
                      'recordedDate': '2024-02-29',
                      'storeName': 'Cafe',
                      'paidKrw': 0,
                    },
                    {
                      'recordedDate': '2024-02-29',
                      'storeName': 'Bakery',
                      'paidKrw': null,
                    },
                    {
                      'recordedDate': '2024-02-01',
                      'storeName': 'Deli',
                      'paidKrw': 2500,
                    },
                  ]
                : [],
          }),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: VisitCalendar(api: api, initialMonth: '2024-02'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('29일 · 방문 2건'), findsOneWidget);
    expect(find.text('0원'), findsOneWidget);
    expect(find.text('결제액 미입력'), findsOneWidget);
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();
    expect(find.text('Deli'), findsOneWidget);
    expect(find.text('Cafe'), findsNothing);
    await tester.tap(find.text('이전 달'));
    await tester.pumpAndSettle();
    expect(find.text('2024-01'), findsOneWidget);
    expect(find.text('이 달에 저장한 방문이 없어요.'), findsOneWidget);
  });
}
