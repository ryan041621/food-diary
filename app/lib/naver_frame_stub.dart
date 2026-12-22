import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'naver_map.dart';

// 지도 페이지와 등록된 도메인을 웹과 같이 쓰려고 운영 주소의 naver-map.html을 연다.
const _key = String.fromEnvironment('NAVER_MAP_KEY_ID');
const _origin = String.fromEnvironment('FOOD_DIARY_API_ORIGIN');
final hasNaverMap =
    Platform.isAndroid &&
    RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(_key) &&
    _origin.startsWith('https://');

Widget naverFrame(
  List<MapPoint?> points, {
  List<String>? names,
  ValueChanged<int>? onSelect,
  ValueChanged<MapPoint?>? onPick,
  bool reference = false,
}) {
  if (!hasNaverMap) return const SizedBox.shrink();
  final source = Uri.parse(_origin)
      .replace(
        path: '/naver-map.html',
        fragment: jsonEncode({
          'key': _key,
          if (onSelect != null) 'selectable': true,
          if (onPick != null) 'picker': true,
          if (onPick != null && reference) 'reference': true,
          if (onPick == null && names != null && names.length == points.length)
            'names': names,
          'points': [
            for (final p in points)
              if (p == null) null else [p.lat, p.lon],
          ],
        }),
      )
      .toString();
  return _MapFrame(
    key: ValueKey(source),
    source: source,
    points: points,
    onSelect: onSelect,
    onPick: onPick,
  );
}

// naver-map.html은 부모 창이 있을 때만 동작하므로 웹과 같은 격리 iframe에 넣는다.
@visibleForTesting
String mapHost(String source) =>
    '''
<!doctype html><html lang="ko"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>html,body{height:100%;margin:0;overflow:hidden}iframe{width:100%;height:100%;border:0;display:block}</style>
<script>
addEventListener('message', event => {
  const frame = document.querySelector('iframe');
  if (event.origin === 'null' && event.source === frame.contentWindow &&
      typeof event.data === 'string') FoodMap.postMessage(event.data);
});
</script>
<iframe title="식당 위치 지도" sandbox="allow-scripts" allow="geolocation 'none'" src="${const HtmlEscape().convert(source)}"></iframe>
</html>''';

class _MapFrame extends StatefulWidget {
  const _MapFrame({
    super.key,
    required this.source,
    required this.points,
    this.onSelect,
    this.onPick,
  });
  final String source;
  final List<MapPoint?> points;
  final ValueChanged<int>? onSelect;
  final ValueChanged<MapPoint?>? onPick;
  @override
  State<_MapFrame> createState() => _MapFrameState();
}

class _MapFrameState extends State<_MapFrame> {
  late final controller = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setNavigationDelegate(
      NavigationDelegate(
        // 바깥 페이지는 지도 칸 안에서 열지 않는다.
        onNavigationRequest: (request) =>
            request.isMainFrame && Uri.parse(request.url).path.length > 1
            ? NavigationDecision.prevent
            : NavigationDecision.navigate,
      ),
    )
    ..addJavaScriptChannel(
      'FoodMap',
      onMessageReceived: (message) => receive(message.message),
    )
    ..loadHtmlString(mapHost(widget.source), baseUrl: _origin);

  void receive(String raw) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (widget.onPick case final pick?) {
      if (raw == 'food-location:clear') pick(null);
      final point = parsePickedLocation(raw);
      if (point != null) pick(point);
      return;
    }
    final match = RegExp(r'^food-pin:([0-4])$').firstMatch(raw);
    if (match == null) return;
    final index = int.parse(match[1]!);
    if (index < widget.points.length && widget.points[index] != null) {
      widget.onSelect?.call(index);
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 300,
    child: WebViewWidget(
      controller: controller,
      gestureRecognizers: {
        Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
      },
    ),
  );
}
