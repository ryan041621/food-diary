import 'date_label.dart';
import 'page_layout.dart';
import 'personal_map.dart';
import 'diary_navigation.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'won.dart';

class RestaurantHistory extends StatefulWidget {
  const RestaurantHistory({
    super.key,
    required this.api,
    required this.month,
    required this.visits,
    required this.history,
  });
  final DiaryApi api;
  final String month;
  final List<Json> visits, history;
  @override
  State<RestaurantHistory> createState() => _RestaurantHistoryState();
}

class _RestaurantHistoryState extends State<RestaurantHistory> {
  late final rows = [...widget.visits];
  late final earlier =
      widget.history
          .map((m) => m['month'] as String)
          .where((m) => m.compareTo(widget.month) < 0)
          .toSet()
          .toList()
        ..sort((a, b) => b.compareTo(a));
  int cursor = 0;
  String term = '';
  bool loading = false, failed = false, frequent = false;
  String? choosing;
  final details = <String, Future<Json>>{};

  Future<void> more() async {
    if (loading) return;
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      // Commit one month at a time so retry resumes at the failed month.
      for (int i = 0; i < 3 && cursor < earlier.length; i++) {
        final result = await widget.api.get('/visits?month=${earlier[cursor]}');
        if (!mounted) return;
        final batch = objects(result['items']).toList();
        setState(() {
          rows.addAll(batch);
          cursor++;
        });
      }
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> select(String id) async {
    if (choosing != null) return;
    setState(() => choosing = id);
    try {
      final result = await widget.api.get('/stores/$id');
      if (!mounted) return;
      final store = result['store'] as Json;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(store['name'] as String),
          content: Text(
            "${store['address']}\n\n오늘 날짜로 새 방문을 준비할까요? 입력 중인 결제액은 비워지고, 홈에서 저장을 눌러야 기록돼요.",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('오늘 방문 준비'),
            ),
          ],
        ),
      );
      if (mounted && ok == true) Navigator.pop(context, store);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is ApiFailure && e.status == 404
                  ? '영업 중인 식당을 찾을 수 없어요. 지난 기록은 그대로 남아 있어요.'
                  : '식당 정보를 불러오지 못했어요. 다시 시도해 주세요.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => choosing = null);
    }
  }

  Widget visit(Json row) {
    final id = row['id'] as String;
    final reviews = objects(row['reviews'] ?? []);
    return ExpansionTile(
      key: ValueKey(id),
      title: Text(
        "${dayLabel(row['recordedDate'] as String)} · ${paymentLabel(row['paidKrw'])}",
      ),
      subtitle: Text(
        [
          '개인 메모 보기',
          for (final r in reviews) "${r['menuName']} ★${r['stars']}",
        ].join(' · '),
      ),
      children: [
        Builder(
          builder: (_) => FutureBuilder<Json>(
            future: details.putIfAbsent(
              id,
              () => widget.api.get('/visits/$id'),
            ),
            builder: (_, s) {
              if (s.hasError)
                return TextButton(
                  onPressed: () => setState(() {
                    details.remove(id);
                  }),
                  child: const Text('메모 다시 불러오기'),
                );
              if (!s.hasData) return const LinearProgressIndicator();
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  s.requireData['privateNote'] as String? ?? '개인 메모가 없어요.',
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Json>>{};
    for (final row in rows) {
      (groups[row['storeId'] as String] ??= []).add(row);
    }
    final stores = groups.entries
        .where(
          (e) => e.value.any(
            (v) =>
                (v['storeName'] as String).toLowerCase().contains(term) ||
                objects(v['reviews'] ?? []).any(
                  (r) => (r['menuName'] as String).toLowerCase().contains(term),
                ),
          ),
        )
        .toList();
    // Calendar pages arrive newest first.
    if (frequent)
      stores.sort((a, b) {
        final diff = b.value.length.compareTo(a.value.length);
        return diff != 0
            ? diff
            : (b.value.first['recordedDate'] as String).compareTo(
                a.value.first['recordedDate'] as String,
              );
      });
    return Scaffold(
      bottomNavigationBar: const DetailNavigation(),
      appBar: AppBar(title: const Text('식당별 방문 기록')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: spaced([
                Text(
                  "${friendlyDates(cursor == 0 ? widget.month : '${earlier[cursor - 1]} ~ ${widget.month}')} · 식당 ${groups.length}곳 · 방문 ${rows.length}건",
                ),
                if (loading)
                  const LinearProgressIndicator()
                else if (cursor < earlier.length)
                  OutlinedButton(
                    onPressed: more,
                    child: Text(
                      failed ? '이전 기록 다시 불러오기' : '이전 기록 더 보기 (최대 3개월씩)',
                    ),
                  ),
                TextField(
                  decoration: const InputDecoration(labelText: '불러온 식당·메뉴 검색'),
                  onChanged: (s) =>
                      setState(() => term = s.trim().toLowerCase()),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final f in [false, true])
                      ChoiceChip(
                        label: Text(f ? '방문 많은 순' : '최근 방문순'),
                        selected: frequent == f,
                        onSelected: (_) => setState(() => frequent = f),
                      ),
                  ],
                ),
                if (!loading)
                  PersonalMapButton(
                    api: widget.api,
                    period: cursor == 0
                        ? widget.month
                        : '${earlier[cursor - 1]} – ${widget.month}',
                    names: {
                      for (final e in stores)
                        e.key: e.value.first['storeName'] as String,
                    },
                    visits: {for (final e in stores) e.key: e.value.length},
                  ),
                if (stores.isEmpty) const Text('불러온 기록 중 일치하는 식당이 없어요.'),
                for (final entry in stores) restaurant(entry.key, entry.value),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget restaurant(String id, List<Json> visits) {
    final paid = visits.map((v) => v['paidKrw']).whereType<int>().toList();
    final sum = paid.fold<int>(0, (a, b) => a + b);
    return ExpansionTile(
      key: ValueKey(id),
      tilePadding: EdgeInsets.zero,
      title: Text(displayStoreName(visits.first['storeName'])),
      subtitle: Text(
        "최근 ${dayLabel(visits.first['recordedDate'] as String)} · ${visits.length}회\n${paid.isEmpty ? '결제액 미입력' : '합계 ${won(sum)} · 평균 ${won((sum / paid.length).round())}${paid.length < visits.length ? ' · 미입력 ${visits.length - paid.length}건' : ''}'}",
      ),
      children: [
        FilledButton(
          onPressed: choosing != null ? null : () => select(id),
          child: Text(choosing == id ? '식당 확인 중…' : '다시 방문 기록하기'),
        ),
        for (final row in visits) visit(row),
      ],
    );
  }
}
