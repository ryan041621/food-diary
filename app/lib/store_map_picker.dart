import 'page_layout.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'naver_result.dart';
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

// A unique building match can position the view, never the editable pin.
bool matchesStoreAddress(String address, Json row) {
  String normalize(String value) => value
      .trim()
      .replaceFirstMapped(
        RegExp(r'^(서울|인천|부산|대구|광주|울산|대전)(특별시|광역시|시)?\s+'),
        (m) => '${m[1]} ',
      )
      .replaceFirst(RegExp(r'[,\s]+(?:지하\s*)?\d+층(?:\s.*)?$'), '')
      .replaceAll(RegExp(r'\s+'), ' ');
  final target = normalize(address);
  if (!RegExp(r'\S+\s+\d+(?:-\d+)?$').hasMatch(target)) return false;
  return [
    'roadAddress',
    'address',
  ].any((key) => normalize(naverText(row, key)) == target);
}

typedef PickerMap = Widget Function(
  MapPoint? center,
  ValueChanged<MapPoint?> change,
);

class StoreMapButton extends StatelessWidget {
  const StoreMapButton({
    super.key,
    required this.api,
    required this.storeName,
    this.autoSearch = false,
    required this.address,
    required this.onApply,
    this.mapBuilder,
    this.initial,
  });
  final DiaryApi api;
  final bool autoSearch;
  // A stored public-data position to open on. The user still places the pin.
  final MapPoint? Function()? initial;
  final String Function() storeName;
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
              final name = storeName().trim();
              final point = await Navigator.push<MapPoint>(
                context,
                MaterialPageRoute<MapPoint>(
                  fullscreenDialog: true,
                  builder: (_) => _Picker(
                    api: api,
                    storeName: name,
                    autoSearch: autoSearch,
                    address: label,
                    mapBuilder: mapBuilder,
                    initial: initial?.call(),
                  ),
                ),
              );
              if (context.mounted && point != null) onApply?.call(point);
            },
    );
  }
}

class _Picker extends StatefulWidget {
  const _Picker({
    required this.api,
    required this.storeName,
    required this.autoSearch,
    required this.address,
    required this.mapBuilder,
    this.initial,
  });
  final DiaryApi api;
  final String storeName;
  final bool autoSearch;
  final String address;
  final PickerMap? mapBuilder;
  final MapPoint? initial;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  late final query = TextEditingController(text: widget.storeName);
  List<Json> results = const [];
  Json? reference;
  String? feedback;
  bool searching = false, expanded = false;

