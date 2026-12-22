import 'date_label.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'diary_navigation.dart';
import 'diary_style.dart';
import 'naver_frame_stub.dart'
    if (dart.library.js_interop) 'naver_frame_web.dart';
import 'naver_map.dart';
import 'public_store.dart';
import 'won.dart';

// Preserve the caller's sort/filter order. Never send this set to the map SDK.
class PersonalMapButton extends StatelessWidget {
  const PersonalMapButton({
    super.key,
    required this.api,
    required this.names,
    this.visits,
    this.period,
  });
  final DiaryApi api;
  final Map<String, String> names;
  final Map<String, int>? visits;
  final String? period;

  @override
  Widget build(BuildContext context) {
    if (names.isEmpty) return const SizedBox.shrink();
    final title = visits == null ? '즐겨찾기 지도' : '방문 식당 지도';
    return OutlinedButton.icon(
      icon: const Icon(Icons.map_outlined),
      label: Text(title),
      onPressed: () => Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => _PersonalMap(title: title, source: this),
        ),
      ),
    );
  }
}

typedef _Place = ({String address, String name, MapPoint point});

class _PersonalMap extends StatefulWidget {
  const _PersonalMap({required this.title, required this.source});
  final String title;
  final PersonalMapButton source;
  @override
  State<_PersonalMap> createState() => _PersonalMapState();
}

class _PersonalMapState extends State<_PersonalMap> {
  static const limit = 5;
  int page = 0;
  int? selected;
  bool showMap = true;
  late Future<Json> data = load();
  Future<Json> load() => widget.source.api.get('/search/map-stores');

  Widget tile(String id, {int? index, _Place? place}) {
    final count = widget.source.visits?[id];
    return Card(
      color: index != null && index == selected ? mint : null,
      child: ListTile(
        leading: index == null
            ? null
            : CircleAvatar(
                radius: 16,
                backgroundColor: forest,
                foregroundColor: Colors.white,
                child: Text('${index + 1}'),
              ),
        title: Text(place?.name ?? widget.source.names[id]!),
        subtitle: Text(
          [
            if (count != null) '방문 ${count}회',
            if (place != null) place.address else '지도에 표시할 위치 없음',
          ].join('\n'),
        ),
        trailing:
            index != selected &&
                place != null &&
                VisitAccess.of(context, widget.source.api) != null
            ? IconButton(
                tooltip: '이 식당 방문 기록하기',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => DiaryDestinations.of(context)!.leave(
                  context,
                  null,
                  store: {
                    'id': id,
                    'name': place.name,
                    'address': place.address,
                  },
                ),
              )
            : const Icon(Icons.chevron_right),
        onTap: () => openPublicStore(context, widget.source.api, id),
      ),
    );
  }

  Widget content(AsyncSnapshot<Json> snapshot) {
    final names = widget.source.names;
    final places = <String, _Place>{};
    final data = snapshot.data;
    if (data != null) {
      for (final store in objects(data['stores'])) {
        final id = store['id'];
        if (id is! String || !names.containsKey(id)) continue;
        final lat = store['lat'], lon = store['lon'];
        if (lat is! num ||
            lon is! num ||
            !(lat >= 32 && lat <= 39 && lon >= 124 && lon <= 132))
          continue;
        places[id] = (
          name: displayStoreName(store['name']),
          address: store['address'] as String,
          point: (lat: lat.toDouble(), lon: lon.toDouble()),
        );
      }
    }
    final mapped = names.keys.where(places.containsKey).toList();
    final missing = names.keys.where((id) => !places.containsKey(id)).toList();
    final visible = mapped.skip(page * limit).take(limit).toList();
    void change(int delta) => setState(() {
      page += delta;
      selected = null;
    });
    final map = showMap && hasNaverMap && visible.isNotEmpty;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.source.period case final period?)
          Text(friendlyDates(period)),
        if (snapshot.hasError) ...[
          const Text('지도 위치를 불러오지 못했어요. 식당 목록은 계속 볼 수 있어요.'),
          TextButton(
            onPressed: () => setState(() {
              this.data = load();
            }),
            child: const Text('위치 다시 불러오기'),
          ),
        ] else ...[
          Text(
            '전체 ${names.length}곳 · 위치 확인 ${mapped.length}곳',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (data?['truncated'] == true)
            const Text('위치 목록이 일부만 제공되어 지도에 빠진 식당이 있을 수 있어요.'),
          if (mapped.isEmpty)
            const Text('지도에 표시할 식당이 아직 없어요. 위치 검토가 끝난 영업 중 식당만 표시해요.'),
        ],
        if (mapped.isNotEmpty) ...[
          if (mapped.length > limit)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  tooltip: '이전 식당',
                  onPressed: page == 0 ? null : () => change(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text('${page + 1} / ${(mapped.length / limit).ceil()} · 5곳씩'),
                IconButton(
                  tooltip: '다음 식당',
                  onPressed: (page + 1) * limit >= mapped.length
                      ? null
                      : () => change(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          if (hasNaverMap)
            TextButton(
              onPressed: () => setState(() {
                showMap = !showMap;
                selected = null;
              }),
              child: Text(map ? '목록만 보기' : '지도 보기'),
            )
          else
            const Text('이 환경에서는 목록으로 확인할 수 있어요.'),
          if (map) ...[
            naverFrame(
              [for (final id in visible) places[id]!.point],
              names: [for (final id in visible) places[id]!.name],
              onSelect: (i) => setState(() => selected = i),
            ),
            if (selected case final i?)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  tile(visible[i], index: i, place: places[visible[i]]),
                  if (VisitAccess.of(context, widget.source.api) != null)
                    FilledButton.icon(
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('여기서 방문 기록하기'),
                      onPressed: () => DiaryDestinations.of(context)!.leave(
                        context,
                        null,
                        store: {
                          'id': visible[i],
                          'name': places[visible[i]]!.name,
                          'address': places[visible[i]]!.address,
                        },
                      ),
                    ),
                ],
              )
            else
              const Text('지도 번호를 누르면 해당 식당이 맨 위에 표시돼요.'),
          ],
          for (final (i, id) in visible.indexed)
            if (i != selected) tile(id, index: i, place: places[id]),
        ],
        if (missing.isNotEmpty) ...[
          if (mapped.isNotEmpty)
            Text(
              '지도에 없는 식당 ${missing.length}곳',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          for (final id in missing) tile(id),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    bottomNavigationBar: const DetailNavigation(),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: FutureBuilder<Json>(
            future: data,
            builder: (_, snapshot) =>
                snapshot.connectionState == ConnectionState.done
                ? content(snapshot)
                : const Center(child: CircularProgressIndicator()),
          ),
        ),
      ),
    ),
  );
}
