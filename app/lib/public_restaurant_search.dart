import 'page_layout.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'naver_map.dart';

// 행정안전부 일반음식점 인허가 정보. 저장이 허용된 공공데이터라 등록 양식을 채울 수 있다.
// 네이버 검색 결과(StoreReference)는 여기에 섞지 않는다.
typedef PublicRestaurant = ({
  String name,
  String address,
  String category,
  MapPoint? point,
});

PublicRestaurant? publicRestaurant(Json row) {
  String text(String key) =>
      row[key] is String ? (row[key] as String).trim() : '';
  final name = text('name');
  final road = text('roadAddress');
  final address = road.isNotEmpty ? road : text('lotAddress');
  if (name.isEmpty || address.isEmpty) return null;
  final lat = row['lat'], lng = row['lng'];
  final point = lat is num && lng is num && lat.isFinite && lng.isFinite
      ? (lat: lat.toDouble(), lon: lng.toDouble())
      : null;
  return (
    name: name,
    address: address,
    category: text('category'),
    point: point,
  );
}

class PublicRestaurantSearch extends StatefulWidget {
  const PublicRestaurantSearch({
    super.key,
    required this.api,
    required this.name,
    required this.enabled,
    required this.onPick,
    this.autoSearch = false,
  });
  final DiaryApi api;
  // 등록을 연 검색어(회원이 직접 입력한 값)로 바로 찾는다. 네이버 결과 값은 검색어로 쓰지 않는다.
  final bool autoSearch;
  final String Function() name;
  final bool enabled;
  final ValueChanged<PublicRestaurant> onPick;
  @override
  State<PublicRestaurantSearch> createState() => _PublicRestaurantSearchState();
}

class _PublicRestaurantSearchState extends State<PublicRestaurantSearch> {
  late final query = TextEditingController(text: widget.name().trim());
  final area = TextEditingController();
  List<PublicRestaurant> results = const [];
  String? feedback;
  int total = 0;
  bool searching = false, open = false;
  String? autoNote;

  @override
  void initState() {
    super.initState();
    if (widget.autoSearch && query.text.trim().characters.length >= 2) {
      open = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) search(auto: true);
      });
    }
  }

  void pick(PublicRestaurant row, {bool auto = false}) {
    widget.onPick(row);
    setState(() {
      open = false;
      results = const [];
      autoNote = auto
          ? '공공데이터에서 ‘${row.name}’ 1곳을 찾아 채웠어요. 다른 곳이면 다시 찾아 주세요.'
          : null;
    });
  }

  @override
  void dispose() {
    query.dispose();
    area.dispose();
    super.dispose();
  }

  Future<void> search({bool auto = false}) async {
    final term = query.text.trim(), place = area.text.trim();
    if (searching) return;
    if (term.characters.length < 2 || term.characters.length > 60) {
      setState(() => feedback = '식당 이름을 2–60자로 입력해 주세요.');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      searching = true;
      feedback = null;
      results = const [];
    });
    try {
      final data = await widget.api
          .get(
            '/search/public-restaurants?q=${Uri.encodeQueryComponent(term)}'
            '${place.isEmpty ? '' : '&area=${Uri.encodeQueryComponent(place)}'}',
          )
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      results = objects(data['items']).map(publicRestaurant).nonNulls.toList();
      total = data['total'] is int ? data['total'] as int : results.length;
      if (results.isEmpty) {
        feedback = '영업 중인 일반음식점에서 찾지 못했어요. 동네를 바꾸거나 직접 입력해 주세요.';
      } else if (auto && results.length == 1 && total <= 1 && widget.enabled) {
        // 하나로 분명할 때만 바로 채운다. 여러 곳이면 회원이 고른다.
        searching = false;
        pick(results.single, auto: true);
        return;
      }
    } catch (error) {
      feedback = error is ApiFailure && error.status == 400
          ? error.message
          : '공공데이터 검색에 실패했어요. 다시 검색하거나 직접 입력해 주세요.';
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!open) {
      final button = Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: widget.enabled
              ? () => setState(() {
                  open = true;
                  autoNote = null;
                  if (query.text.isEmpty) query.text = widget.name().trim();
                })
              : null,
          icon: const Icon(Icons.manage_search),
          label: Text(autoNote == null ? '공공데이터에서 식당 찾아 채우기' : '공공데이터에서 다시 찾기'),
        ),
      );
      if (autoNote == null) return button;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(liveRegion: true, child: Text(autoNote!)),
          Text(
            '출처: 행정안전부 일반음식점 인허가 정보(공공데이터포털)',
            style: theme.textTheme.bodySmall,
          ),
          button,
        ],
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('공공데이터에서 식당 찾기', style: theme.textTheme.titleSmall),
          const Text('영업 중인 일반음식점의 상호·주소·위치를 채워요. 채운 뒤 직접 고칠 수 있어요.'),
          // 떠 있는 입력칸 이름이 위 설명과 겹치지 않게 띄운다.
          const SizedBox(height: 14),
          TextField(
            controller: query,
            enabled: !searching && widget.enabled,
            maxLength: 60,
            buildCounter: lateCounter,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => search(),
            decoration: const InputDecoration(labelText: '식당 이름(일부)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: area,
            enabled: !searching && widget.enabled,
            maxLength: 40,
            buildCounter: lateCounter,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => search(),
            decoration: const InputDecoration(
              labelText: '동네(선택) · 예: 마포구, 연남동, 시흥대로',
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              FilledButton.tonalIcon(
                onPressed: searching || !widget.enabled ? null : search,
                icon: const Icon(Icons.search),
                label: const Text('검색'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: searching
                    ? null
                    : () => setState(() => open = false),
                child: const Text('닫기'),
              ),
            ],
          ),
          if (searching) const LinearProgressIndicator(),
          if (feedback != null) Text(feedback!),
          if (results.isNotEmpty) ...[
            Text(
              total > results.length
                  ? '$total건 중 ${results.length}건 · 동네를 넣으면 더 좁혀져요'
                  : '${results.length}건 · 눌러서 입력란에 채우기',
            ),
            for (final row in results)
              Card(
                child: ListTile(
                  title: Text(row.name),
                  subtitle: Text(
                    [
                      row.address,
                      if (row.category.isNotEmpty) row.category,
                      if (row.point == null) '위치 정보 없음 · 지도에서 직접 지정',
                    ].join('\n'),
                  ),
                  onTap: widget.enabled ? () => pick(row) : null,
                ),
              ),
          ],
          Text(
            '출처: 행정안전부 일반음식점 인허가 정보(공공데이터포털)',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
