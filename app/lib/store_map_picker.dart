import 'package:material_ui/material_ui.dart';

import 'naver_frame_stub.dart'
    if (dart.library.js_interop) 'naver_frame_web.dart';
import 'naver_map.dart';

// Approximate starting views only. Never send the address or device location.
MapPoint? regionCenter(String address) {
  const centers = <String, MapPoint>{
    '서울': (lat: 37.55, lon: 126.98),
    '부산': (lat: 35.16, lon: 129.07),
    '인천': (lat: 37.46, lon: 126.69),
    '대구': (lat: 35.87, lon: 128.60),
    '광주': (lat: 35.16, lon: 126.85),
    '대전': (lat: 36.35, lon: 127.38),
    '울산': (lat: 35.54, lon: 129.31),
    '세종': (lat: 36.48, lon: 127.29),
    '제주': (lat: 33.42, lon: 126.55),
  };
  final prefix = address.trim().split(RegExp(r'\s+')).first;
  return prefix.length >= 2 ? centers[prefix.substring(0, 2)] : null;
}

typedef PickerMap = Widget Function(
  MapPoint? center,
  ValueChanged<MapPoint?> change,
);

class StoreMapButton extends StatelessWidget {
  const StoreMapButton({
    super.key,
    required this.address,
    required this.onApply,
    this.mapBuilder,
  });
  final String Function() address;
  final ValueChanged<MapPoint>? onApply;
  final PickerMap? mapBuilder;

  @override
  Widget build(BuildContext context) {
    if (!hasNaverMap && mapBuilder == null) return const SizedBox.shrink();
    return OutlinedButton.icon(
      icon: const Icon(Icons.map_outlined),
      label: const Text('지도에서 위치 선택'),
      onPressed: onApply == null
          ? null
          : () async {
              FocusManager.instance.primaryFocus?.unfocus();
              // A web dialog barrier can intercept iframe taps with semantics on.
              final label = address().trim();
              final point = await Navigator.push<MapPoint>(
                context,
                MaterialPageRoute<MapPoint>(
                  fullscreenDialog: true,
                  builder: (_) =>
                      _Picker(address: label, mapBuilder: mapBuilder),
                ),
              );
              if (context.mounted && point != null) onApply?.call(point);
            },
    );
  }
}

class _Picker extends StatefulWidget {
  const _Picker({required this.address, required this.mapBuilder});
  final String address;
  final PickerMap? mapBuilder;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  MapPoint? point;
  void change(MapPoint? next) {
    if (mounted) setState(() => point = next);
  }

  @override
  Widget build(BuildContext context) {
    final center = regionCenter(widget.address);
    final selected = point;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(16),
              children: [
                Text('식당 위치 선택', style: Theme.of(context).textTheme.titleLarge),
                if (widget.address.isNotEmpty) Text(widget.address),
                const SizedBox(height: 8),
                const Text('동네를 눌러 확대하고 식당 입구를 눌러 핀을 놓으세요. 다른 곳을 누르면 핀이 이동해요.'),
                const SizedBox(height: 12),
                widget.mapBuilder?.call(center, change) ??
                    naverFrame([if (center != null) center], onPick: change),
                const SizedBox(height: 12),
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(
                    selected == null
                        ? '직접 확인한 식당 위치에 핀을 놓아 주세요.'
                        : '위도 ${selected.lat.toStringAsFixed(6)} · 경도 ${selected.lon.toStringAsFixed(6)}',
                  ),
                ),
                FilledButton(
                  onPressed: selected == null
                      ? null
                      : () => Navigator.pop(context, selected),
                  child: const Text('이 위치 사용'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('취소'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
