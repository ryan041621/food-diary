import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_hub.dart';
import 'package:food_diary/monthly_budget.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Korea date includes today and respects leap years and rollover', () {
    expect(daysLeft('2024-02', DateTime.utc(2024, 2, 28, 14, 59)), 2);
    expect(daysLeft('2024-02', DateTime.utc(2024, 2, 28, 15)), 1);
    expect(daysLeft('2024-02', DateTime.utc(2024, 2, 29, 15)), 0);
    expect(daysLeft('2027-01', DateTime.utc(2026, 12, 31, 15)), 31);
  });
  for (final trial in [true, false]) {
    testWidgets(
      'budget trial=$trial, edit, clear, month isolation and conflicts',
      (t) async {
        t.view.physicalSize = const Size(340, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);
        var version = 0, writes = 0;
        int? amount;
        String? current;
        final api = DiaryApi(
          Uri.parse('https://worker.example'),
          MockClient((r) async {
            if (r.method == 'PUT') {
              expect(trial, isFalse);
              expect(r.url.path, '/v1/me/budget');
              final data = jsonDecode(r.body);
              expect(data['month'], current);
              expect(data['version'], version);
              writes++;
              if (writes == 1) return http.Response('{}', 503);
              if (writes == 3) {
                amount = 5000;
                version++;
                return http.Response('{}', 409);
              }
              amount = data['amount'];
              version++;
              return http.Response(
                jsonEncode({'amount': amount, 'version': version}),
                200,
              );
            }
            current ??= r.url.queryParameters['month'];
            final now = current == r.url.queryParameters['month'];
            return http.Response(
              jsonEncode({
                if (!trial)
                  'budget': {
                    'amount': now ? amount : null,
                    'version': now ? version : 0,
                  },
                'items': [
                  for (final p in [12000, 0, null])
                    {
                      'storeId': 's',
                      'storeName': 'Cafe',
                      'paidKrw': p,
                      'recordedDate': '2026-01-01',
                    },
                ],
              }),
              200,
            );
          }),
        );
        await t.pumpWidget(
          MaterialApp(
            home: DiaryHub(
              api: api,
              saved: SavedStores('fixture'),
              favorites: false,
            ),
          ),
        );
        await t.pumpAndSettle();
        Future<void> tap(String text) async {
          await t.ensureVisible(find.text(text));
          // 스크롤한 위치를 화면에 반영한 뒤 누른다.
          await t.pump();
          await t.tap(find.text(text));
          await t.pumpAndSettle();
        }

        final open = trial ? '식비 예산 계산해 보기' : '월 식비 예산 설정';
        final save = trial ? '계산하기' : '예산 저장';
        await tap(open);
        for (final bad in ['0', '-1', '1,2', '1.5', '1000000000']) {
          await t.enterText(find.byType(TextField), bad);
          await tap(save);
          expect(find.textContaining('1원부터'), findsOneWidget);
        }
        expect(writes, 0);
        await t.enterText(find.byType(TextField), '30,000');
        await tap(save);
        if (!trial) {
          expect(find.textContaining('저장 결과'), findsOneWidget);
          await tap(save);
        }
        expect(find.text('사용 12,000원 · 40.0%'), findsOneWidget);
        expect(find.text('남은 예산 18,000원'), findsOneWidget);
        expect(find.textContaining('하루 권장'), findsOneWidget);
        expect(find.textContaining('미입력 1건은'), findsOneWidget);
        await t.tap(find.byTooltip('이전 달'));
        await t.pumpAndSettle();
        await tap(open);
        await tap('취소');
        await t.tap(find.byTooltip('다음 달'));
        await t.pumpAndSettle();
        await tap('예산 변경');
        await t.enterText(find.byType(TextField), '5000');
        await tap(save);
        if (!trial) await tap('최신 예산 불러오기');
        expect(find.text('예산 7,000원 초과'), findsOneWidget);
        expect(find.textContaining('하루 권장 0원'), findsOneWidget);
        await tap('예산 변경');
        await t.enterText(find.byType(TextField), '12000');
        await tap(save);
        expect(find.text('예산을 모두 사용했어요'), findsOneWidget);
        await tap('예산 변경');
        await tap('예산 해제');
        await t.drag(find.byType(ListView), const Offset(0, 800));
        await t.pumpAndSettle();
        expect(find.text(open), findsOneWidget);
        expect(amount, isNull);
        expect(writes, trial ? 0 : 5);
      },
    );
  }
}
