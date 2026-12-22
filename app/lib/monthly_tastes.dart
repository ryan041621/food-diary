import 'date_label.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'diary_style.dart';

class MenuStats {
  MenuStats(this.name);
  final String name;
  final entries = <({String date, String store, int stars})>[];
  int visits = 0;
  int _total = 0;
  double get average => _total / entries.length;
}

class MonthlyTastes {
  MonthlyTastes(List<Json> rows) {
    final groups = <String, MenuStats>{};
    for (final row in rows) {
      final seen = <String>{};
      for (final review in objects(row['reviews'] ?? [])) {
        final name = (review['menuName'] as String).trim();
        final key = name.toLowerCase();
        final stats = groups.putIfAbsent(key, () => MenuStats(name));
        if (seen.add(key)) stats.visits++;
        final stars = review['stars'] as int;
        stats.entries.add((
          date: row['recordedDate'] as String,
          store: row['storeName'] as String,
          stars: stars,
        ));
        stats._total += stars;
        _total += stars;
        _count++;
      }
    }
    frequent = groups.values.toList()
      ..sort((a, b) {
        final diff = b.visits.compareTo(a.visits);
        return diff != 0 ? diff : a.name.compareTo(b.name);
      });
    favorites = groups.values.toList()
      ..sort((a, b) {
        final diff = b.average.compareTo(a.average);
        if (diff != 0) return diff;
        final count = b.entries.length.compareTo(a.entries.length);
        return count != 0 ? count : a.name.compareTo(b.name);
      });
  }

  late final List<MenuStats> frequent, favorites;
  int _total = 0, _count = 0;
  String get rating => _count == 0
      ? '아직 평가한 메뉴가 없어요'
      : '평균 별점 ★ ${(_total / _count).toStringAsFixed(1)} · 리뷰 $_count개';
}

String leader(List<String> names, int count, String unit) {
  if (names.length == 1) return '${names.first} · $count회';
  return '${names.first} 외 ${names.length - 1}$unit · 각 $count회';
}

class MenuRanking extends StatefulWidget {
  const MenuRanking({super.key, required this.tastes});
  final MonthlyTastes tastes;
  @override
  State<MenuRanking> createState() => _MenuRankingState();
}

class _MenuRankingState extends State<MenuRanking> {
  bool byScore = false, showAll = false;

  @override
  Widget build(BuildContext context) {
    final menus = byScore ? widget.tastes.favorites : widget.tastes.frequent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          Icons.restaurant_menu,
          byScore ? '내가 높게 평가한 메뉴' : '자주 먹은 메뉴',
        ),
        if (menus.isEmpty)
          const Text('메뉴 리뷰를 남기면 이곳에 통계가 표시돼요.')
        else ...[
          Wrap(
            spacing: 8,
            children: [
              for (final score in [false, true])
                ChoiceChip(
                  label: Text(score ? '별점순' : '횟수순'),
                  selected: byScore == score,
                  onSelected: (_) => setState(() {
                    byScore = score;
                    showAll = false;
                  }),
                ),
            ],
          ),
          const Text('같은 이름의 메뉴는 식당이 달라도 합쳐요. 횟수는 방문별로 한 번씩, 별점은 리뷰별로 계산해요.'),
          for (final m in menus.take(showAll ? menus.length : 5))
            ExpansionTile(
              key: ValueKey((byScore, m.name)),
              tilePadding: EdgeInsets.zero,
              title: Text(m.name),
              subtitle: Wrap(
                spacing: 10,
                children: [
                  Text('방문 ${m.visits}회'),
                  Text('평가 ${m.entries.length}회'),
                  Text('★ ${m.average.toStringAsFixed(1)}'),
                ],
              ),
              children: [
                for (final e in m.entries)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(e.store),
                    subtitle: Text(dayLabel(e.date)),
                    trailing: Text('★ ${e.stars}'),
                  ),
              ],
            ),
          if (menus.length > 5)
            TextButton(
              onPressed: () => setState(() => showAll = !showAll),
              child: Text(showAll ? '상위 5개만 보기' : '메뉴 ${menus.length}개 모두 보기'),
            ),
        ],
      ],
    );
  }
}
