import 'date_label.dart';
import 'personal_map.dart';
import 'public_store.dart';
import 'monthly_budget.dart';
import 'favorite_details.dart';
import 'monthly_tastes.dart';
import 'diary_style.dart';
import 'restaurant_history.dart';
import 'spending_trend.dart';
import 'won.dart';

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'favorite_memory.dart' if (dart.library.js_interop) 'favorite_web.dart';

class SavedStores extends ChangeNotifier {
  SavedStores(String member)
    : key = 'food-diary.stores.${sha256.convert(utf8.encode(member))}';
  final String key;
  Set<String>? remote;
  Json? annotations;
  void accept(Json data) {
    remote = (data['ids'] as List).cast<String>().toSet();
    annotations = data['details'] as Json?;
    notifyListeners();
  }

  bool syncing = false;
  bool failed = false;
  Future<void> sync(DiaryApi api) async {
    if (syncing) return;
    syncing = true;
    failed = false;
    try {
      var data = await api.get('/me/favorites');
      Set<String> old;
      try {
        old = legacy();
      } catch (_) {
        old = {};
      }
      for (final id in old) {
        try {
          data = await api.put('/me/favorites', {'storeId': id, 'saved': true});
        } on ApiFailure catch (e) {
          if (e.status != 410) rethrow;
        }
      }
      accept(data);
      if (old.isNotEmpty) clear();
    } on ApiFailure catch (e) {
      failed = e.code != 'SYNC_PENDING';
    } catch (_) {
      failed = true;
    } finally {
      syncing = false;
    }
  }

  Future<void> change(DiaryApi api, String id, bool saved) async {
    if (syncing) return;
    if (failed) await sync(api);
    if (failed)
      throw const ApiFailure(503, 'SYNC_FAILED', '즐겨찾기 연결에 실패했어요. 다시 시도해 주세요.');
    if (remote == null) {
      if (read().contains(id) != saved) toggle(id);
      return;
    }
    syncing = true;
    try {
      final data = await api.put('/me/favorites', {
        'storeId': id,
        'saved': saved,
      });
      accept(data);
    } finally {
      syncing = false;
    }
  }

  Set<String> read() => remote ?? legacy();
  Set<String> legacy() {
    final saved = jsonDecode(readSaved(key) ?? '[]') as List;
    return saved
        .whereType<String>()
        .where(
          (id) =>
              RegExp(r'^[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$')
                  .hasMatch(id),
        )
        .toSet();
  }

  void clear() => writeSaved(key, null);
  void toggle(String id) {
    final ids = read();
    if (!ids.remove(id)) ids.add(id);
    writeSaved(key, ids.isEmpty ? null : jsonEncode(ids.toList()));
    notifyListeners();
  }
}

class DiaryHub extends StatefulWidget {
  const DiaryHub({
    super.key,
    this.navigation,
    required this.api,
    required this.saved,
    required this.favorites,
    this.months = const [],
  });
  final Widget? navigation;
  final DiaryApi api;
  final SavedStores saved;
  final bool favorites;
  final List<Json> months;
  @override
  State<DiaryHub> createState() => _DiaryHubState();
}

class _DiaryHubState extends State<DiaryHub> {
  late final current = DateTime.parse(
    '${koreanDate(DateTime.now()).substring(0, 7)}-01',
  );
  late DateTime month = current;
  Future<Json>? records;
  bool showAllStores = false;
  final trialBudgets = <String, Json>{};
  final details = <String, Future<Json>>{};
  String get label => month.toIso8601String().substring(0, 7);
  void move(int delta) => setState(() {
    month = DateTime(month.year, month.month + delta);
    showAllStores = false;
    records = null;
  });

