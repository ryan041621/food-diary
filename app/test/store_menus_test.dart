import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/store_menus.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a suggested menu appears in the pending list', (tester) async {
    final api = DiaryApi(Uri.parse('https://worker.example'), MockClient((request) async {
      expect(request.url.path, '/v1/stores/store-one/menus');
      final submitted = <Json>[];
      if (request.method == 'POST') {
        expect(jsonDecode(request.body)['name'], 'Soup');
        expect(jsonDecode(request.body)['priceKrw'], 7000);
        submitted.add({'id': 'm1', 'name': 'Soup', 'priceKrw': 7000});
      }
      return http.Response(jsonEncode({'priceProposalsEnabled': true, 'menus': [], 'submitted': submitted,
        'reviewed': [{'name': 'Toast', 'approved': false}]}), 200);
    }));
    await tester.pumpWidget(MaterialApp(home: StoreMenus(api: api, store: {'id': 'store-one', 'name': 'Cafe'})));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Soup');
    await tester.enterText(find.byType(TextField).last, '7000');
    await tester.tap(find.text('메뉴 제안'));
    await tester.pumpAndSettle();
    expect(find.text('내가 제안한 메뉴 · 검토 대기'), findsOneWidget);
    expect(find.text('Soup'), findsOneWidget);
    expect(find.text('Toast'), findsOneWidget);
    expect(find.text('반려됨'), findsOneWidget);
    expect(find.text('아직 등록된 메뉴가 없어요.'), findsOneWidget);
  });
}
