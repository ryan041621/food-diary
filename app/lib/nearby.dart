import 'diary_navigation.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'naver_frame_stub.dart'
    if (dart.library.js_interop) 'naver_frame_web.dart';
import 'naver_map.dart';
import 'page_layout.dart';
import 'diary_style.dart';
import 'naver_search.dart';
import 'store_position.dart';
import 'store_position_stub.dart'
    if (dart.library.js_interop) 'store_position_web.dart';

class NearbyButton extends StatelessWidget {
  const NearbyButton({
    super.key,
    required this.api,
    required this.onPick,
    this.guest = false,
    this.onRegister,
  });
  final DiaryApi api;
  final ValueChanged<RegistrationRequest>? onRegister;
  final bool guest;
  final ValueChanged<Json>? onPick;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.my_location),
    label: const Text('내 주변 식당 찾기'),
    onPressed: onPick == null
        ? null
        : () async {
            final store = await Navigator.push<Json>(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    Nearby(api: api, guest: guest, onRegister: onRegister),
              ),
            );
            if (context.mounted && store != null) onPick?.call(store);
          },
  );
}

class Nearby extends StatefulWidget {
  const Nearby({
    super.key,
    required this.api,
    this.guest = false,
    this.onRegister,
    this.locate,
  });
  final DiaryApi api;
  final ValueChanged<RegistrationRequest>? onRegister;
  final bool guest;
  final Future<StorePosition?> Function()? locate;
  @override
  State<Nearby> createState() => _NearbyState();
}

typedef _Match = ({Json store, MapPoint point, double meters});

class _NearbyState extends State<Nearby> {
  int? selected;
  int radius = 1000, page = 0;
  bool busy = false, showMap = false, truncated = false;
  String? error;
  bool keywordError = false;
  List<_Match>? results;
  final query = TextEditingController();

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> search() async {
    setState(() {
      busy = true;
      error = null;
      results = null;
      page = 0;
      selected = null;
      showMap = false;
    });
    StorePosition? here;
    try {
      here = await (widget.locate ?? locateStore)();
    } catch (_) {
      here = null;
    }
    if (!mounted) return;
    if (here == null ||
        !(here.latitude.abs() <= 90 && here.longitude.abs() <= 180)) {
      setState(() {
        busy = false;
        error = '위치를 확인할 수 없어요. ${kIsWeb ? '브라우저' : '앱의'} 위치 권한을 확인하거나 동네 이름으로 검색해 주세요.';
      });
      return;
    }
    try {
      final data = await widget.api.get('/search/map-stores');
      if (!mounted) return;
      final matches = <_Match>[];
      for (final store in objects(data['stores'])) {
        final point = (
          lat: (store['lat'] as num).toDouble(),
          lon: (store['lon'] as num).toDouble(),
        );
        matches.add((
          store: store,
          point: point,
          meters: distanceMeters(here, point),
        ));
      }
      matches.sort((a, b) => a.meters.compareTo(b.meters));
      setState(() {
        results = matches;
        truncated = data['truncated'] == true;
        busy = false;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          busy = false;
          error = '주변 식당 목록을 불러오지 못했어요. 잠시 후 다시 시도해 주세요.';
        });
    }
  }

  Future<void> keyword() async {
    final term = query.text.trim();
    if (term.isEmpty) {
      setState(() => keywordError = true);
      return;
    }
    final register = await Navigator.push<RegistrationRequest>(
      context,
      MaterialPageRoute<RegistrationRequest>(
        builder: (_) => NaverSearch(
          api: widget.api,
          query: term,
          canRegister: !widget.guest && widget.onRegister != null,
        ),
      ),
    );
    if (mounted && register != null) {
      final openForm = widget.onRegister;
      Navigator.pop(context);
      openForm?.call(register);
    }
  }

