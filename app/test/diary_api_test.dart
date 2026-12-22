import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response jsonResponse(Json data, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), status);

void main() {
  test('unconfirmed email prompts the user to verify their address', () async {
    final api = DiaryApi(Uri.parse('https://worker.example'), MockClient((request) async {
      if (request.url.path == '/visit-check/config') {
        return jsonResponse({'project': 'https://project.supabase.co', 'key': 'sb_publishable_test'});
      }
      return jsonResponse({'error_code': 'email_not_confirmed'}, 400);
    }));
    await expectLater(api.loginWithPassword('test@example.org', 'example'),
        throwsA(isA<ApiFailure>().having((e) => e.message, 'message', contains('인증 링크'))));
  });

  test(
    'losing every write response resumes each step with the same input',
    () async {
      final origin = Uri.parse('http://localhost:3000');
      final saved = <String, http.Response>{};
      final posted = <String, MapEntry<String?, String>>{};
      final calls = <String, int>{};
      final api = DiaryApi(
        origin,
        MockClient((request) async {
          final path = request.url.path;
          expect(path, startsWith('/v1/'));
          calls.update(path, (value) => value + 1, ifAbsent: () => 1);
          expect(request.headers['Authorization'], 'Bearer fixture');
          if (path == '/v1/me') return jsonResponse({'nickname': '테스트'});
          if (request.method == 'POST') {
            final input = MapEntry(
              request.headers['Idempotency-Key'],
              request.body,
            );
            expect(input.key, isNotEmpty);
            final original = posted.putIfAbsent(path, () => input);
            expect(input.key, original.key);
            expect(input.value, original.value);
          }
          final previous = saved[path];
          if (previous != null) return previous;
          saved[path] = switch (path) {
            '/v1/visits' => jsonResponse({'id': 'visit'}, 201),
            '/v1/uploads' => jsonResponse({
              'id': 'photo',
              'url': '${origin.origin}/v1/bytes',
              'headers': {'Content-Type': 'image/png'},
            }, 201),
            '/v1/bytes' => http.Response('', 204),
            '/v1/uploads/photo/completion' => jsonResponse({
              'id': 'photo',
              'status': 'ready',
            }, 202),
            '/v1/reviews' => jsonResponse({
              'reviewId': 'review',
              'grantedXp': 40,
              'xpStatus': 'awarded',
            }, 201),
            _ => throw StateError('Unexpected path $path'),
          };
          throw http.ClientException('Response lost', request.url);
        }),
      );
      await api.signIn('fixture');
      final job = SaveMeal(
        storeId: 'store',
        menuId: 'menu',
        recordedDate: '2026-12-11',
        paidKrw: 18000,
        stars: 1,
        photo: MealPhoto(
          'photo.png',
          'image/png',
          Uint8List.fromList([1, 2, 3]),
        ),
      );
      for (var lostResponses = 0; lostResponses < 5; lostResponses++) {
        await expectLater(
          job.submit(api),
          throwsA(isA<http.ClientException>()),
        );
      }
      final review = await job.submit(api);
      expect(review['grantedXp'], 40);
      expect(jsonDecode(posted['/v1/reviews']!.value), {
        'visitId': 'visit',
        'menuId': 'menu',
        'foodUploadId': 'photo',
        'stars': 1,
        'visibility': 'private',
      });
      expect(calls, {
        '/v1/me': 1,
        '/v1/visits': 2,
        '/v1/uploads': 2,
        '/v1/bytes': 2,
        '/v1/uploads/photo/completion': 2,
        '/v1/reviews': 2,
      });
    },
  );

  test(
    'an upload or photo URL cannot send the bearer token off origin',
    () async {
      final api = DiaryApi(
        Uri.parse('http://localhost:3000'),
        MockClient((_) async {
          fail('An off-origin request reached the HTTP client');
        }),
      );
      await expectLater(
        api.photo('https://other.example/photo.png'),
        throwsA(isA<ApiFailure>()),
      );
      await expectLater(
        api.upload({
          'url': 'https://other.example/upload',
          'headers': <String, String>{},
        }, Uint8List(1)),
        throwsA(isA<ApiFailure>()),
      );
    },
  );
}
