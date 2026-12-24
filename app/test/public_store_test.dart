import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/public_store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

void main() {
  const id = '12345678-1234-4234-8234-123456789abc';
  test('only open standalone store links', () {
    expect(sharedStoreId(Uri.parse('https://example.org/?store=$id')), id);
    expect(
      sharedStoreId(Uri.parse('https://example.org/?store=$id&code=abc')),
      isNull,
    );
    expect(
      sharedStoreId(Uri.parse('https://example.org/?store=../me')),
      isNull,
    );
  });
  testWidgets(
    'guest retries and copies canonical public store with no session parameters',
    (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData')
            copied = call.arguments['text'] as String;
          return null;
        },
      );
      int requests = 0;
      final api = DiaryApi(
        Uri.parse('https://example.org/?code=secret'),
        MockClient((req) async {
          expect(req.url.path, '/v1/stores/$id');
          expect(req.headers['Authorization'], isNull);
          if (++requests == 1) return http.Response('{}', 503);
          return http.Response(
            jsonEncode({
              'store': {
                'id': id.replaceFirst('1', '2'),
                'name': 'Cafe',
                'address': 'Seoul',
                'reviewCount': 1,
                'averageRating': 4,
              },
              'menus': [
                {'name': 'Water', 'priceKrw': 0},
                {'name': 'Tea', 'averageRating': 4.5},
              ],
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: PublicStore(api: api, id: id),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('★ 4.0 · 공개 리뷰 1개'), findsOneWidget);
      expect(find.text('0원'), findsOneWidget);
      expect(find.text('평점 없음'), findsOneWidget);
      expect(find.text('가격 미등록'), findsOneWidget);
      expect(find.text('★ 4.5'), findsOneWidget);
      expect(find.text('메뉴 검색'), findsNothing);
      await tester.tap(find.text('링크 복사'));
      await tester.pump();
      expect(copied, "https://example.org/?store=${id.replaceFirst('1', '2')}");
    },
  );
}
