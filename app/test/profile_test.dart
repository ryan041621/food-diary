import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/hosted_visits.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'first login requires nickname, retries and allows editing optional fields',
    (tester) async {
      final writes = <Json>[];
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((r) async {
          switch (r.url.path) {
            case '/visit-check/config':
              return http.Response(
                '{"project":"https://project.supabase.co","key":"sb_publishable_test"}',
                200,
              );
            case '/auth/v1/token':
              return http.Response('{"access_token":"test-token"}', 200);
            case '/auth/v1/user':
              // Email sign-up already recorded consent, so it is not asked again.
              expect(r.method, 'GET');
              return http.Response(
                '{"user_metadata":{"ageOver14":true,"termsVersion":"2026-12-22","privacyVersion":"2026-12-22"}}',
                200,
              );
            case '/v1/me':
              expect(r.headers['Authorization'], 'Bearer test-token');
              if (r.method == 'GET')
                return http.Response('{"code":"PROFILE_REQUIRED"}', 404);
              expect(r.method, 'PUT');
              final data = jsonDecode(utf8.decode(r.bodyBytes)) as Json;
              writes.add(data);
              if (writes.length == 1) return http.Response('{}', 503);
              return http.Response.bytes(
                utf8.encode(jsonEncode({'id': 'm', ...data})),
                200,
              );
            case '/v1/visits':
              expect(writes.length, 2);
              return http.Response('{"items":[]}', 200);
            case '/v1/me/progress':
              return http.Response(
                '{"xp":50,"level":1,"todaySlotsUsed":1,"nextLevelXp":51,"title":"Writer","badges":["First"],"missions":[]}',
                200,
              );
            default:
              throw StateError('unexpected request');
          }
        }),
      );
      await tester.pumpWidget(MaterialApp(home: HostedVisits(api: api)));
      Future<void> tap(String text) async {
        await tester.ensureVisible(find.text(text));
        await tester.pumpAndSettle();
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      await tap('로그인');
      expect(find.text('등록된 식당 검색'), findsNothing);
      expect(find.byType(CheckboxListTile), findsNothing);
      await tap('프로필 저장');
      expect(writes, isEmpty);
      expect(find.text('닉네임을 입력해 주세요.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, ' 여행자 ');
      await tap('프로필 저장');
      expect(find.text(' 여행자 '), findsOneWidget);
      await tap('프로필 저장');
      expect(writes.first, writes.last);
      expect(find.text('여행자님'), findsOneWidget);
      await tester.tap(find.textContaining('Lv.'));
      await tester.pumpAndSettle();
      expect(find.text('칭호 · Writer'), findsOneWidget);
      expect(find.text('First'), findsOneWidget);
      await tester.tap(find.byTooltip('홈 바로가기'));
      await tester.pumpAndSettle();
      await tap('프로필 수정');
      await tester.enterText(find.byType(TextField).at(1), '냉면');
      await tester.enterText(find.byType(TextField).at(2), '서울');
      await tap('프로필 저장');
      expect(writes.last, {
        'nickname': '여행자',
        'favoriteFood': '냉면',
        'activityRegion': '서울',
      });
      await tester.tap(find.byTooltip('홈 바로가기'));
      await tester.pumpAndSettle();
      await tap('프로필 수정');
      expect(find.text('냉면'), findsOneWidget);
      await tap('취소');
      expect(find.text('여행자님'), findsOneWidget);
    },
  );
}
