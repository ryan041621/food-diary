import 'page_layout.dart';
import 'date_label.dart';

import 'package:material_ui/material_ui.dart';

import 'activity_data.dart';
import 'diary_api.dart';
import 'diary_style.dart';

class ActivityStreaks extends StatefulWidget {
  const ActivityStreaks({super.key, required this.data, required this.open});
  final ActivityData data;
  final void Function(String, List<Json>) open;
  @override
  State<ActivityStreaks> createState() => _ActivityStreaksState();
}

class _ActivityStreaksState extends State<ActivityStreaks> {
  int mode = 0, goal = 7;
  bool gaps = false;
  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final streaks = data.streaks(mode);
    final active = {
      for (final r in streaks)
        for (int i = 0; i < r.length; i++) iso(r.start.add(Duration(days: i))),
    };
    final latest = streaks.lastOrNull;
    final current = latest != null && latest.end == data.end
        ? latest.length
        : 0;
    final best = streaks.fold<int>(0, (v, r) => v > r.length ? v : r.length);
    final periods = gaps
        ? runs(data.dates.map(iso).where((d) => !active.contains(d)))
        : streaks;
    final week = data.dates.reversed.take(7).toList().reversed;
    Widget period(Run r) => ListTile(
      title: Text(
        r.length == 1
            ? dayLabel(iso(r.start))
            : '${dayLabel(iso(r.start))} ~ ${dayLabel(iso(r.end))}',
      ),
      subtitle: Text(
        '${r.length}일${!gaps && r.length > 1 && r.length == best ? " · 최장" : ""}',
      ),
      onTap: () => widget.open(
        '${r.length}일 구간',
        data.rows
            .where(
              (v) =>
                  dayOf(v).compareTo(iso(r.start)) >= 0 &&
                  dayOf(v).compareTo(iso(r.end)) <= 0,
            )
            .toList(),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: spaced([
        const SectionTitle(Icons.local_fire_department_outlined, '연속 기록'),
        Wrap(
          spacing: 5,
          children: [
            for (final (i, name) in ['방문', '리뷰', '전액 입력', '리뷰와 금액'].indexed)
              ChoiceChip(
                label: Text(name),
                selected: mode == i,
                onSelected: (_) => setState(() => mode = i),
              ),
          ],
        ),
        Text(
          [
            '한 번 이상 방문한 날',
            '리뷰를 한 개 이상 남긴 날',
            '모든 방문의 결제액을 입력한 날',
            '모든 방문에 리뷰와 결제액이 있는 날',
          ][mode],
        ),
        Card(
          color: forest,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.white, height: 1.6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '기간 끝 기준 $current일 연속 · 최장 $best일',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '달성 ${active.length}일 / ${data.dates.length}일 · ${pct(active.length, data.dates.length)}',
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (final d in week)
                        Expanded(
                          child: Column(
                            children: [
                              Text(weekdays[d.weekday - 1]),
                              CircleAvatar(
                                radius: 15,
                                backgroundColor: active.contains(iso(d))
                                    ? apricot
                                    : Colors.white24,
                                foregroundColor: active.contains(iso(d))
                                    ? ink
                                    : Colors.white,
                                child: Text('${d.day}'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const Text('연속 기록 목표 · 이 화면에서만 적용되며 XP와 무관해요.'),
        Wrap(
          spacing: 6,
          children: [
            for (final n in [3, 7, 14, 30])
              ChoiceChip(
                label: Text('$n일'),
                selected: goal == n,
                onSelected: (_) => setState(() => goal = n),
              ),
          ],
        ),
        LinearProgressIndicator(
          value: (current / goal).clamp(0.0, 1.0),
          minHeight: 8,
          borderRadius: BorderRadius.circular(8),
        ),
        Text(
          '${current >= goal ? "목표 달성" : "목표까지 ${goal - current}일"} · 기간 중 ${streaks.where((s) => s.length >= goal).length}개 구간 달성',
        ),
        const SectionTitle(Icons.grid_on, '기록 달력'),
        const Text('주황색은 달성, 녹색은 방문만 있는 날이에요. 날짜를 눌러 기록을 확인하세요.'),
        for (final month in data.dates.map(ym).toSet().toList().reversed)
          ExpansionTile(
            key: PageStorageKey(month),
            title: Text(monthLabel(month)),
            subtitle: Text(
              '${active.where((s) => s.startsWith(month)).length}일 달성',
            ),
            initiallyExpanded: month == ym(data.end),
            children: [
              LayoutBuilder(
                builder: (_, box) {
                  final dates = data.dates
                      .where((d) => ym(d) == month)
                      .toList();
                  return Wrap(
                    children: [
                      for (final name in weekdays)
                        SizedBox(
                          width: box.maxWidth / 7.01,
                          child: Center(child: Text(name)),
                        ),
                      for (int i = 1; i < dates.first.weekday; i++)
                        SizedBox(width: box.maxWidth / 7.01),
                      for (final d in dates)
                        SizedBox(
                          width: box.maxWidth / 7.01,
                          height: 42,
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: Material(
                              borderRadius: BorderRadius.circular(9),
                              color: active.contains(iso(d))
                                  ? apricot
                                  : data.days.containsKey(iso(d))
                                  ? mint
                                  : cream,
                              child: InkWell(
                                onTap: data.days.containsKey(iso(d))
                                    ? () => widget.open(
                                        iso(d),
                                        data.days[iso(d)]!,
                                      )
                                    : null,
                                child: Center(
                                  child: Text(
                                    '${d.day}',
                                    semanticsLabel:
                                        '${iso(d)} ${active.contains(iso(d)) ? "달성" : "미달성"}',
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        SwitchListTile(
          title: const Text('미달성 구간 보기'),
          value: gaps,
          onChanged: (v) => setState(() => gaps = v),
        ),
        for (final r in periods.reversed.where((r) => r.length > 1)) period(r),
        if (periods.where((r) => r.length == 1).toList().reversed.toList()
            case final single when single.isNotEmpty)
          ExpansionTile(
            key: PageStorageKey('single-$mode-$gaps'),
            title: Text('하루짜리 구간 ${single.length}개'),
            children: [for (final r in single) period(r)],
          ),
        if (periods.isEmpty) const Text('이 조건에 해당하는 구간이 없어요.'),
      ], 8),
    );
  }
}
