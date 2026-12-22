import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/capture_stub.dart';
import 'package:food_diary/external_stub.dart';
import 'package:food_diary/menu_ocr_stub.dart';
import 'package:food_diary/naver_frame_stub.dart';
import 'package:food_diary/store_position_stub.dart';

void main() {
  test('안드로이드가 아닌 비웹 빌드는 기기 기능을 부르지 않는다', () async {
    expect(canOpenExternal, isFalse);
    expect(canLocate, isFalse);
    expect(hasNaverMap, isFalse);
    expect(menuReader, isNull);
    expect(await captureMeal(), isNull);
    expect(await locateStore(), isNull);
    openExternal(Uri.parse('https://map.naver.com/'));
  });

  test('지도 주소는 iframe 속성을 벗어나지 못한다', () {
    final page = mapHost('https://example.org/naver-map.html#"><script>x()</script>');
    expect(page, isNot(contains('<script>x()')));
    expect(page, contains('sandbox="allow-scripts"'));
  });
}
