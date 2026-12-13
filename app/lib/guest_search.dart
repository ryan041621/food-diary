import 'diary_style.dart';
import 'won.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'public_store.dart';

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
              decoration: const InputDecoration(labelText: '식당 이름, 주소 또는 메뉴'),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => search(),
              onChanged: (_) => setState(() {
                error = null;
                limited = false;
                stores = null;
              }),
            ),
            FilledButton(
              onPressed: busy || query.text.trim().isEmpty ? null : search,
              child: const Text('검색'),
            ),
            const SizedBox(height: 16),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Text(error!)
            else if (limited)
              const Text(
                '현재는 검색어와 일치하는 최신 공개 리뷰 20건에 나온 식당만 보여요. 전체 식당과 가격은 로그인 후 검색할 수 있어요.',
              ),
            if (stores?.isEmpty == true)
              const Text('검색 결과가 없어요. 다른 검색어를 입력해 보세요.'),
            for (final store in stores ?? <Json>[])
              ListTile(
                title: Text(store['name'] as String),
                subtitle: Text(
                  [
                    store['address'],
                    store['menu'],
                    if (store['price'] != null) "${won(store['price'])}",
                  ].whereType<String>().join(' · '),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    openPublicStore(context, widget.api, store['id'] as String),
              ),
          ],
        ),
      ),
    ),
  );
}