  Widget favorites() {
    final List<String> ids;
    try {
      ids = widget.saved.read().toList().reversed.toList();
    } catch (_) {
      return const Center(child: Text('브라우저 저장소를 확인해 주세요.'));
    }
    if (widget.saved.annotations != null &&
        !widget.saved.failed &&
        ids.isNotEmpty) {
      return FavoriteDetails(
        api: widget.api,
        ids: ids,
        details: widget.saved.annotations!,
        onChanged: (data) => setState(() => widget.saved.accept(data)),
      );
    }
    return ListView.builder(
      itemCount: ids.length + 1,
      itemBuilder: (context, i) {
        if (i == 0 && widget.saved.failed)
          return TextButton(
            onPressed: () async {
              await widget.saved.sync(widget.api);
              if (mounted) setState(() {});
            },
            child: const Text('즐겨찾기 동기화 재시도'),
          );
        if (i == 0 && ids.isEmpty)
          return const Padding(
            padding: EdgeInsets.all(28),
            child: Column(
              children: [
                MealArt(128),
                SizedBox(height: 20),
                Text(
                  '식당을 검색하고 별표를 눌러 즐겨찾기에 추가해 보세요.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          );
        if (i == 0)
          return Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                PersonalMapButton(
                  api: widget.api,
                  names: {
                    for (final (i, id) in ids.indexed) id: '저장한 식당 ${i + 1}',
                  },
                ),
                Text(
                  widget.saved.remote != null
                      ? '계정에 저장한 식당입니다. 누르면 정보를 볼 수 있어요.'
                      : '이 ${kIsWeb ? '브라우저' : '기기'}에서 저장한 식당입니다. 누르면 정보를 볼 수 있어요.',
                ),
              ],
            ),
          );
        final id = ids[i - 1];
        return FutureBuilder<Json>(
          key: ValueKey(id),
          future: details.putIfAbsent(id, () => widget.api.get('/stores/$id')),
          builder: (context, s) {
            final store = s.data?['store'] as Json?;
            final retired =
                s.error is ApiFailure && (s.error as ApiFailure).status == 404;
            return ListTile(
              title: Text(
                store?['name'] as String? ??
                    (retired
                        ? '영업 종료 또는 미등록 식당'
                        : s.hasError
                        ? '식당 다시 불러오기'
                        : '불러오는 중…'),
              ),
              subtitle: store == null
                  ? null
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(store['address'] as String),
                        FilledButton.tonalIcon(
                          icon: const Icon(Icons.edit_calendar_outlined),
                          label: const Text('방문 기록'),
                          onPressed: () => Navigator.pop(context, store),
                        ),
                      ],
                    ),
              onTap: store != null
                  ? () => openPublicStore(context, widget.api, id)
                  : s.hasError && !retired
                  ? () => setState(() {
                      details.remove(id);
                    })
                  : null,
              trailing: IconButton(
                tooltip: '즐겨찾기 해제',
                icon: const Icon(Icons.star, color: Color(0xffc17a00)),
                onPressed: () async {
                  try {
                    await widget.saved.change(widget.api, id, false);
                    if (mounted) setState(() {});
                  } catch (_) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('동기화에 실패했어요. 다시 시도해 주세요.')),
                    );
                  }
                },
              ),
            );
          },
        );
      },
    );
  }

  Widget spending(List<Json> rows) {
    final amounts = rows.map((v) => v['paidKrw']).whereType<int>();
    final sum = amounts.fold<int>(0, (a, b) => a + b);
    final previous = DateTime(
      month.year,
      month.month - 1,
    ).toIso8601String().substring(0, 7);
    final last = widget.months.where((m) => m['month'] == previous).firstOrNull;
    final diff = sum - (last?['paidKrw'] as int? ?? 0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            amounts.isEmpty
                ? '입력된 결제액이 없어요.'
                : '월 지출 ${won(sum)} · 평균 ${won((sum / amounts.length).round())}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            amounts.length == rows.length
                ? '결제액 입력 ${amounts.length}건 기준'
                : amounts.isEmpty
                ? '방문 ${rows.length}건의 결제액을 입력하면 지출을 볼 수 있어요.'
                : '결제액 입력 ${amounts.length}건 기준 · 미입력 ${rows.length - amounts.length}건',
          ),
          if (amounts.isNotEmpty && last != null && last['withAmount'] > 0)
            Text(
              "전월 입력액 ${won(last['paidKrw'])} · ${diff == 0 ? '동일' : '${won(diff.abs())} ${diff > 0 ? '증가' : '감소'}'}",
            ),
        ],
      ),
    );
  }

  Widget report(List<Json> rows, Json? budget) {
    final visits = <String, int>{};
    final stores = <String, String>{};
    final days = <String>{};
    final weekdays = List.filled(7, 0);
    final tastes = MonthlyTastes(rows);
    for (final row in rows) {
      final id = row['storeId'] as String;
      visits[id] = (visits[id] ?? 0) + 1;
      stores[id] = row['storeName'] as String;
      days.add(row['recordedDate'] as String);
      weekdays[DateTime.parse(row['recordedDate'] as String).weekday - 1]++;
    }
    final ranked = visits.keys.toList()
      ..sort((a, b) {
        final diff = visits[b]!.compareTo(visits[a]!);
        return diff != 0 ? diff : stores[a]!.compareTo(stores[b]!);
      });
    final topStores = ranked
        .takeWhile((id) => visits[id] == visits[ranked.first])
        .map((id) => stores[id]!)
        .toList();
    final frequent = tastes.frequent;
    final topMenus = frequent
        .takeWhile((m) => m.visits == frequent.first.visits)
        .map((m) => m.name)
        .toList();
    final theme = Theme.of(context);
    return ListView(
      key: ValueKey(label),
      padding: const EdgeInsets.all(16),
      children: [
        if (rows.isNotEmpty) spending(rows),
        MonthlyBudget(
          api: widget.api,
          month: label,
          budget: budget ?? trialBudgets[label],
          spent: rows.fold<int>(
            0,
            (sum, row) => sum + (row['paidKrw'] as int? ?? 0),
          ),
          missing: rows.where((row) => row['paidKrw'] == null).length,
          onChange: (updated) => setState(() {
            if (budget == null) {
              trialBudgets[label] = updated;
            } else {
              records = null;
            }
          }),
        ),
        SpendingTrend(
          month: month,
          rows: rows,
          history: widget.months,
          onSelect: move,
        ),
        const SizedBox(height: 12),
        Card(
          color: forest,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: DefaultTextStyle(
              style: theme.textTheme.bodyMedium!.copyWith(color: Colors.white),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '방문 ${rows.length}회  ·  식당 ${visits.length}곳  ·  ${days.length}일 기록',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                    ),
                  ),
                  if (rows.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(tastes.rating),
                    const Divider(color: Colors.white30),
                    Text(
                      '최다 방문  ${leader(topStores, visits[ranked.first]!, "곳")}',
                    ),
                    if (topMenus.isNotEmpty)
                      Text(
                        '자주 먹은 메뉴  ${leader(topMenus, frequent.first.visits, "개")}',
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        PersonalMapButton(
          api: widget.api,
          names: {for (final id in ranked) id: stores[id]!},
          visits: visits,
          period: label,
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.history),
          label: const Text('식당별 방문 기록'),
          onPressed: () async {
            final store = await Navigator.push<Json>(
              context,
              MaterialPageRoute<Json>(
                builder: (_) => RestaurantHistory(
                  api: widget.api,
                  month: label,
                  visits: rows,
                  history: widget.months,
                ),
              ),
            );
            if (mounted && store != null) Navigator.pop(context, store);
          },
        ),
        const SectionTitle(Icons.restaurant_outlined, '자주 간 식당'),
        if (rows.isEmpty) const Text('이 달에 기록한 방문이 없어요.'),
        for (final id in ranked.take(showAllStores ? ranked.length : 5))
          ExpansionTile(
            key: ValueKey((label, id)),
            tilePadding: EdgeInsets.zero,
            title: Text(stores[id]!),
            subtitle: Text('${visits[id]}회'),
            children: [
              Builder(
                builder: (_) {
                  final entries = rows.where((r) => r['storeId'] == id);
                  final amounts = entries
                      .map((r) => r['paidKrw'])
                      .whereType<int>();
                  return Column(
                    children: [
                      Text(
                        amounts.isEmpty
                            ? '결제액 미입력'
                            : '이 달 합계 ${won(amounts.fold<int>(0, (a, b) => a + b))}',
                      ),
                      for (final v in entries)
                        ListTile(
                          title: Text(dayLabel(v['recordedDate'] as String)),
                          trailing: Text(
                            v['paidKrw'] == null ? '미입력' : won(v['paidKrw']),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        if (ranked.length > 5)
          TextButton(
            onPressed: () => setState(() => showAllStores = !showAllStores),
            child: Text(
              showAllStores ? '상위 5곳만 보기' : '식당 ${ranked.length}곳 모두 보기',
            ),
          ),
        const Divider(height: 32),
        if (rows.isNotEmpty) ...[
          const SectionTitle(Icons.bar_chart, '요일별 방문 횟수'),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (int i = 0; i < 7; i++)
                Expanded(
                  child: Column(
                    children: [
                      Text('${weekdays[i]}'),
                      Container(
                        width: 18,
                        height:
                            3 +
                            60 *
                                weekdays[i] /
                                weekdays.reduce((a, b) => a > b ? a : b),
                        decoration: BoxDecoration(
                          color:
                              weekdays[i] ==
                                  weekdays.reduce((a, b) => a > b ? a : b)
                              ? const Color(0xffd47724)
                              : weekdays[i] == 0
                              ? theme.colorScheme.outlineVariant
                              : theme.colorScheme.primary,
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                      Text('월화수목금토일'[i]),
                    ],
                  ),
                ),
            ],
          ),
          const Divider(height: 32),
        ],
        MenuRanking(key: ValueKey(label), tastes: tastes),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: widget.navigation,
    appBar: AppBar(title: Text(widget.favorites ? '즐겨찾기' : '나의 식생활')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: widget.favorites
              ? ListenableBuilder(
                  listenable: widget.saved,
                  builder: (_, child) => favorites(),
                )
              : Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          tooltip: '이전 달',
                          icon: const Icon(Icons.chevron_left),
                          onPressed: label == '1900-01' ? null : () => move(-1),
                        ),
                        Text(
                          monthLabel(label),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        IconButton(
                          tooltip: '다음 달',
                          icon: const Icon(Icons.chevron_right),
                          onPressed: month.isBefore(current)
                              ? () => move(1)
                              : null,
                        ),
                      ],
                    ),
                    Expanded(
                      child: FutureBuilder<Json>(
                        future: records ??= widget.api.get(
                          '/visits?month=$label',
                        ),
                        builder: (context, s) {
                          if (s.connectionState != ConnectionState.done)
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          if (s.hasError)
                            return Center(
                              child: TextButton(
                                onPressed: () => move(0),
                                child: const Text('통계 다시 불러오기'),
                              ),
                            );
                          return report(
                            objects(s.requireData['items']),
                            s.requireData['budget'] as Json?,
                          );
                        },
                      ),
                    ),
                  ],
                ),
        ),
      ),
    ),
  );
}
