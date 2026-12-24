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

  bool directions = false;

  Widget quick(IconData icon, String label, VoidCallback? action) => Expanded(
    child: Material(
      color: const Color(0xffedf4eb),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: action,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
          child: Column(
            children: [
              Icon(icon, size: 22, color: forest),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget body(Json data, VisitAccess? member) {
    final store = data['store'] as Json;
    final all = objects(data['menus']);
    final menus = all
        .where((m) => (m['name'] as String).toLowerCase().contains(search))
        .toList();
    if (byPrice)
      menus.sort(
        (a, b) => ((a['priceKrw'] as int?) ?? 2147483648).compareTo(
          (b['priceKrw'] as int?) ?? 2147483648,
        ),
      );
    final text = Theme.of(context).textTheme;
    final map = naverMapUri(store['name'] as String);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        Text(
          displayStoreName(store['name']),
          style: text.headlineSmall?.copyWith(fontSize: 28),
        ),
        Row(
          children: [
            Flexible(
              child: SelectableText(
                store['address'] as String,
                style: const TextStyle(color: muted, fontSize: 15),
              ),
            ),
            IconButton(
              tooltip: '주소 복사',
              icon: const Icon(Icons.copy_outlined, size: 19),
              onPressed: () => share(
                store['id'] as String,
                address: store['address'] as String,
              ),
            ),
          ],
        ),
        Text(
          "${rating(store['averageRating'])} · 공개 리뷰 ${store['reviewCount']}개",
          style: text.titleMedium,
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            quick(
              Icons.directions_outlined,
              '길찾기',
              () => setState(() => directions = !directions),
            ),
            const SizedBox(width: 8),
            if (map != null) ...[
              quick(
                Icons.map_outlined,
                '네이버 지도',
                () => openNaverMap(context, map),
              ),
              const SizedBox(width: 8),
            ],
            quick(Icons.share_outlined, '링크 복사', () => share(store['id'] as String)),
          ],
        ),
        if (directions)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: StoreDirections(
              api: widget.api,
              id: store['id'] as String,
              open: true,
            ),
          ),
        const SizedBox(height: 14),
        if (member != null)
          StoreVisits(access: member, id: store['id'] as String),
        const SizedBox(height: 18),
        Text('메뉴 ${all.length}개', style: text.titleLarge),
        if (all.length >= 6) ...[
          const SizedBox(height: 10),
          TextField(
            decoration: const InputDecoration(labelText: '메뉴 검색'),
            onChanged: (q) => setState(() => search = q.trim().toLowerCase()),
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
        const SizedBox(height: 4),
        if (all.isNotEmpty && menus.isEmpty)
          const Text('검색 결과가 없어요.')
        else if (menus.isEmpty)
          const Text('아직 등록된 메뉴가 없어요.'),
        for (final menu in menus) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(menu['name'] as String, style: text.titleMedium),
                      Text(
                        rating(menu['averageRating']),
                        style: const TextStyle(color: Color(0xff8a5200)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  menu['priceKrw'] == null ? '가격 미등록' : won(menu['priceKrw']),
                  style: text.titleMedium,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
        ],
        if (menus.isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              '최근 등록 가격은 실제 판매가와 다를 수 있어요.',
              style: TextStyle(color: muted),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: details,
    builder: (context, snapshot) {
      final done = snapshot.connectionState == ConnectionState.done;
      final data = done && !snapshot.hasError ? snapshot.data : null;
      final store = data?['store'] as Json?;
      final member = VisitAccess.of(context, widget.api);
      bool? saved;
      try {
        if (store != null) saved = member?.saved(store['id'] as String);
      } catch (_) {}
      final error = snapshot.error;
      return Scaffold(
        appBar: AppBar(
          title: const Text('식당 정보'),
          actions: [
            if (store != null && member != null && saved != null)
              IconButton(
                tooltip: saved ? '즐겨찾기 해제' : '즐겨찾기 추가',
                icon: Icon(
                  saved ? Icons.star : Icons.star_border,
                  color: saved ? const Color(0xffc17a00) : ink,
                ),
                onPressed: updating
                    ? null
                    : () => favorite(member, store['id'] as String, saved!),
              ),
          ],
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (store != null && member != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: updating
                          ? null
                          : () => DiaryDestinations.of(context)!
                                .leave(context, null, store: store),
                      icon: const Icon(Icons.add),
                      label: const Text('여기서 먹었어요'),
                    ),
                  ),
                ),
              ),
            DetailNavigation(busy: updating),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: !done
                ? const CircularProgressIndicator()
                : data == null
                ? Column(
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
                  )
                : body(data, member),
          ),
        ),
      );
    },
  );
}
