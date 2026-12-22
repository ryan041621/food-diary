import 'dart:convert';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/date_label.dart';
import 'package:food_diary/activity_page.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_style.dart';
import 'package:food_diary/activity_data.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final today = koreanDate(DateTime.now()), month = today.substring(0, 7);
  final visits = [
    for (final n in [1, 2])
      {
        'id': 'v$n',
        'storeName': 'Shop$n',
        'storeId': 's$n',
        'recordedDate': today,
        'paidKrw': n == 1 ? 1000 : null,
        'reviews': <Json>[
          if (n == 1) {'menuName': '차', 'stars': 4},
        ],
      },
  ];
  Widget build(MockClient client, {int tab = 0, bool reviewsEnabled = false}) =>
      MaterialApp(
        theme: diaryTheme(),
        home: ActivityPage(
          api: DiaryApi(Uri.parse('https://worker.example'), client)
            ..reviewsEnabled = reviewsEnabled,
          profile: {
            'nickname': '봄',
            'favoriteFood': '차',
            'activityRegion': '서울',
          },
          history: [
            {'month': month, 'visitCount': 2, 'paidKrw': 1000, 'withAmount': 1},
          ],
          saved: {'s1'},
          initialTab: tab,
        ),
      );
  Future<void> tap(WidgetTester t, String text) async {
    final f = find.text(text).last;
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  // Without the bundled fallback the web shows boxes until a font download.
  void hangul(WidgetTester t, List<String> texts) {
    for (final text in texts) {
      final line = t.widget<RichText>(
        find.descendant(
          of: find.textContaining(text),
          matching: find.byType(RichText),
        ).first,
      );
      expect(line.text.style?.fontFamilyFallback, contains('DiaryHangul'));
      expect(line.text.style?.color, Colors.white);
    }
  }

  for (final width in [320.0, 520.0]) {
    testWidgets(
      'activity from summary through streaks, analysis and selected export $width',
      (t) async {
        t.view.physicalSize = Size(width, 780);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        int requests = 0;
        await t.pumpWidget(
          build(
            MockClient((r) async {
              requests++;
              expect(r.url.queryParameters['month'], month);
              return http.Response.bytes(
                utf8.encode(jsonEncode({'items': visits})),
                200,
              );
            }),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('봄님의 기록'), findsOneWidget);
        hangul(t, ['봄님의 기록', '관심 음식 ·']);
        expect(find.text('금액과 리뷰 모두 기록 1건 / 2건'), findsOneWidget);
        await tap(t, '보완할 기록 1건 보기');
        expect(find.text('Shop2'), findsOneWidget);
        expect(find.text('Shop1'), findsNothing);
        await t.pageBack();
        await t.pumpAndSettle();
        await t.tap(find.text('연속 기록').first);
        await t.pumpAndSettle();
        expect(find.text('기간 끝 기준 1일 연속 · 최장 1일'), findsOneWidget);
        hangul(t, ['기간 끝 기준', '달성 ']);
        await tap(t, '전액 입력');
        expect(find.text('기간 끝 기준 0일 연속 · 최장 0일'), findsOneWidget);
        await tap(t, '3일');
        expect(find.textContaining('목표까지 3일'), findsOneWidget);
        await t.tap(find.text('분석'));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField), '지출이 큰 날');
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('분석 고정'));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('검색 지우기'));
        await t.pumpAndSettle();
        expect(find.text('고정한 분석'), findsOneWidget);
        await tap(t, '지출이 큰 날');
        await tap(t, dayLabel(today));
        expect(find.text('Shop1'), findsOneWidget);
        await t.tap(find.byType(Checkbox).first);
        await t.pumpAndSettle();
        await tap(t, 'CSV 저장');
        expect(find.textContaining('· 방문 1건'), findsOneWidget);
        await tap(t, '취소');
        await t.enterText(find.byType(TextField), '차');
        await t.pumpAndSettle();
        expect(find.text('Shop2'), findsNothing);
        expect(find.text('Shop1'), findsOneWidget);
        expect(requests, 1);
      },
    );
  }
  testWidgets(
    'QA-102 profile separates missing fields and counts zero as paid',
    (t) async {
      final rows = [
        ...visits,
        {...visits.first, 'id': 'v3', 'storeName': 'Shop3', 'paidKrw': null},
        {...visits.last, 'id': 'v4', 'storeName': 'Shop4', 'paidKrw': 0},
        {...visits.first, 'id': 'v5', 'storeName': 'Shop5', 'paidKrw': 0},
      ];
      await t.pumpWidget(
        build(
          MockClient(
            (r) async => http.Response.bytes(
              utf8.encode(jsonEncode({'items': rows})),
              200,
            ),
          ),
          reviewsEnabled: true,
        ),
      );
      await t.pumpAndSettle();
      for (final entry in {
        '금액 미입력': {2, 3},
        '리뷰 미작성': {2, 4},
        '기록 완료': {1, 5},
      }.entries) {
        await tap(t, '${entry.key} 2건');
        for (var n = 1; n <= rows.length; n++) {
          expect(
            find.text('Shop$n'),
            entry.value.contains(n) ? findsOneWidget : findsNothing,
            reason: entry.key,
          );
        }
        await t.pageBack();
        await t.pumpAndSettle();
      }
    },
  );

  testWidgets('90-day CSV includes only checked visits across months', (
    t,
  ) async {
    final earlier = iso(utcDay(today).subtract(const Duration(days: 40)));
    await t.pumpWidget(
      build(
        MockClient((r) async {
          final m = r.url.queryParameters['month'];
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'items': [
                  if (m == month) ...visits,
                  if (m == earlier.substring(0, 7))
                    {
                      ...visits.first,
                      'id': 'v3',
                      'recordedDate': earlier,
                      'storeName': 'Shop3',
                      'paidKrw': 3000,
                    },
                ],
              }),
            ),
            200,
          );
        }),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, '90일');
    await tap(t, '방문 3건 찾기 · CSV');
    await t.enterText(find.byType(TextField), 'Shop');
    await t.pumpAndSettle();
    expect(find.byType(Checkbox), findsNWidgets(3));
    for (final index in [0, 2]) {
      final box = find.byType(Checkbox).at(index);
      await t.ensureVisible(box);
      await t.pumpAndSettle();
      await t.tap(box);
      await t.pumpAndSettle();
    }
    expect(find.text('선택 2건 · 4,000원'), findsOneWidget);
    await tap(t, 'CSV 저장');
    expect(find.textContaining('· 방문 2건'), findsOneWidget);
    await tap(t, '취소');
  });

  testWidgets('tool entry makes no calendar calls and resets old answers', (
    t,
  ) async {
    int calls = 0;
    await t.pumpWidget(
      build(
        MockClient((_) async {
          calls++;
          return http.Response('{}', 500);
        }),
        tab: 3,
      ),
    );
    await t.pumpAndSettle();
    await tap(t, '더치페이');
    await t.enterText(find.byType(TextField).first, '10001');
    await t.enterText(find.byType(TextField).last, '2');
    await tap(t, '계산하기');
    expect(find.text('1명은 5,001원, 1명은 5,000원'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, '0');
    await tap(t, '계산하기');
    expect(find.textContaining('확인해 주세요'), findsOneWidget);
    expect(calls, 0);
  });
  testWidgets(
    'range failure retries missing month, cancelled response never replaces newer range',
    (t) async {
      final slow = Completer<http.Response>();
      var attempts = 0;
      final calls = <String>[];
      await t.pumpWidget(
        build(
          MockClient((r) async {
            final m = r.url.queryParameters['month']!;
            calls.add(m);
            if (m != month && attempts++ == 0) return http.Response('{}', 503);
            if (m != month && attempts == 2) return slow.future;
            return http.Response.bytes(
              utf8.encode(jsonEncode({'items': m == month ? visits : []})),
              200,
            );
          }),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, '90일');
      expect(find.text('재시도'), findsOneWidget);
      await t.tap(find.text('재시도'));
      await t.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await tap(t, '이번 달');
      slow.complete(http.Response(jsonEncode({'items': []}), 200));
      await t.pumpAndSettle();
      expect(find.text('봄님의 기록'), findsOneWidget);
      expect(calls.length, 3);
      await tap(t, '90일');
      expect(find.text('봄님의 기록'), findsOneWidget);
      expect(calls.where((m) => m == month).length, 1);
      expect(
        find.text(
          friendlyDates(
            '${iso(utcDay(today).subtract(const Duration(days: 89)))} ~ $today',
          ),
        ),
        findsOneWidget,
      );
    },
  );
}