  @override
  void initState() {
    super.initState();
    if (widget.autoSearch &&
        widget.api.naverEnabled &&
        query.text.isNotEmpty &&
        query.text.length <= 120) {
      search();
    }
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> search() async {
    final term = query.text.trim();
    if (searching) return;
    if (term.isEmpty || term.length > 120) {
      setState(() => feedback = '상호 또는 주소를 1–120자로 입력해 주세요.');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      searching = true;
      point = null;
      reference = null;
      feedback = null;
      results = const [];
      expanded = false;
    });
    try {
      final data = await widget.api
          .get('/search/naver?q=${Uri.encodeQueryComponent(term)}')
          .timeout(const Duration(seconds: 9));
      if (!mounted) return;
      results = objects(data['items']);
      final matches = results
          .where(
            (r) =>
                naverPoint(r) != null && matchesStoreAddress(widget.address, r),
          )
          .toList();
      if (matches.length == 1) {
        reference = matches.single;
      } else if (results.isEmpty) {
        feedback = '검색 결과가 없어요. 동네와 상호로 다시 검색하거나 지도를 직접 선택하세요.';
      } else {
        expanded = true;
      }
    } catch (error) {
      feedback = error is ApiFailure && error.status == 429
          ? '네이버 검색 한도에 도달했어요. 지도를 직접 선택하세요.'
          : '검색에 실패했어요. 다시 검색하거나 지도를 직접 선택하세요.';
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  Widget candidate(Json row) {
    final enabled = naverPoint(row) != null;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: Text(naverText(row, 'title')),
            subtitle: Text(
              [
                for (final key in ['roadAddress', 'address'])
                  if (naverText(row, key).isNotEmpty) naverText(row, key),
                if (!enabled) '위치 정보 없음',
              ].join('\n'),
            ),
            trailing: enabled ? const Icon(Icons.map_outlined) : null,
            onTap: !enabled
                ? null
                : () {
                    FocusManager.instance.primaryFocus?.unfocus();
                    setState(() {
                      point = null;
                      reference = row;
                      expanded = false;
                    });
                  },
          ),
          naverSourceLink('원본 링크', naverText(row, 'link')),
        ],
      ),
    );
  }

  List<Widget> searchControls() => [
    const SizedBox(height: 10),
    TextField(
      controller: query,
      enabled: !searching,
      textInputAction: TextInputAction.search,
      maxLength: 120,
      buildCounter: lateCounter,
      onSubmitted: (_) => search(),
      decoration: InputDecoration(
        labelText: '네이버 지역 검색 · 상호 또는 주소',
        suffixIcon: IconButton(
          tooltip: '위치 검색',
          icon: const Icon(Icons.search),
          onPressed: searching ? null : search,
        ),
      ),
    ),
    if (searching) ...[
      const LinearProgressIndicator(),
      const Text('식당 위치를 찾고 있어요.'),
    ],
    if (feedback != null) ...[
      Text(feedback!),
      if (widget.storeName.isNotEmpty && query.text.trim() != widget.storeName)
        TextButton(
          onPressed: () {
            query.text = widget.storeName;
            search();
          },
          child: const Text('식당 이름으로 다시 검색'),
        ),
    ],
    if (results.isNotEmpty) ...[
      TextButton(
        onPressed: () => setState(() {
          expanded = !expanded;
          point = null;
        }),
        child: Text(
          '네이버 지역 검색 ${results.length}건 · ${expanded ? "목록 접기" : "목록 보기"}',
        ),
      ),
      if (expanded) ...[
        const Text('주소를 확인하고 지도를 이동할 장소를 선택하세요.'),
        for (final row in results) candidate(row),
      ] else if (reference case final row?) ...[
        Text(
          naverText(row, 'title'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(
          naverText(row, 'roadAddress').isNotEmpty
              ? naverText(row, 'roadAddress')
              : naverText(row, 'address'),
        ),
        naverSourceLink('원본 링크', naverText(row, 'link')),
      ],
    ],
  ];

  MapPoint? point;
  void change(MapPoint? next) {
    if (mounted && !searching) setState(() => point = next);
  }

  @override
  Widget build(BuildContext context) {
    final center = reference == null
        ? widget.initial ?? regionCenter(widget.address)
        : naverPoint(reference!);
    final marked = reference != null || widget.initial != null;
    final selected = point;
    return Scaffold(
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('취소'),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: FilledButton(
                  onPressed: selected == null
                      ? null
                      : () => Navigator.pop(context, selected),
                  child: const Text('이 위치 사용'),
                ),
              ),
            ],
          ),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '식당 위치 선택',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (widget.address.isNotEmpty)
                    Text('식당 주소 · ${widget.address}'),
                  if (widget.api.naverEnabled) ...searchControls(),
                  if (!searching && !expanded) ...[
                    const SizedBox(height: 8),
                    if (!marked)
                      const Text(
                        '동네를 눌러 확대하고 식당 입구를 눌러 핀을 놓으세요. 다른 곳을 누르면 핀이 이동해요.',
                      )
                    else if (reference == null)
                      Text(
                        selected == null
                            ? '파란 점은 공공데이터에 등록된 위치예요. 실제 식당 입구를 눌러 핀을 놓으세요.'
                            : '식당 입구를 다시 누르면 핀이 이동해요.',
                      )
                    else
                      Text(
                        selected == null
                            ? '파란 점은 검색 위치예요. 식당 입구를 직접 눌러 핀을 놓으세요.'
                            : '식당 입구를 다시 누르면 핀이 이동해요.',
                      ),
                    const SizedBox(height: 12),
                    widget.mapBuilder?.call(center, change) ??
                        naverFrame(
                          [if (center != null) center],
                          onPick: change,
                          reference: marked,
                        ),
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
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
