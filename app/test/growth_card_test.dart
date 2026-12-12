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
            'heldXp': calls == 2 ? 50 : 0,
            'contributionXp': 20,
            'xp': calls == 2 ? 80 : 1000000,
            'level': calls == 2 ? 2 : 100,
            'nextLevelXp': calls == 2 ? 204 : null,
            'todaySlotsUsed': 5,
            'specialties': [
              {'name': '냉면', 'current': 2, 'target': 3, 'version': 1},
              {'name': '김밥', 'current': 4, 'target': 3, 'version': 1},
            ],
            'missions': [
              {'name': 'Daily', 'current': 1, 'target': 1, 'rewardXp': 10},
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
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
    expect(find.textContaining('검토 중인 50 XP'), findsOneWidget);
    expect(find.textContaining('정보 기여 20 XP'), findsOneWidget);
    expect(find.textContaining('5/5회'), findsOneWidget);
    await tester.tap(find.text('기록 미션 1/1'));
    await tester.pumpAndSettle();
    expect(find.text('1/1 · +10 XP'), findsOneWidget);
    await tester.tap(find.byTooltip('성장 기록 새로고침'));
    await tester.pumpAndSettle();
    expect(find.text('최고 레벨 달성'), findsOneWidget);
    expect(calls, 3);
    await tester.tap(find.text('전문 칭호 도전'));
    await tester.pumpAndSettle();
    expect(find.text('냉면 전문가'), findsOneWidget);
    expect(find.text('인증 식당 2곳 · 목표 3곳'), findsOneWidget);
    expect(find.byIcon(Icons.emoji_events_outlined), findsOneWidget);
  });
}
