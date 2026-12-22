import 'diary_navigation.dart';
import 'registration_help.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'naver_map.dart';
import 'page_layout.dart';
import 'naver_frame_stub.dart'
    if (dart.library.js_interop) 'naver_frame_web.dart';
import 'store_position.dart';
import 'store_requests.dart';
import 'store_position_stub.dart'
    if (dart.library.js_interop) 'store_position_web.dart';
import 'naver_result.dart';

class RegistrationRequest {
  const RegistrationRequest(this.reference);
  final StoreReference? reference;
}

class NaverSearch extends StatefulWidget {
  const NaverSearch({
    super.key,
    required this.api,
    required this.query,
    this.locate,
    this.canRegister = false,
    this.useQueryAsName = false,
  });
  final Future<StorePosition?> Function()? locate;
  final DiaryApi api;
  final String query;
  final bool canRegister;
  final bool useQueryAsName;

  @override
  State<NaverSearch> createState() => _NaverSearchState();
}

class _NaverSearchState extends State<NaverSearch> {
  late final Future<Json> result = widget.api.get(
    '/search/naver?q=${Uri.encodeQueryComponent(widget.query)}',
  );

  int? selected;
  bool showMap = false, locating = false, denied = false;
  StorePosition? current;

  Future<void> measure() async {
    setState(() {
      locating = true;
      denied = false;
    });
    StorePosition? point;
    try {
      point = await (widget.locate ?? locateStore)();
    } catch (_) {
      point = null;
    }
    if (!mounted) return;
    setState(() {
      locating = false;
      denied =
          point == null ||
          !point.latitude.isFinite ||
          point.latitude.abs() > 90 ||
          !point.longitude.isFinite ||
          point.longitude.abs() > 180;
      current = denied ? null : point;
    });
  }

  // Only the user's own search term can seed a form, never a provider item.
  Widget registerButton([StoreReference? reference]) => OutlinedButton.icon(
    icon: const Icon(Icons.add),
    label: const Text('새 식당 등록'),
    onPressed: () {
      if (widget.api.reviewsEnabled && !widget.api.photoPilot) {
        Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => StoreRequests(
              api: widget.api,
              reference: reference,
              initialName: widget.useQueryAsName ? widget.query : '',
            ),
          ),
        );
      } else {
        Navigator.pop(context, RegistrationRequest(reference));
      }
    },
  );

  Widget row(Json item, int index, MapPoint? point) {
    String plain(String key) => naverText(item, key);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showMap) Text(point == null ? '좌표 없음' : '지도 ${index + 1}번'),
            Text(
              plain('title'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final field in [
              'category',
              'description',
              'roadAddress',
              'address',
              'telephone',
            ])
              if (plain(field).isNotEmpty) Text(plain(field)),
            if (point != null && current != null)
              Text('직선거리 ${distanceLabel(current!, point)}'),
            naverSourceLink('원본 링크', plain('link')),
            NaverMapButton(plain('title')),
            if (widget.canRegister)
              registerButton((
                title: plain('title'),
                address: plain('roadAddress').trim().isEmpty
                    ? plain('address')
                    : plain('roadAddress'),
                link: plain('link'),
              )),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: const DetailNavigation(),
    appBar: AppBar(title: const Text('네이버 지역 검색')),
    body: SafeArea(
      child: PageWidth(
        child: FutureBuilder<Json>(
          future: result,
          builder: (context, snapshot) {
            final items = snapshot.data == null
                ? <Json>[]
                : objects(snapshot.data!['items']);
            final points = items.map(naverPoint).toList();
            final limited =
                snapshot.error is ApiFailure &&
                (snapshot.error as ApiFailure).status == 429;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('“${widget.query}” · 출처 네이버 지역 검색'),
                NaverMapButton(widget.query),
                if (points.any((p) => p != null)) ...[
                  if (hasNaverMap)
                    OutlinedButton(
                      onPressed: () => setState(() {
                        selected = null;
                        showMap = !showMap;
                      }),
                      child: Text(showMap ? '목록만 보기' : '결과 지도 보기'),
                    ),
                  if (showMap)
                    naverFrame(
                      points,
                      onSelect: (i) => setState(() => selected = i),
                      names: [
                        for (final item in items) naverText(item, 'title'),
                      ],
                    ),
                  if (showMap && selected != null && selected! < items.length)
                    Card(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      child: ListTile(
                        title: Text(
                          "${selected! + 1} · ${naverText(items[selected!], 'title')}",
                        ),
                        subtitle: Text(
                          [
                            for (final k in ['roadAddress', 'address'])
                              naverText(items[selected!], k),
                          ].firstWhere((s) => s.isNotEmpty, orElse: () => ''),
                        ),
                      ),
                    ),
                  if (kIsWeb || widget.locate != null) ...[
                    TextButton.icon(
                      icon: const Icon(Icons.my_location),
                      onPressed: locating
                          ? null
                          : () => current == null
                                ? measure()
                                : setState(() => current = null),
                      label: Text(
                        locating
                            ? '위치 확인 중…'
                            : current == null
                            ? '내 위치에서 거리 보기'
                            : '거리 숨기기',
                      ),
                    ),
                    if (denied)
                      const Text('위치를 확인할 수 없어요. 위치 권한을 확인하고 다시 시도해 주세요.'),
                    const Text('현재 위치는 기기에서만 사용해요. 검색 결과의 순서는 그대로예요.'),
                  ],
                ],
                const SizedBox(height: 10),
                if (snapshot.hasError)
                  Text(limited ? '네이버 검색 한도에 도달했어요.' : '네이버 검색을 사용할 수 없어요.')
                else if (!snapshot.hasData)
                  const LinearProgressIndicator()
                else if (items.isEmpty)
                  const Text('네이버 지역 검색 결과가 없어요.')
                else
                  for (final (index, item) in items.indexed)
                    row(item, index, points[index]),
                const SizedBox(height: 14),
                if (widget.canRegister &&
                    items.isEmpty &&
                    (snapshot.hasError || snapshot.hasData))
                  registerButton(),
                OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('등록된 식당 목록으로 돌아가기'),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
