import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import 'naver_map.dart';

// Public Web Dynamic Map key only. The Search API secret stays on the Worker.
const _key = String.fromEnvironment('NAVER_MAP_KEY_ID');
final hasNaverMap = RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(_key);

Widget naverFrame(List<MapPoint?> points) {
  final source = Uri(
    path: '/naver-map.html',
    fragment: jsonEncode({
      'key': _key,
      'points': [
        for (final p in points)
          if (p == null) null else [p.lat, p.lon],
      ],
    }),
  ).toString();
  return SizedBox(
    height: 300,
    child: HtmlElementView.fromTagName(
      key: ValueKey(source),
      tagName: 'iframe',
      onElementCreated: (element) {
        final frame = element as web.HTMLIFrameElement;
        frame
          ..title = '네이버 지역 검색 결과 지도'
          ..setAttribute('sandbox', 'allow-scripts')
          ..setAttribute('allow', 'geolocation \'none\'')
          ..style.border = '0'
          ..src = source;
      },
    ),
  );
}
