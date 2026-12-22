import 'dart:async';
import 'dart:js_interop';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import 'naver_map.dart';

// Public Web Dynamic Map key only. The Search API secret stays on the Worker.
const _key = String.fromEnvironment('NAVER_MAP_KEY_ID');
final hasNaverMap = RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(_key);

Widget naverFrame(
  List<MapPoint?> points, {
  List<String>? names,
  ValueChanged<int>? onSelect,
  ValueChanged<MapPoint?>? onPick,
  bool reference = false,
}) {
  final source = Uri(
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
  ).toString();
  return _MapFrame(
    key: ValueKey(source),
    source: source,
    points: points,
    onSelect: onSelect,
    onPick: onPick,
  );
}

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
  StreamSubscription<web.MessageEvent>? subscription;
  @override
  void dispose() {
    subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 300,
    child: HtmlElementView.fromTagName(
      tagName: 'iframe',
      onElementCreated: (element) {
        final frame = element as web.HTMLIFrameElement;
        frame
          ..title = widget.onPick != null
              ? '식당 위치 선택 지도'
              : widget.onSelect == null
              ? '네이버 지역 검색 결과 지도'
              : '식당 위치 지도'
          ..setAttribute('sandbox', 'allow-scripts')
          ..setAttribute('allow', 'geolocation \'none\'')
          ..style.border = '0'
          ..src = widget.source;
        subscription?.cancel();
        if (widget.onSelect != null || widget.onPick != null) {
          subscription = web.window.onMessage.listen((event) {
            // Sandboxed frames have opaque origins. Match this exact window too.
            if (!mounted ||
                !frame.isConnected ||
                event.origin != 'null' ||
                !event.source.strictEquals(frame.contentWindow).toDart ||
                ModalRoute.of(context)?.isCurrent != true)
              return;
            final message = event.data;
            if (message == null || !message.isA<JSString>()) return;
            final raw = (message as JSString).toDart;
            if (widget.onPick case final pick?) {
              if (raw == 'food-location:clear') pick(null);
              final point = parsePickedLocation(raw);
              if (point != null) pick(point);
              return;
            }
            final match = RegExp(r'^food-pin:([0-4])$').firstMatch(raw);
            if (match == null) return;
            final index = int.parse(match[1]!);
            if (index < widget.points.length && widget.points[index] != null)
              widget.onSelect?.call(index);
          });
        }
      },
    ),
  );
}
