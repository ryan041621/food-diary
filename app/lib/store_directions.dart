import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'naver_result.dart';
import 'external_stub.dart' if (dart.library.js_interop) 'external_web.dart';
import 'naver_frame_stub.dart'
    if (dart.library.js_interop) 'naver_frame_web.dart';
import 'naver_map.dart';
import 'won.dart';

// NAVER Maps web directions use Web Mercator. Leave departure unspecified.
Uri naverDirections(String name, MapPoint point) {
  const r = 6378137.0;
  final x = r * point.lon * math.pi / 180;
  final y = r * math.log(math.tan(math.pi / 4 + point.lat * math.pi / 360));
  final title = displayStoreName(
    name.replaceAll(RegExp(r'[,/\\\x00-\x1f]'), ' '),
  );
  return Uri(
    scheme: 'https',
    host: 'map.naver.com',
    pathSegments: ['p', 'directions', '-', '$x,$y,$title,-', '-', 'transit'],
  );
}

class StoreDirections extends StatefulWidget {
  const StoreDirections({
    super.key,
    required this.api,
    required this.id,
    this.open = false,
  });
  // The restaurant page has its own button and opens this directly.
  final bool open;
  final DiaryApi api;
  final String id;
  @override
  State<StoreDirections> createState() => _StoreDirectionsState();
}

class _StoreDirectionsState extends State<StoreDirections> {
  Future<Json>? lookup;

  @override
  void initState() {
    super.initState();
    if (widget.open) lookup = widget.api.get('/search/map-stores');
  }

  void load() {
    final result = widget.api.get('/search/map-stores');
    setState(() {
      lookup = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (lookup == null)
      return OutlinedButton.icon(
        onPressed: load,
        icon: const Icon(Icons.directions),
        label: const Text('지도 · 길찾기'),
      );
    return FutureBuilder<Json>(
      future: lookup,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return TextButton(
            onPressed: load,
            child: const Text('식당 위치 다시 불러오기'),
          );
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final store = objects(snapshot.data!['stores'])
            .where((e) => e['id'] == widget.id)
            .firstOrNull;
        final lat = store?['lat'], lon = store?['lon'];
        if (lat is! num ||
            lon is! num ||
            !(lat >= 32 && lat <= 39 && lon >= 124 && lon <= 132)) {
          return const Text('확인된 위치가 없어요. 네이버 지도에서 이름으로 검색해 보세요.');
        }
        final point = (lat: lat.toDouble(), lon: lon.toDouble());
        final name = displayStoreName(store!['name']);
        final uri = naverDirections(name, point);
        return Column(
          children: [
            if (hasNaverMap) naverFrame([point], names: [name]),
            FilledButton.icon(
              icon: const Icon(Icons.directions),
              label: const ExternalLabel('네이버 지도 길찾기'),
              onPressed: () {
                if (canOpenExternal) {
                  openExternal(uri);
                  return;
                }
                showDialog<void>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('길찾기 링크 복사'),
                    scrollable: true,
                    content: SelectableText(uri.toString()),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('닫기'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}
