import 'package:food_diary/date_label.dart';
import 'package:food_diary/diary_hub.dart';
import 'package:food_diary/visit_draft.dart';
import 'package:food_diary/favorite_memory.dart';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/hosted_visits.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('login, save and read a hosted visit', (tester) async {
    const id = '11111111-1111-4111-8111-111111111111';
    final today = DateTime.parse(koreanDate(DateTime.now()));
    final previousMonth = DateTime(today.year, today.month - 1, 1).toIso8601String().substring(0, 10);
    var saved = false;
    final api = DiaryApi(Uri.parse('https://worker.example'), MockClient((r) async {
      switch (r.url.path) {
        case '/visit-check/config':
          return http.Response('{"project":"https://project.supabase.co","key":"sb_publishable_test","naverEnabled":true}', 200);
        case '/auth/v1/token':
          expect(r.url.host, 'project.supabase.co');
          expect(r.url.queryParameters['grant_type'], 'password');
          expect(jsonDecode(r.body)['email'], 'test@example.org');
          return http.Response('{"access_token":"test-token"}', 200);
        case '/v1/me':
          return http.Response('{"id":"$id","nickname":"Ryan"}',200);
        case '/v1/me/favorites':
          return http.Response('{"code":"SYNC_PENDING","message":"pending"}',503);
        case '/v1/me/progress':
          expect(r.headers['Authorization'], 'Bearer test-token');
          return http.Response('{"xp":50,"level":1,"todaySlotsUsed":1,"nextLevelXp":51,"missions":[]}', 200);
        case '/v1/stores/$id':
          return http.Response('{"store":{"id":"$id","name":"Meal Cafe","address":"New Seoul"}}',200);
        case '/v1/search/naver':
          expect(r.url.queryParameters['q'], 'meal');
          return http.Response('{}',503);
        case '/v1/search':
          expect(r.url.queryParameters['q'], 'meal');
          return http.Response('{"stores":[{"id":"$id","name":"Meal Cafe","address":"Seoul"}]}', 200);
        case '/v1/visits':
          expect(r.headers['Authorization'], 'Bearer test-token');
          if (r.url.queryParameters.containsKey('month')) {
            return http.Response(jsonEncode({'items':[{'id':id,'storeId':id,'storeName':'Meal Cafe','recordedDate':previousMonth}]}),200);
          }
          if (r.method == 'GET') {
            return http.Response(jsonEncode({'monthSummary':{'month':'2026-12','visitCount':7,'paidKrw':17000,'withAmount':5},'previousMonths': saved ? [
              {'month': previousMonth.substring(0, 7), 'paidKrw': 1000, 'visitCount': 1, 'withAmount': 1}
            ] : [], 'items': saved ? [
              {'id': id, 'storeName': 'Meal Cafe', 'recordedDate': previousMonth, 'paidKrw': 1000}
            ] : []}), 200);
          }
          expect(r.headers['Idempotency-Key'], isNotEmpty);
          expect(jsonDecode(r.body)['paidKrw'], 1000);
          expect(jsonDecode(r.body)['storeId'], id);
          expect(jsonDecode(r.body)['recordedDate'], previousMonth);
          saved = true;
          return http.Response('{"id":"$id"}', 201);
        case '/v1/visits/$id':
          expect(saved, isTrue);
          expect(r.headers['Authorization'], 'Bearer test-token');
          return http.Response('{"id":"$id","storeName":"Meal Cafe","paidKrw":1000,"recordedDate":"$previousMonth"}', 200);
        default:
          throw StateError('Unexpected path ${r.url.path}');
      }
    }));
    await tester.pumpWidget(MaterialApp(home: HostedVisits(api: api)));
    await tester.enterText(find.byType(TextField).at(0), 'test@example.org');
    await tester.enterText(find.byType(TextField).at(1), 'test-password');
    await tester.tap(find.byTooltip('비밀번호 보기'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField).at(1)).obscureText,isFalse);
    await tester.tap(find.text('이 기기에 이메일 기억하기'));
    await tester.pumpAndSettle();
    expect(readSaved('food-diary.login-email'),isNull);
    await tester.tap(find.text('로그인'));
    await tester.pumpAndSettle();
    expect(readSaved('food-diary.login-email'),'test@example.org');
    writeSaved('food-diary.login-email',null);
    expect(find.text('지출 17,000원 · 미입력 2건'),findsOneWidget);
    Future<void> quick(String label) async {
      await tester.tap(find.byTooltip('홈 바로가기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    await quick('홈 지출 가리기');
    expect(find.text('지출 가림'),findsOneWidget);
    expect(find.textContaining('17,000원'),findsNothing);
    await quick('홈 지출 보이기');
    await quick('성장 카드 접기');
    expect(find.text('다음 레벨까지 1 XP'),findsNothing);
    await quick('성장 카드 펼치기');
    await tester.tap(find.text('내 활동'));
    await tester.pumpAndSettle();
    expect(find.text('Ryan님의 기록'),findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('미입력 2건 바로 보기'));
    await tester.pumpAndSettle();
    expect(find.text('월별 방문 목록'),findsOneWidget);
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip,'결제액 미입력만')).selected,isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('다음 레벨까지 1 XP'), findsOneWidget);
    final nearby = find.text('내 주변 식당 찾기');
    await Scrollable.ensureVisible(tester.element(nearby), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(nearby);
    await tester.pumpAndSettle();
    expect(find.text('현재 위치로 찾기'), findsOneWidget);
    await tester.tap(find.text('등록 식당 검색으로 돌아가기'));
    await tester.pumpAndSettle();
    expect(nearby, findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'meal');
    expect(find.text('새 방문 저장'), findsNothing);
    await Scrollable.ensureVisible(tester.element(find.byTooltip('등록된 식당 검색')),alignment:0.5);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('등록된 식당 검색'));
    await tester.pumpAndSettle();
    final external = find.text('네이버 지역 검색에서 따로 보기');
    await Scrollable.ensureVisible(tester.element(external),alignment:0.5);
    await tester.pumpAndSettle();
    await tester.tap(external);
    await tester.pumpAndSettle();
    expect(find.textContaining('검색을 사용할 수 없어요'),findsOneWidget);
    expect(find.text('Meal Cafe'),findsNothing);
    await tester.tap(find.text('등록된 식당 목록으로 돌아가기'));
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(tester.element(find.text('Meal Cafe')),alignment:0.4);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Meal Cafe'));
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(tester.element(find.byTooltip('즐겨찾기 추가')),alignment:0.4);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('즐겨찾기 추가'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('즐겨찾기'));
    await tester.pumpAndSettle();
    expect(find.text('New Seoul'),findsOneWidget);
    await tester.tap(find.text('방문 기록'));
    await tester.pumpAndSettle();
    expect(find.text('Meal Cafe').hitTestable(),findsOneWidget);
    await Scrollable.ensureVisible(tester.element(find.textContaining('방문 날짜 ·')),alignment:0.35);
    await tester.pumpAndSettle();
    expect(find.text('New Seoul'),findsOneWidget);
    Future<void> resetAndRestore() async {
      await Scrollable.ensureVisible(tester.element(find.byTooltip('홈 바로가기')),alignment:0.35);
      await tester.pumpAndSettle();
      await quick('방문 입력 초기화');
      await tester.tap(find.text('입력 초기화'));
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(tester.element(find.text('초기화 되돌리기')),alignment:0.4);
      await tester.pumpAndSettle();
      await tester.tap(find.text('초기화 되돌리기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('복원'));
      await tester.pumpAndSettle();
    }
    Future<void> shortcut(String tooltip, String label) async {
      final menu = find.byTooltip(tooltip);
      await Scrollable.ensureVisible(tester.element(menu), alignment: 0.4);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    await shortcut('방문 날짜 빠른 선택', '어제');
    await shortcut('결제액 빠른 입력', '+5,000원');
    await shortcut('결제액 빠른 입력', '+1,000원');
    expect(find.text('저장할 금액 · 6,000원'), findsOneWidget);
    await shortcut('결제액 빠른 입력', '비우기');
    await shortcut('결제액 빠른 입력', '+10,000원');
    await shortcut('결제액 빠른 입력', '내 몫 계산');
    await tester.enterText(find.widgetWithText(TextField, '인원 수'), '3');
    await tester.pumpAndSettle();
    await tester.tap(find.text('3,334원 입력'));
    await tester.pumpAndSettle();
    await resetAndRestore();
    final yesterday = today.subtract(const Duration(days: 1)).toIso8601String().substring(0, 10);
    expect(find.text('방문 날짜 · ${dayLabel(yesterday)}'), findsOneWidget);
    expect(find.text('저장할 금액 · 3,334원'), findsOneWidget);
    expect(saved, isFalse);
    await shortcut('결제액 빠른 입력', '비우기');
    await shortcut('방문 날짜 빠른 선택', '오늘');
    await tester.tap(find.textContaining('방문 날짜 ·'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1').last);
    await tester.tap(find.text('선택'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '결제액 (원, 선택)'), '1,000');
    await tester.pumpAndSettle();
    expect(find.text('저장할 금액 · 1,000원'),findsOneWidget);
    await resetAndRestore();
    expect(find.text('방문 날짜 · ${dayLabel(previousMonth)}'),findsOneWidget);
    await Scrollable.ensureVisible(tester.element(find.text('새 방문 저장')),alignment:0.4);
    await tester.pumpAndSettle();
    await tester.tap(find.text('새 방문 저장'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(saved,isFalse);
    await tester.tap(find.text('새 방문 저장'));
    await tester.pumpAndSettle();
    expect(VisitDraft.read(SavedStores(id).key)?.amount,'1,000');
    await tester.tap(find.text('추가 저장'));
    await tester.pumpAndSettle();
    expect(VisitDraft.read(SavedStores(id).key),isNull);
    await Scrollable.ensureVisible(tester.element(find.text('방금 저장한 방문 열기')),alignment:0.4);
    await tester.pumpAndSettle();
    await tester.tap(find.text('방금 저장한 방문 열기'));
    await tester.pumpAndSettle();
    expect(find.text('결제액 · 1,000원'),findsOneWidget);
    await tester.tap(find.text('닫기'));
    await tester.pumpAndSettle();
    final field=find.widgetWithText(TextField,'최근 식당 검색');
    await Scrollable.ensureVisible(tester.element(field),alignment:0.4);
    await tester.pumpAndSettle();
    await tester.enterText(field,'Pizza');
    await tester.pumpAndSettle();
    expect(find.text('최근 20건 중 해당하는 방문이 없어요.'),findsOneWidget);
    await tester.enterText(field,'cafe');
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(tester.element(find.text('Meal Cafe · ${dayLabel(previousMonth)}')),alignment:0.4);
    await tester.pumpAndSettle();
    expect(find.text('1,000원'), findsOneWidget);
    await tester.tap(find.text('Meal Cafe · ${dayLabel(previousMonth)}'));
    await tester.pumpAndSettle();
    final detail = find.byType(AlertDialog);
    for (final label in ['Meal Cafe', dayLabel(previousMonth), '결제액 · 1,000원']) {
      expect(find.descendant(of: detail, matching: find.text(label)), findsOneWidget);
    }
    await tester.tap(find.text('닫기'));
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(tester.element(find.text('이전 달 지출 보기')),alignment:0.4);
    await tester.pumpAndSettle();
    expect(find.text('방문 ID로 찾기'), findsNothing);
    expect(find.widgetWithText(TextField, '방문 ID'), findsNothing);
    expect(find.text('방문 조회'), findsNothing);
    await tester.tap(find.text('이전 달 지출 보기'));
    await tester.pumpAndSettle();
    expect(find.text("${monthLabel(previousMonth.substring(0, 7))} · 1,000원"), findsOneWidget);
    await tester.tap(find.text('나의 식생활'));
    await tester.pumpAndSettle();
    for(final label in ['식당별 방문 기록','Meal Cafe','다시 방문 기록하기','오늘 방문 준비']){
      await Scrollable.ensureVisible(tester.element(find.text(label)),alignment:0.4);
    await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    await Scrollable.ensureVisible(tester.element(find.textContaining('방문 날짜 ·')),alignment:0.35);
    await tester.pumpAndSettle();
    expect(find.text('방문 날짜 · ${dayLabel(koreanDate(DateTime.now()))}'),findsOneWidget);
    expect(tester.widget<TextField>(find.widgetWithText(TextField,'결제액 (원, 선택)')).controller!.text,isEmpty);
    expect(find.text('New Seoul'),findsOneWidget);
  });
}
