import 'won.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';

String? sharedStoreId(Uri uri) {
  final id = uri.queryParameters['store'];
  if (uri.queryParameters.length != 1 ||
      id == null ||
      !RegExp(
        r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
        caseSensitive: false,
      ).hasMatch(id))
    return null;
  return id;
}

void openPublicStore(BuildContext context, DiaryApi api, String id) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => PublicStore(api: api, id: id),
    ),
  );
}

class PublicStore extends StatefulWidget {
  const PublicStore({super.key, required this.api, required this.id});
  final DiaryApi api;
  final String id;
  @override
  State<PublicStore> createState() => _PublicStoreState();
}

class _PublicStoreState extends State<PublicStore> {
  bool byPrice = false;
  String search = '';
  Future<Json> load() => widget.api.get('/stores/${widget.id}');
  late Future<Json> details = load();

  String rating(dynamic value) =>
      value is num ? '★ ${value.toStringAsFixed(1)}' : '평점 없음';

  Future<void> share(String id) async {
    final url = Uri.parse(widget.api.origin.origin)
        .replace(path: '/', queryParameters: {'store': id})
        .toString();
    try {
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('식당 링크를 복사했어요.')));
    } catch (_) {
      if (mounted)
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('링크를 직접 복사해 주세요'),
            content: SelectableText(url),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('닫기'),
              ),
            ],
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('식당 정보')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: FutureBuilder<Json>(
          future: details,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done)
              return const CircularProgressIndicator();
            if (snapshot.hasError) {
              final error = snapshot.error;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    error is ApiFailure && error.status == 404
                        ? '영업 중인 식당을 찾을 수 없어요.'
                        : '식당 정보를 불러오지 못했어요.',
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      details = load();
                    }),
                    child: const Text('다시 시도'),
                  ),
                ],
              );
            }
            final store = snapshot.data!['store'] as Json;
            final all = objects(snapshot.data!['menus']);
            final menus = all
                .where(
                  (m) => (m['name'] as String).toLowerCase().contains(search),
                )
                .toList();
            if (byPrice)
              menus.sort(
                (a, b) => ((a['priceKrw'] as int?) ?? 2147483648).compareTo(
                  (b['priceKrw'] as int?) ?? 2147483648,
                ),
              );
            final text = Theme.of(context).textTheme;
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(store['name'] as String, style: text.headlineSmall),
                SelectableText(store['address'] as String),
                const SizedBox(height: 12),
                Text(
                  "${rating(store['averageRating'])} · 공개 리뷰 ${store['reviewCount']}개",
                  style: text.titleMedium,
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => share(store['id'] as String),
                  icon: const Icon(Icons.link),
                  label: const Text('식당 링크 복사'),
                ),
                const Divider(height: 36),
                Text('메뉴', style: text.titleLarge),
                if (all.length >= 3) ...[
                  TextField(
                    decoration: const InputDecoration(labelText: '메뉴 검색'),
                    onChanged: (q) =>
                        setState(() => search = q.trim().toLowerCase()),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilterChip(
                      label: const Text('낮은 가격순'),
                      selected: byPrice,
                      onSelected: (v) => setState(() => byPrice = v),
                    ),
                  ),
                ],
                if (all.isNotEmpty && menus.isEmpty)
                  const Text('검색 결과가 없어요.')
                else if (menus.isEmpty)
                  const Text('아직 등록된 메뉴가 없어요.')
                else
                  const Text('최근 등록 가격은 실제 판매가와 다를 수 있어요.'),
                for (final menu in menus)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(menu['name'] as String),
                    subtitle: Text(
                      [
                        menu['priceKrw'] == null
                            ? '가격 미등록'
                            : "${won(menu['priceKrw'])}",
                        rating(menu['averageRating']),
                      ].join(' · '),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
