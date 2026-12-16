import 'store_visits.dart';
import 'diary_navigation.dart';
import 'diary_style.dart';
import 'won.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'naver_map.dart';
import 'store_directions.dart';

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

  bool updating = false;
  Future<void> favorite(VisitAccess member, String id, bool saved) async {
    if (updating) return;
    if (saved) {
      final remove = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('즐겨찾기를 해제할까요?'),
          content: const Text('분류와 태그, 개인 메모가 삭제돼요. 방문 기록은 유지돼요.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('해제'),
            ),
          ],
        ),
      );
      if (!mounted || remove != true) return;
    }
    setState(() => updating = true);
    try {
      await member.favorite(id, !saved);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('즐겨찾기를 변경하지 못했어요. 다시 시도해 주세요.')),
        );
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  Future<void> share(String id, {String? address}) async {
    final url = Uri.parse(widget.api.origin.origin)
        .replace(path: '/', queryParameters: {'store': id})
        .toString();
    try {
      await Clipboard.setData(ClipboardData(text: address ?? url));
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(address == null ? '식당 링크를 복사했어요.' : '주소를 복사했어요.'),
          ),
        );
    } catch (_) {
      if (mounted)
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(address == null ? '링크를 직접 복사해 주세요' : '주소를 직접 복사해 주세요'),
            content: SelectableText(address ?? url),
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
    bottomNavigationBar: DetailNavigation(busy: updating),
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
            final member = VisitAccess.of(context, widget.api);
            bool? saved;
            try {
              saved = member?.saved(store['id'] as String);
            } catch (_) {}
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
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: forest,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.storefront_outlined, color: apricot),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              displayStoreName(store['name']),
                              style: text.headlineSmall?.copyWith(
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SelectableText(
                        store['address'] as String,
                        style: const TextStyle(color: Colors.white),
                      ),
                      Wrap(
                        children: [
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () => share(
                              store['id'] as String,
                              address: store['address'] as String,
                            ),
                            icon: const Icon(Icons.copy_outlined),
                            label: const Text('주소 복사'),
                          ),
                          if (member != null && saved != null)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                              ),
                              icon: Icon(
                                saved ? Icons.star : Icons.star_border,
                                color: apricot,
                              ),
                              label: Text(saved ? '즐겨찾기 해제' : '즐겨찾기 추가'),
                              onPressed: updating
                                  ? null
                                  : () => favorite(
                                      member,
                                      store['id'] as String,
                                      saved!,
                                    ),
                            ),
                        ],
                      ),
                      const Divider(color: Colors.white24, height: 24),
                      Text(
                        "${rating(store['averageRating'])} · 공개 리뷰 ${store['reviewCount']}개",
                        style: text.titleMedium?.copyWith(color: apricot),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (member != null) ...[
                  FilledButton.icon(
                    onPressed: updating
                        ? null
                        : () =>
                              DiaryDestinations.of(context)!
                                  .leave(context, null, store: store),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('이 식당 방문 기록하기'),
                  ),
                  StoreVisits(access: member, id: store['id'] as String),
                ],
                StoreDirections(api: widget.api, id: store['id'] as String),
                NaverMapButton(store['name'] as String),
                OutlinedButton.icon(
                  onPressed: () => share(store['id'] as String),
                  icon: const Icon(Icons.link),
                  label: const Text('식당 링크 복사'),
                ),
                SectionTitle(Icons.restaurant_menu, '메뉴 ${all.length}개'),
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
                  Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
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
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
