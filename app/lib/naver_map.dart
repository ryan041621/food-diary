import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'naver_result.dart';
import 'external_stub.dart' if (dart.library.js_interop) 'external_web.dart';
import 'store_position.dart';

Uri? naverMapUri(String name) {
  final term = name.trim();
  if (term.isEmpty || term == '.' || term == '..') return null;
  return Uri(
    scheme: 'https',
    host: 'map.naver.com',
    pathSegments: ['p', 'search', term],
  );
}

class NaverMapButton extends StatelessWidget {
  const NaverMapButton(this.name, {super.key});
  final String name;
  @override
  Widget build(BuildContext context) {
    final uri = naverMapUri(name);
    if (uri == null) return const SizedBox.shrink();
    return TextButton.icon(
      icon: const Icon(Icons.map_outlined),
      label: const ExternalLabel('네이버 지도에서 검색'),
      onPressed: () {
        if (kIsWeb) {
          openExternal(uri);
        } else {
          showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('네이버 지도 링크 복사'),
              scrollable: true,
              content: SelectableText(uri.toString()),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('닫기'),
                ),
              ],
            ),
          );
        }
      },
    );
  }
}

typedef MapPoint = ({double lat, double lon});

// Naver local search returns WGS84 longitude and latitude in units of 1e-7°.
MapPoint? naverPoint(Map<String, dynamic> item) {
  final x = int.tryParse('${item['mapx']}', radix: 10);
  final y = int.tryParse('${item['mapy']}', radix: 10);
  if (x == null || y == null) return null;
  final lat = y / 1e7, lon = x / 1e7;
  if (lat < 32 || lat > 39 || lon < 124 || lon > 132) return null;
  return (lat: lat, lon: lon);
}

double distanceMeters(StorePosition from, MapPoint to) {
  const rad = math.pi / 180;
  final a =
      math.pow(math.sin((to.lat - from.latitude) * rad / 2), 2) +
      math.cos(from.latitude * rad) *
          math.cos(to.lat * rad) *
          math.pow(math.sin((to.lon - from.longitude) * rad / 2), 2);
  return 12742000 * math.asin(math.sqrt(a.clamp(0, 1)));
}

String distanceLabel(StorePosition from, MapPoint to) =>
    formatDistance(distanceMeters(from, to));

String formatDistance(double meters) {
  return meters < 1000
      ? '약 ${meters.round()}m'
      : '약 ${(meters / 1000).toStringAsFixed(1)}km';
}

MapPoint? parsePickedLocation(String message) {
  final match = RegExp(r'^food-location:(\d{2}\.\d{6}),(\d{3}\.\d{6})$')
      .firstMatch(message);
  if (match == null) return null;
  final lat = double.parse(match[1]!);
  final lon = double.parse(match[2]!);
  if (lat < 32 || lat > 39 || lon < 124 || lon > 132) return null;
  return (lat: lat, lon: lon);
}
