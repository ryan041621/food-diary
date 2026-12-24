import 'date_label.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'diary_navigation.dart';
import 'diary_style.dart';
import 'food_photo.dart';
import 'won.dart';

// Use the authenticated monthly list, never the public name or the last
// twenty rows, which can omit store IDs. Advance only after a successful read.
class VisitMonths {
  VisitMonths(Iterable<String> source)
    : months =
          source
              .where((m) => RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(m))
              .toSet()
              .toList()
            ..sort((a, b) => b.compareTo(a));
  final List<String> months;
  final rows = <Json>[];
  int cursor = 0;
  bool get more => cursor < months.length;
  Future<void> load(DiaryApi api, bool Function() active) async {
    for (int i = 0; i < 3 && more && active(); i++) {
      final result = await api.get('/visits?month=${months[cursor]}');
      if (!active()) return;
      final batch = objects(result['items'])
          .where((v) => v['storeId'] is String)
          .toList();
      rows.addAll(batch);
      cursor++;
    }
  }
}

class _History extends StatefulWidget {
  const _History({required this.api, required this.months, required this.body});
  final DiaryApi api;
  final List<String> months;
  final Widget Function(List<Json>, bool) body;
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  late final records = VisitMonths(widget.months);
  bool busy = false, failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (busy) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      await records.load(widget.api, () => mounted);
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (records.cursor > 0 || !records.more) ...[
          if (records.more)
            Text(
              friendlyDates(
                '${records.months[records.cursor - 1]} – ${records.months.first} 기준',
              ),
            ),
          widget.body(records.rows, !records.more),
        ],
        if (busy)
          const LinearProgressIndicator()
        else if (failed)
          TextButton(onPressed: load, child: const Text('내 기록 다시 불러오기'))
        else if (records.more)
          TextButton(onPressed: load, child: const Text('이전 기록 더 보기')),
      ],
    );
  }
}

