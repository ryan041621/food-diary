import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/growth_card.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('progress retries, missions and max level', (tester) async {
    var calls = 0;
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((request) async {
        expect(request.url.path, '/v1/me/progress');
        calls++;
        if (calls == 1) return http.Response('{}', 503);
        return http.Response(
          jsonEncode({
            'xp': calls == 2 ? 80 : 1000000,
            'level': calls == 2 ? 2 : 100,
            'nextLevelXp': calls == 2 ? 204 : null,
            'todaySlotsUsed': 5,
            'missions': [
              {'name': 'Daily', 'current': 1, 'target': 1, 'rewardXp': 10},
            ],
          }),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [GrowthCard(api: api)]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('성장 기록 다시 불러오기'));
    await tester.pumpAndSettle();
    expect(find.text('다음 레벨까지 124 XP'), findsOneWidget);
    expect(find.textContaining('5/5회'), findsOneWidget);
    await tester.tap(find.text('기록 미션 1/1'));
    await tester.pumpAndSettle();
    expect(find.text('1/1 · +10 XP'), findsOneWidget);
    await tester.tap(find.byTooltip('성장 기록 새로고침'));
    await tester.pumpAndSettle();
    expect(find.text('최고 레벨 달성'), findsOneWidget);
    expect(calls, 3);
  });
}
