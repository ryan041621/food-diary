import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/menu_ocr.dart';
import 'package:food_diary/store_menus.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );

  test('recognized lines ignore malformed entries', () {
    final lines = MenuLine.fromJson([
      {'name': ' 김치찌개 ', 'priceKrw': 9000},
      {'name': '공기밥'},
      {'name': '', 'priceKrw': 1000},
      {'priceKrw': 1000},
      'junk',
    ]);
    expect(lines.map((l) => [l.name, l.priceKrw]), [
      ['김치찌개', 9000],
      ['공기밥', null],
    ]);
    expect(MenuLine.fromJson(null), isEmpty);
  });

  Future<(List<Json>, List<int>)> run(
    WidgetTester tester, {
    required MenuReader readMenu,
    bool prices = true,
  }) async {
    final posts = <Json>[];
    final reads = <int>[];
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((req) async {
        if (req.method == 'PUT') return http.Response('{}', 201);
        if (req.method == 'POST') posts.add(jsonDecode(req.body) as Json);
        return http.Response(
          jsonEncode({
            'menus': [],
            'priceProposalsEnabled': prices,
            'submitted': [],
          }),
          req.url.path == '/v1/menu-submissions' ? 202 : 200,
        );
      }),
    )..reviewsEnabled = true;
    await tester.pumpWidget(
      MaterialApp(
        home: StoreMenus(
          api: api,
          store: {'id': 's', 'name': 'Cafe'},
          pickPhoto: () async => MealPhoto('a.png', 'image/png', png),
          readMenu: (Uint8List image) {
            reads.add(image.length);
            return readMenu(image);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (posts, reads);
  }

  Future<void> press(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'menu board text fills the proposal only after the member picks a line',
    (tester) async {
      final (posts, reads) = await run(
        tester,
        readMenu: (_) async => const [
          MenuLine('김치찌개', 9000),
          MenuLine('공기밥', 1000),
        ],
      );
      expect(find.text('메뉴판 글자 읽기'), findsNothing);
      await press(tester, find.textContaining('메뉴판 사진 추가'));
      await press(tester, find.text('메뉴판 글자 읽기'));
      expect(reads, [png.length]);
      expect(find.text('메뉴 2개를 읽었어요. 틀릴 수 있으니 확인한 뒤 제안해 주세요.'), findsOneWidget);
      // 이미 읽은 사진은 다시 읽지 않는다
      expect(find.text('메뉴판 글자 읽기'), findsNothing);
      expect(posts, isEmpty);

      await press(tester, find.text('김치찌개'));
      expect(find.widgetWithText(TextField, '김치찌개'), findsOneWidget);
      expect(find.widgetWithText(TextField, '9000'), findsOneWidget);
      // 사용자가 메뉴판과 다르게 고친 값이 제안된다
      await tester.enterText(find.widgetWithText(TextField, '9000'), '9500');
      await tester.pumpAndSettle();
      await press(tester, find.text('메뉴 제안'));
      expect(posts.single['candidate'], {'name': '김치찌개', 'priceKrw': 9500});
      expect(posts.single['menuBoardUploadIds'], hasLength(1));

      // 제안 후에도 읽은 목록은 남아 다음 메뉴를 이어서 넣을 수 있다
      await press(tester, find.text('공기밥'));
      await press(tester, find.text('메뉴 제안'));
      expect(posts.last, {'name': '공기밥', 'priceKrw': 1000});
    },
  );

  testWidgets('price stays empty when price proposals are off', (tester) async {
    await run(
      tester,
      prices: false,
      readMenu: (_) async => const [MenuLine('냉면', 14000)],
    );
    await press(tester, find.textContaining('메뉴판 사진 추가'));
    await press(tester, find.text('메뉴판 글자 읽기'));
    await press(tester, find.text('냉면'));
    expect(find.widgetWithText(TextField, '냉면'), findsOneWidget);
    expect(find.widgetWithText(TextField, '14000'), findsNothing);
  });

  testWidgets('a reader failure keeps manual entry available', (tester) async {
    final (posts, _) = await run(
      tester,
      readMenu: (_) async => throw StateError('OCR_UNAVAILABLE'),
    );
    await press(tester, find.textContaining('메뉴판 사진 추가'));
    await press(tester, find.text('메뉴판 글자 읽기'));
    expect(find.text('글자를 읽지 못했어요. 연결을 확인하거나 직접 입력해 주세요.'), findsOneWidget);
    expect(find.text('메뉴판 글자 읽기'), findsOneWidget);
    expect(posts, isEmpty);
  });

  testWidgets('no menu found explains how to retake', (tester) async {
    await run(tester, readMenu: (_) async => const []);
    await press(tester, find.textContaining('메뉴판 사진 추가'));
    await press(tester, find.text('메뉴판 글자 읽기'));
    expect(find.textContaining('메뉴와 가격을 찾지 못했어요.'), findsOneWidget);
  });
}