class StoreVisits extends StatelessWidget {
  const StoreVisits({super.key, required this.access, required this.id});
  final VisitAccess access;
  final String id;
  @override
  Widget build(BuildContext context) => Card(
    color: mint,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('나의 방문 기록', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          _History(
            api: access.api,
            months: access.months(),
            body: (rows, complete) {
              final visits = rows.where((v) => v['storeId'] == id).toList();
              if (visits.isEmpty)
                return Text(
                  complete ? '아직 방문 기록이 없어요.' : '조회한 기간에 방문 기록이 없어요.',
                );
              final paid = visits
                  .map((v) => v['paidKrw'])
                  .whereType<int>()
                  .toList();
              final reviews = [
                for (final v in visits)
                  for (final r in objects(v['reviews'] ?? []))
                    (date: v['recordedDate'], review: r),
              ];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '방문 ${visits.length}회 · 최근 ${dayLabel(visits.first["recordedDate"] as String)}',
                  ),
                  Text(
                    access.hideCosts()
                        ? '지출 가림'
                        : paid.isEmpty
                        ? '결제액 미입력'
                        : '${complete ? "누적" : "조회 기간"} 지출 ${won(paid.reduce((a, b) => a + b))}${paid.length < visits.length ? " · 미입력 ${visits.length - paid.length}건" : ""}',
                  ),
                  if (reviews.isNotEmpty)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text('내 메뉴와 사진 ${reviews.length}건'),
                      children: [
                        SizedBox(
                          height:
                              120 + MediaQuery.textScalerOf(context).scale(70),
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: reviews.length,
                            separatorBuilder: (_, i) =>
                                const SizedBox(width: 12),
                            itemBuilder: (context, i) {
                              final r = reviews[i].review;
                              return SizedBox(
                                width: 148,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (access.api.reviewsEnabled)
                                      if (r['foodUploadId']
                                          case final String photo)
                                        FoodPhoto(
                                          key: ValueKey(photo),
                                          api: access.api,
                                          id: photo,
                                          menuName: r['menuName'],
                                          height: 100,
                                          expandable: true,
                                        ),
                                    Text(
                                      r['menuName'] as String,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      '${dayLabel(reviews[i].date as String)} · ★ ${r["stars"]}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}

class FrequentStores extends StatefulWidget {
  const FrequentStores({
    super.key,
    required this.api,
    required this.months,
    this.middle,
    this.version = 0,
  });
  // A new number reads the visits again while the old list stays in place.
  final int version;
  // Shown between the restaurants and the photos, whatever loads.
  final Widget? middle;
  final DiaryApi api;
  final List<String> months;
  @override
  State<FrequentStores> createState() => _FrequentStoresState();
}

class _FrequentStoresState extends State<FrequentStores> {
  bool choosing = false;
  Future<void> choose(String id) async {
    if (choosing) return;
    setState(() => choosing = true);
    try {
      final store = (await widget.api.get('/stores/$id'))['store'] as Json;
      if (store['id'] != id) throw const FormatException();
      if (mounted && VisitAccess.of(context, widget.api) != null) {
        await DiaryDestinations.of(context)!.leave(context, null, store: store);
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('현재 영업 중인 식당 정보를 확인할 수 없어요.')),
        );
    } finally {
      if (mounted) setState(() => choosing = false);
    }
  }

  late VisitMonths records = VisitMonths(widget.months);
  bool loading = true, failed = false;

  @override
  void didUpdateWidget(FrequentStores oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.version != widget.version) load();
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final version = widget.version;
    final next = VisitMonths(widget.months);
    var error = false;
    try {
      await next.load(widget.api, () => mounted && version == widget.version);
    } catch (_) {
      error = true;
    }
    if (!mounted || version != widget.version) return;
    setState(() {
      loading = false;
      failed = error;
      if (!error || records.rows.isEmpty) records = next;
    });
  }

  Widget thumbnail(String? photo, String name, double size) => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: SizedBox(
      width: size,
      height: size,
      child: photo != null && widget.api.reviewsEnabled
          ? FoodPhoto(
              key: ValueKey(photo),
              api: widget.api,
              id: photo,
              menuName: name,
              height: size,
              thumbnail: true,
            )
          : const ColoredBox(
              color: mint,
              child: Icon(Icons.restaurant_outlined, color: forest, size: 22),
            ),
    ),
  );

  static String? photoOf(Json visit) => objects(visit['reviews'] ?? [])
      .map((r) => r['foodUploadId'])
      .whereType<String>()
      .firstOrNull;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [storeList(), ?widget.middle, photoStrip()],
  );

  Widget photoStrip() {
    final photos = [
      for (final visit in records.rows)
        for (final review in objects(visit['reviews'] ?? []))
          if (review['foodUploadId'] case final String id)
            (id: id, menu: review['menuName'] as String? ?? '음식'),
    ].take(4).toList();
    if (photos.isEmpty || !widget.api.reviewsEnabled)
      return const SizedBox.shrink();
    return Row(
      children: [
        for (var i = 0; i < 4; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: i >= photos.length
                ? const SizedBox.shrink()
                : ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: FoodPhoto(
                      key: ValueKey(photos[i].id),
                      api: widget.api,
                      id: photos[i].id,
                      menuName: photos[i].menu,
                      height: 92,
                      expandable: true,
                    ),
                  ),
          ),
        ],
      ],
    );
  }

  Widget storeList() {
    if (loading)
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: LinearProgressIndicator(semanticsLabel: '자주 가는 식당 불러오는 중'),
      );
    if (failed && records.rows.isEmpty)
      return TextButton(
        onPressed: () {
          setState(() {
            loading = true;
            failed = false;
          });
          load();
        },
        child: const Text('자주 가는 식당 다시 불러오기'),
      );
    final groups = <String, List<Json>>{};
    for (final row in records.rows) {
      (groups[row['storeId']] ??= []).add(row);
    }
    if (groups.isEmpty) return const SizedBox.shrink();
    final stores = groups.entries.toList()
      ..sort((a, b) {
        final cmp = b.value.length.compareTo(a.value.length);
        return cmp != 0
            ? cmp
            : (b.value.first['recordedDate'] as String).compareTo(
                a.value.first['recordedDate'],
              );
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 14),
        const Text(
          '자주 가는 식당',
          style: TextStyle(color: muted, fontWeight: FontWeight.w700),
        ),
        for (final (i, s) in stores.take(4).indexed) ...[
          if (i > 0) const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: thumbnail(
              s.value.map(photoOf).whereType<String>().firstOrNull,
              displayStoreName(s.value.first['storeName']),
              52,
            ),
            title: Text(
              displayStoreName(s.value.first['storeName']),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            subtitle: Text(
              '${s.value.length}번 방문 · ${recentLabel(s.value.first["recordedDate"] as String)}',
            ),
            trailing: const CircleAvatar(
              radius: 21,
              backgroundColor: mint,
              foregroundColor: forest,
              child: Icon(Icons.add, semanticLabel: '여기서 기록하기'),
            ),
            onTap: choosing ? null : () => choose(s.key),
          ),
        ],
      ],
    );
  }
}

class PastMenus extends StatelessWidget {
  const PastMenus({
    super.key,
    required this.access,
    required this.visit,
    required this.menus,
    required this.onPick,
  });
  final VisitAccess access;
  final Json visit;
  final List<Json> menus;
  final ValueChanged<String>? onPick;
  @override
  Widget build(BuildContext context) {
    final date = visit['recordedDate'] as String;
    final month = date.substring(0, 7);
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('이전 방문 메뉴 불러오기'),
      children: [
        _History(
          api: access.api,
          months: [
            month,
            ...access.months().where((m) => m.compareTo(month) < 0),
          ],
          body: (rows, complete) {
            final prior = <String, String>{};
            // Same-day visits arrive newest first. Skip newer visits and this visit.
            final current = rows.indexWhere((r) => r['id'] == visit['id']);
            for (final (i, row) in rows.indexed) {
              if (row['storeId'] != visit['storeId'] ||
                  row['id'] == visit['id'])
                continue;
              final day = row['recordedDate'] as String;
              if (day.compareTo(date) > 0 ||
                  day == date && (current < 0 || i <= current))
                continue;
              for (final review in objects(row['reviews'] ?? [])) {
                final name = review['menuName'] as String;
                if (menus.where((m) => m['name'] == name).length == 1)
                  prior.putIfAbsent(name, () => day);
              }
            }
            if (prior.isEmpty) return const Text('다시 선택할 수 있는 이전 메뉴가 없어요.');
            return Wrap(
              spacing: 6,
              children: [
                for (final e in prior.entries)
                  ActionChip(
                    label: Text('${e.key} · ${dayLabel(e.value)}'),
                    onPressed: onPick == null
                        ? null
                        : () => onPick!(
                            menus.singleWhere((m) => m['name'] == e.key)['id']
                                as String,
                          ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
