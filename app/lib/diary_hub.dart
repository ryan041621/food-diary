import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'favorite_memory.dart' if (dart.library.js_interop) 'favorite_web.dart';

class SavedStores {
  SavedStores(String member)
    : key = 'food-diary.stores.${sha256.convert(utf8.encode(member))}';
  final String key;
  Set<String> read() {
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
  }
}

class DiaryHub extends StatefulWidget {
  const DiaryHub({
    super.key,
    required this.api,
    required this.saved,
    required this.favorites,
  });
  final DiaryApi api;
  final SavedStores saved;
  final bool favorites;
  @override
  State<DiaryHub> createState() => _DiaryHubState();
}

class _DiaryHubState extends State<DiaryHub> {
  late final current = DateTime.parse(
    '${koreanDate(DateTime.now()).substring(0, 7)}-01',
  );
  late DateTime month = current;
  Future<Json>? records;
  final details = <String, Future<Json>>{};
  String get label => month.toIso8601String().substring(0, 7);
  void move(int delta) => setState(() {
    month = DateTime(month.year, month.month + delta);
    records = null;
  });

  Widget favorites() {
    final List<String> ids;
    try {
      ids = widget.saved.read().toList().reversed.toList();
    } catch (_) {
      return const Center(child: Text('브라우저 저장소를 확인해 주세요.'));
    }
    return ListView.builder(
      itemCount: ids.length + 1,
      itemBuilder: (context, i) {
        if (i == 0)
          return Padding(
            padding: const EdgeInsets.all(18),
            child: Text(
              ids.isEmpty
                  ? '식당을 검색하고 별표를 눌러 즐겨찾기에 추가해 보세요.'
                  : '이 브라우저에서 저장한 식당입니다. 눌러서 방문을 기록하세요.',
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
              subtitle: store == null ? null : Text(store['address'] as String),
              onTap: store != null
                  ? () => Navigator.pop(context, store)
                  : s.hasError && !retired
                  ? () => setState(() => details.remove(id))
                  : null,
              trailing: IconButton(
                tooltip: '즐겨찾기 해제',
                icon: const Icon(Icons.star, color: Color(0xffc17a00)),
                onPressed: () {
                  try {
                    widget.saved.toggle(id);
                    setState(() {});
                  } catch (_) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('저장소를 확인해 주세요.')),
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

  Widget report(List<Json> rows) {
    final visits = <String, int>{};
    final stores = <String, String>{};
    final days = <String>{};
    final weekdays = List.filled(7, 0);
    final scores = <String, List<int>>{};
    final names = <String, String>{};
    for (final row in rows) {
      final id = row['storeId'] as String;
      visits[id] = (visits[id] ?? 0) + 1;
      stores[id] = row['storeName'] as String;
      days.add(row['recordedDate'] as String);
      weekdays[DateTime.parse(row['recordedDate'] as String).weekday - 1]++;
      for (final review in objects(row['reviews'] ?? [])) {
        final name = (review['menuName'] as String).trim();
        final key = name.toLowerCase();
        names[key] = name;
        (scores[key] ??= []).add(review['stars'] as int);
      }
    }
    double average(String key) =>
        scores[key]!.reduce((a, b) => a + b) / scores[key]!.length;
    final ranked = visits.keys.toList()
      ..sort((a, b) => visits[b]!.compareTo(visits[a]!));
    final menus = scores.keys.toList()
      ..sort((a, b) {
        final diff = average(b).compareTo(average(a));
        return diff == 0
            ? scores[b]!.length.compareTo(scores[a]!.length)
            : diff;
      });
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: theme.colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Text(
              '방문 ${rows.length}회  ·  식당 ${visits.length}곳  ·  ${days.length}일 기록',
              style: theme.textTheme.titleMedium,
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text('자주 간 식당', style: theme.textTheme.titleLarge),
        if (rows.isEmpty) const Text('이 달에 기록한 방문이 없어요.'),
        for (final id in ranked.take(5))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(stores[id]!),
            trailing: Text('${visits[id]}회'),
            subtitle: LinearProgressIndicator(
              value: visits[id]! / rows.length,
              semanticsLabel: '전체 방문 중 비율',
            ),
          ),
        const Divider(height: 32),
        if (rows.isNotEmpty) ...[
          Text('요일별 방문 횟수', style: theme.textTheme.titleLarge),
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
                          color: weekdays[i] == 0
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
        Text('내가 높게 평가한 메뉴', style: theme.textTheme.titleLarge),
        Text(
          menus.isEmpty
              ? '별점이 있는 메뉴가 쌓이면 취향을 보여드려요.'
              : '여러 식당의 같은 메뉴명을 묶어 평균 별점 순으로 보여드려요.',
        ),
        for (final m in menus.take(5))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(names[m]!),
            subtitle: Text('평가 ${scores[m]!.length}회'),
            trailing: Text('★ ${average(m).toStringAsFixed(1)}'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.favorites ? '즐겨찾기' : '나의 식생활')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: widget.favorites
              ? favorites()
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
                          label,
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
                          return report(objects(s.requireData['items']));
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
