import 'dart:typed_data';

/// 메뉴판 사진에서 읽은 한 줄. 사용자가 확인하기 전에는 제안으로 보내지 않는다.
class MenuLine {
  const MenuLine(this.name, this.priceKrw);
  final String name;
  final int? priceKrw;

  static List<MenuLine> fromJson(Object? value) => [
    if (value is List)
      for (final item in value)
        if (item is Map &&
            item['name'] is String &&
            (item['name'] as String).trim().isNotEmpty)
          MenuLine(
            (item['name'] as String).trim(),
            item['priceKrw'] is int ? item['priceKrw'] as int : null,
          ),
  ];
}

typedef MenuReader = Future<List<MenuLine>> Function(Uint8List image);
