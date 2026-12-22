import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_style.dart';
import 'package:food_diary/hosted_visits.dart';
import 'package:food_diary/visit_calendar.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(1024, 720),
  ]) {
    testWidgets('login works and errors are readable at $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((r) async => http.Response('{}', 503)),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: diaryTheme(),
          home: HostedVisits(api: api),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(MealArt), findsOneWidget);
      expect(
        find.text('나의 다이어리 열기'),
        size.width >= 760 ? findsOneWidget : findsNothing,
      );
      await t.ensureVisible(find.text('로그인'));
      await t.tap(find.text('로그인'));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(2));
    });
  }
  testWidgets(
    'small phone calendar displays the selected date and missing amount',
    (t) async {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient(
          (r) async => http.Response(
            '{"items":[{"id":"v","storeName":"Cafe","recordedDate":"2026-12-03","reviews":[]}]}',
            200,
          ),
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: diaryTheme(),
          home: VisitCalendar(api: api, initialMonth: '2026-12'),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('12월 3일 (목) · 방문 1건'), findsOneWidget);
      await t.tap(find.text('목록 검색'));
      await t.pumpAndSettle();
      expect(find.text('12월 3일 (목) · Cafe'), findsOneWidget);
    },
  );
}