  @override
  Widget build(BuildContext context) {
    final within =
        results?.where((m) => m.meters <= radius).toList() ?? <_Match>[];
    final visible = within.skip(page * 5).take(5).toList();
    // The smallest wider radius that actually holds something.
    final wider = [500, 1000, 3000, 5000]
        .where((r) => r > radius)
        .map((r) => (r, results?.where((m) => m.meters <= r).length ?? 0))
        .where((r) => r.$2 > 0)
        .firstOrNull;
    return Scaffold(
      bottomNavigationBar: const DetailNavigation(),
      appBar: AppBar(title: const Text('내 주변 식당 찾기')),
      body: SafeArea(
        child: PageWidth(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle(Icons.my_location, '내 위치에서 찾기'),
                const Text('푸드다이어리에서 위치를 확인한 식당만 찾아요. 현재 위치는 기기에서만 사용해요.'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final r in [500, 1000, 3000, 5000])
                      ChoiceChip(
                        label: Text(r == 500 ? '500m' : '${r ~/ 1000}km'),
                        selected: radius == r,
                        onSelected: (_) => setState(() {
                          selected = null;
                          radius = r;
                          page = 0;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: busy ? null : search,
                  child: Text(
                    busy
                        ? '찾는 중…'
                        : results == null
                        ? '현재 위치로 찾기'
                        : '현재 위치 갱신',
                  ),
                ),
                if (error != null || results != null)
                  const SizedBox(height: 12),
                if (error != null) Text(error!),
                if (results != null) ...[
                  if (truncated)
                    const Text('등록 식당 중 1,000곳만 비교했어요. 더 가까운 식당이 빠질 수 있어요.'),
                  if (visible.isEmpty) ...[
                    Text(
                      wider == null
                          ? '5km 안에 확인된 식당이 없어요. 동네 이름으로 검색해 보세요.'
                          : '반경 안에 확인된 식당이 없어요.',
                    ),
                    if (wider != null) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.zoom_out_map, size: 19),
                        onPressed: () => setState(() {
                          radius = wider.$1;
                          page = 0;
                        }),
                        label: Text(
                          '${wider.$1 ~/ 1000}km로 넓히기 · ${wider.$2}곳',
                        ),
                      ),
                    ],
                  ] else ...[
                    Text('반경 안 ${within.length}곳 · 직선거리순'),
                    const SizedBox(height: 8),
                    if (hasNaverMap)
                      OutlinedButton(
                        onPressed: () => setState(() {
                          selected = null;
                          showMap = !showMap;
                        }),
                        child: Text(showMap ? '목록만 보기' : '네이버 지도로 보기'),
                      ),
                    if (showMap)
                      naverFrame(
                        [for (final m in visible) m.point],
                        onSelect: (i) => setState(() => selected = i),
                        names: [
                          for (final m in visible) m.store['name'] as String,
                        ],
                      ),
                    if (showMap &&
                        selected != null &&
                        selected! < visible.length)
                      Card(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                "${selected! + 1} · ${visible[selected!].store['name']}",
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Text(
                                visible[selected!].store['address'] as String,
                              ),
                              const SizedBox(height: 10),
                              FilledButton(
                                onPressed: () => Navigator.pop(context, {
                                  for (final k in ['id', 'name', 'address'])
                                    k: visible[selected!].store[k],
                                }),
                                child: Text(
                                  widget.guest ? '식당 정보 보기' : '여기서 방문 기록하기',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    for (final (i, m) in visible.indexed)
                      if (i != selected)
                        Card(
                          child: ListTile(
                            leading: CircleAvatar(child: Text('${i + 1}')),
                            title: Text(m.store['name'] as String),
                            subtitle: Text(
                              '${m.store['address']}\n${formatDistance(m.meters)} · ${widget.guest ? '식당 정보 보기' : '방문할 식당 선택'}',
                            ),
                            onTap: () => Navigator.pop(context, {
                              for (final k in ['id', 'name', 'address'])
                                k: m.store[k],
                            }),
                          ),
                        ),
                    if (within.length > 5)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            tooltip: '이전 식당',
                            onPressed: page == 0
                                ? null
                                : () => setState(() {
                                    selected = null;
                                    page--;
                                  }),
                            icon: const Icon(Icons.chevron_left),
                          ),
                          Text('${page + 1} / ${(within.length + 4) ~/ 5}'),
                          IconButton(
                            tooltip: '다음 식당',
                            onPressed: (page + 1) * 5 >= within.length
                                ? null
                                : () => setState(() {
                                    selected = null;
                                    page++;
                                  }),
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                  ],
                ],
                const Divider(height: 36),
                if (widget.api.naverEnabled) ...[
                  const SectionTitle(Icons.travel_explore, '동네 이름으로 찾기'),
                  TextField(
                    controller: query,
                    maxLength: 120,
                    buildCounter: lateCounter,
                    onChanged: (_) {
                      if (keywordError) setState(() => keywordError = false);
                    },
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => keyword(),
                    decoration: InputDecoration(
                      labelText: '동네와 음식 이름',
                      hintText: '예) 독산동 맛집',
                      errorText: keywordError ? '동네나 음식 이름을 입력해 주세요' : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: keyword,
                    child: const Text('네이버 지역 검색'),
                  ),
                ],
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('등록 식당 검색으로 돌아가기'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
