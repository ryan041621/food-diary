import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/location_reports.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

// DEV-102 · QA-139-TC05: 위치 알림 목록에서 식당을 누르면 위치 검토가 열린다.
void main() {
  testWidgets('location reports open the store location review', (t) async {
    final paths = <String>[];
    final api = DiaryApi(
      Uri.parse('https://worker.example'),
      MockClient((r) async {
        paths.add(r.url.path);
        if (r.url.path == '/v1/admin/location-reports') {
          return http.Response(
            '{"items":[{"id":"s1","name":"한옥집","address":"서울 금천구 1","reports":2}]}',
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(
          '{"latitude":null,"longitude":null,"province":null,"district":null,"town":null,"version":0,"reviewedAt":null,"reason":null,'
          '"candidate":{"latitude":37.47,"longitude":126.89,"fromPublic":true,"count":2,"wrongReports":2}}',
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    await t.pumpWidget(MaterialApp(home: LocationReports(api: api)));
    await t.pumpAndSettle();
    expect(find.text('한옥집'), findsOneWidget);
    expect(find.text('서울 금천구 1 · 알림 2건'), findsOneWidget);
    await t.tap(find.text('한옥집'));
    await t.pumpAndSettle();
    expect(paths, contains('/v1/admin/store-locations/s1'));
    expect(find.textContaining('‘위치가 달라요’ 알림 2건'), findsOneWidget);
  });
}
