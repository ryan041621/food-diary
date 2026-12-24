import 'package:food_diary/diary_navigation.dart';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_style.dart';
import 'package:food_diary/hosted_visits.dart';
import 'package:food_diary/visit_reviews.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('one back from a recent visit review restores the home list', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(390, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    const id = '11111111-1111-4111-8111-111111111111';
    const visit = {
      'id': id,
      'storeId': 's',
      'storeName': '김치집',
      'recordedDate': '2026-12-13',
      'paidKrw': 8000,
    };
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((r) async {
        final result = switch (r.url.path) {
          '/visit-check/config' => {
            'project': 'https://example.supabase.co',
            'key': 'sb_publishable_test',
            'reviewsEnabled': true,
            'naverEnabled': true,
          },
          '/auth/v1/token' => {'access_token': 'fixture'},
          '/v1/me' => {'id': 'm', 'nickname': '봄'},
          '/v1/me/progress' => {
            'xp': 40,
            'level': 1,
            'todaySlotsUsed': 1,
            'nextLevelXp': 51,
            'missions': [],
          },
          '/v1/visits' => {
            'items': [visit],
          },
          '/v1/visits/$id' => visit,
          '/v1/visits/$id/reviews' => {'items': []},
          '/v1/stores/s/menus' => {
            'submitted': [],
            'menus': [
              {'id': 'a', 'name': '된장찌개'},
            ],
          },
          _ => {'items': []},
        };
        return http.Response.bytes(utf8.encode(jsonEncode(result)), 200);
      }),
    );
    await t.pumpWidget(
      MaterialApp(
        theme: diaryTheme(),
        home: HostedVisits(api: api),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(DiaryNavigation), findsNothing);
    await t.ensureVisible(find.text('로그인'));
    await t.pumpAndSettle();
    await t.tap(find.text('로그인'));
    await t.pumpAndSettle();
    final tile = find.text('김치집 · 12월 13일 (일)');
    await t.scrollUntilVisible(
      tile,
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    await Scrollable.ensureVisible(t.element(tile), alignment: .55);
    await t.pumpAndSettle();
    final y = t.getCenter(tile).dy;
    for (final system in [true, false]) {
      await t.tap(tile);
      await t.pumpAndSettle();
      expect(find.text('결제액 · 8,000원'), findsOneWidget);
      await t.tap(find.text('메뉴 리뷰'));
      await t.pumpAndSettle();
      expect(find.byType(VisitReviews), findsOneWidget);
      expect(find.text('된장찌개'), findsOneWidget);
      if (system) {
        await t.binding.handlePopRoute();
      } else {
        await t.pageBack();
      }
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(tile.hitTestable(), findsOneWidget);
      expect(t.getCenter(tile).dy, closeTo(y, 1));
    }

    await t.tap(tile);
    await t.pumpAndSettle();
    await t.tap(find.text('메뉴 리뷰'));
    await t.pumpAndSettle();
    await t.tap(find.text('된장찌개'));
    await t.pumpAndSettle();
    await t.tap(find.text('즐겨찾기'));
    await t.pumpAndSettle();
    expect(find.text('작성 취소 후 이동'), findsOneWidget);
    await t.pumpAndSettle();
    await t.tap(find.text('계속 작성'));
    await t.pumpAndSettle();
    expect(
      t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '된장찌개')).selected,
      isTrue,
    );
    await t.ensureVisible(find.text('찾는 메뉴가 없어요'));
    await t.pumpAndSettle();
    await t.tap(find.text('찾는 메뉴가 없어요'));
    await t.pumpAndSettle();
    expect(find.text('김치집 메뉴'), findsOneWidget);
    await t.tap(find.text('홈'));
    await t.pumpAndSettle();
    await t.tap(find.text('계속 작성'));
    await t.pumpAndSettle();
    expect(find.text('김치집 메뉴'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('홈으로'));
    await t.pumpAndSettle();
    await t.tap(find.text('작성 취소 후 홈으로'));
    await t.pumpAndSettle();
    expect(find.byType(VisitReviews), findsNothing);
    await t.binding.setSurfaceSize(const Size(320, 568));
    await t.pumpAndSettle();
    Future<void> tab(String label) async {
      await t.tap(
        find.descendant(
          of: find.byType(DiaryNavigation),
          matching: find.text(label),
        ),
      );
      await t.pumpAndSettle();
      expect(
        t.widget<DiaryNavigation>(find.byType(DiaryNavigation)).current?.label,
        label,
      );
    }

    Future<void> openSearch() async {
      await t.tap(find.text('기록하기'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('내 주변 식당 찾기'));
      await t.pumpAndSettle();
      await t.tap(find.text('내 주변 식당 찾기'));
      await t.pumpAndSettle();
      expect(find.byType(DiaryNavigation), findsOneWidget);
      await t.enterText(find.byType(TextField), '독산동 맛집');
      await t.ensureVisible(find.text('네이버 지역 검색'));
      await t.pumpAndSettle();
      await t.tap(find.text('네이버 지역 검색'));
      await t.pumpAndSettle();
      expect(find.textContaining('독산동 맛집'), findsOneWidget);
      for (final label in ['홈', '방문 달력', '기록하기', '즐겨찾기', '나의 식생활']) {
        expect(find.text(label).hitTestable(), findsOneWidget);
      }
    }

    await openSearch();
    await tab('즐겨찾기');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('푸드 다이어리'), findsOneWidget);
    await openSearch();
    await t.tap(find.text('기록하기'));
    await t.pumpAndSettle();
    expect(find.text('오늘 어디서 드셨어요?').hitTestable(), findsOneWidget);
    await tab('방문 달력');
    await tab('즐겨찾기');
    await tab('나의 식생활');
    await tab('홈');
    await t.tap(find.byTooltip('홈 바로가기'));
    await t.pumpAndSettle();
    await t.tap(find.text('내 활동'));
    await t.pumpAndSettle();
    expect(find.text('계산기').hitTestable(), findsOneWidget);
    expect(
      t.getCenter(find.text('계산기')).dy,
      lessThan(t.getCenter(find.text('기록하기')).dy),
    );
    await tab('홈');
    await tab('방문 달력');
    await tab('홈');
    await tab('즐겨찾기');
    await tab('방문 달력');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(
      t.widget<DiaryNavigation>(find.byType(DiaryNavigation)).current,
      DiarySection.home,
    );
  });
}
