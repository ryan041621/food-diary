import 'diary_style.dart';
import 'diary_panels.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'naver_map.dart';
import 'public_store.dart';
import 'naver_search.dart';
import 'naver_result.dart';
import 'nearby.dart';

class GuestSearch extends StatefulWidget {
  const GuestSearch({super.key, required this.api});
  final DiaryApi api;
  @override
  State<GuestSearch> createState() => _GuestSearchState();
}

class _GuestSearchState extends State<GuestSearch> {
  final query = TextEditingController();
  bool busy = false;
  bool limited = false;
  String? error;
  List<Json>? stores;
  Future<List<Json>>? naver;

  Future<List<Json>> loadNaver(String term) async => objects(
    (await widget.api.get('/search/naver?q=${Uri.encodeQueryComponent(term)}'))['items'],
  );

  void openNaver(String term) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => NaverSearch(api: widget.api, query: term),
    ),
  );

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> search() async {
    if (busy) return;
    final term = query.text.trim();
    if (term.isEmpty) return;
    final params = Uri(queryParameters: {'q': term}).query;
    setState(() {
      busy = true;
      limited = false;
      stores = null;
      naver = null;
      error = null;
    });
    try {
      try {
        stores = objects((await widget.api.get('/search?$params'))['stores']);
      } on ApiFailure catch (e) {
        if (e.code != 'GUEST_SEARCH_PENDING' || !mounted) rethrow;
        limited = true;
        final items = objects((await widget.api.get('/feed?$params'))['items']);
        final seen = <String>{};
        stores = [
          for (final item in items)
            if (seen.add(item['storeId'] as String))
              {
                'id': item['storeId'],
                'name': item['storeName'],
                'menu': item['menuName'],
              },
        ];
      }
    } catch (e) {
      error = e is ApiFailure ? e.message : '검색하지 못했어요. 다시 시도해 주세요.';
    } finally {
      if (mounted)
        setState(() {
          busy = false;
          // Registered stores come first; with none, show Naver results here
          // instead of hiding them behind another link.
          if (error == null &&
              stores?.isEmpty == true &&
              widget.api.naverEnabled) {
            naver = loadNaver(term);
          }
        });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('식당 찾기')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (stores == null && error == null && !busy)
              const Padding(
                padding: EdgeInsets.only(bottom: 18),
                child: Column(
                  children: [
                    MealArt(110),
                    SizedBox(height: 10),
                    Text(
                      '어떤 음식을 찾으세요?',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 20,
                      ),
                    ),
                  ],
                ),
              ),
            TextField(
              controller: query,
              enabled: !busy,
              maxLength: 120,
              decoration: InputDecoration(
                labelText: '식당 이름, 주소 또는 메뉴',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: query.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '검색 지우기',
                        icon: const Icon(Icons.clear),
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                query.clear();
                                stores = null;
                                naver = null;
                                limited = false;
                                error = null;
                              }),
                      ),
              ),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => search(),
              onChanged: (_) => setState(() {
                error = null;
                limited = false;
                stores = null;
                naver = null;
              }),
            ),
            FilledButton(
              onPressed: busy || query.text.trim().isEmpty ? null : search,
              child: const Text('검색'),
            ),
            NearbyButton(
              api: widget.api,
              guest: true,
              onPick: busy
                  ? null
                  : (store) => openPublicStore(
                      context,
                      widget.api,
                      store['id'] as String,
                    ),
            ),
            const SizedBox(height: 16),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Text(error!)
            else if (limited)
              const Text(
                '현재는 검색어와 일치하는 최신 공개 리뷰 20건에 나온 식당만 보여요. 전체 식당과 가격은 로그인 후 검색할 수 있어요.',
              ),
            if (!busy && stores != null && query.text.trim().isNotEmpty) ...[
              NaverMapButton(query.text),
              if (widget.api.naverEnabled)
                TextButton(
                  onPressed: () => openNaver(query.text.trim()),
                  child: Text(
                    naver == null
                        ? '네이버 지역 검색에서 따로 보기'
                        : '네이버 지역 검색 전체 보기 · 지도',
                  ),
                ),
            ],
            if (stores?.isEmpty == true && naver == null)
              const Text('검색 결과가 없어요. 다른 검색어를 입력해 보세요.'),
            if (stores?.isEmpty == true && naver != null)
              FutureBuilder<List<Json>>(
                future: naver,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Text(
                      '푸드다이어리에 등록된 식당이 없어요. 네이버 지역 검색도 지금은 사용할 수 없어요.',
                    );
                  }
                  if (!snapshot.hasData) return const LinearProgressIndicator();
                  final items = snapshot.requireData;
                  if (items.isEmpty) {
                    return const Text('검색 결과가 없어요. 다른 검색어를 입력해 보세요.');
                  }
                  final term = query.text.trim();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('푸드다이어리에 등록된 식당은 없어요. 네이버 지역 검색 결과예요.'),
                      SectionTitle(
                        Icons.travel_explore,
                        '네이버 검색 결과 ${items.length}곳',
                      ),
                      for (final item in items)
                        Card(
                          child: ListTile(
                            title: Text(naverText(item, 'title')),
                            subtitle: Text(
                              [
                                naverText(item, 'category'),
                                [
                                  for (final k in ['roadAddress', 'address'])
                                    naverText(item, k),
                                ].firstWhere(
                                  (s) => s.isNotEmpty,
                                  orElse: () => '',
                                ),
                              ].where((s) => s.isNotEmpty).join('\n'),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => openNaver(term),
                          ),
                        ),
                    ],
                  );
                },
              ),
            if (stores?.isNotEmpty == true)
              SectionTitle(Icons.place_outlined, '검색 결과 ${stores!.length}곳'),
            for (final store in stores ?? <Json>[])
              StoreResult(
                store,
                onTap: () =>
                    openPublicStore(context, widget.api, store['id'] as String),
              ),
          ],
        ),
      ),
    ),
  );
}
