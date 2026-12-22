import 'date_label.dart';
import 'pinned_items.dart';
import 'diary_navigation.dart';
import 'comparison_page.dart';

import 'package:material_ui/material_ui.dart';

import 'activity_data.dart';
import 'activity_streaks.dart';
import 'activity_results.dart';
import 'diary_api.dart';
import 'diary_style.dart';
import 'won.dart';
import 'meal_tools.dart';

class ActivityPage extends StatefulWidget {
  const ActivityPage({
    super.key,
    required this.api,
    required this.profile,
    required this.saved,
    required this.history,
    this.initialTab = 0,
  });
  final DiaryApi api;
  final Json profile;
  final Set<String> saved;
  final List<Json> history;
  final int initialTab;
  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  late final today = utcDay(koreanDate(DateTime.now()));
  late DateTime start = DateTime.utc(today.year, today.month), end = today;
  late int tab = widget.initialTab;
  late List<Json> history = widget.history;
  final cache = <String, List<Json>>{};
  ActivityData? data;
  String? pending;
  bool failed = false, refreshHistory = false;
  late final pinned = PinnedItems(widget.profile['id'] as String?, 'reports');
  final search = TextEditingController();
  int request = 0;
  late final presets = [
    ('이번 달', DateTime.utc(today.year, today.month)),
    for (final n in [7, 30, 90, 365])
      ('$n일', today.subtract(Duration(days: n - 1))),
  ];
  String? get preset =>
      end != today ? null : presets.where((p) => p.$2 == start).firstOrNull?.$1;
  String get range => '${iso(start)} ~ ${iso(end)}';
  @override
  void initState() {
    super.initState();
    if (tab != 3) load();
  }

  @override
  void dispose() {
    request++;
    search.dispose();
    super.dispose();
  }

  Future<void> load({bool refresh = false}) async {
    final seq = ++request;
    if (refresh) {
      cache.clear();
      refreshHistory = true;
    }
    setState(() {
      data = null;
      failed = false;
      pending = ym(start);
    });
    try {
      if (refreshHistory) {
        final result = await widget.api.get('/visits');
        if (seq != request) return;
        history = [
          if (result['monthSummary'] case final Json m) m,
          ...objects(result['previousMonths'] ?? []),
        ];
        refreshHistory = false;
      }
      final all = <Json>[];
      for (
        DateTime d = DateTime.utc(start.year, start.month);
        !d.isAfter(end);
        d = DateTime.utc(d.year, d.month + 1)
      ) {
        final month = ym(d);
        if (!cache.containsKey(month)) {
          setState(() => pending = month);
          final page = await widget.api.get('/visits?month=$month');
          if (seq != request) return;
          cache[month] = objects(page['items']);
        }
        all.addAll(cache[month]!);
      }
      setState(() {
        data = ActivityData(start, end, all);
        pending = null;
      });
    } catch (_) {
      if (seq == request) setState(() => failed = true);
    }
  }

  void change(DateTime from, DateTime until) {
    if (from.isBefore(DateTime.utc(1900)) ||
        until.isAfter(today) ||
        from.isAfter(until) ||
        until.difference(from).inDays >= 366) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('오늘까지 최대 366일을 선택해 주세요.')));
      return;
    }
    start = from;
    end = until;
    load();
  }

  Future<void> pick() async {
    final result = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime(today.year, today.month, today.day),
      initialDateRange: DateTimeRange(
        start: DateTime(start.year, start.month, start.day),
        end: DateTime(end.year, end.month, end.day),
      ),
      helpText: '분석 기간 · 최대 366일',
      saveText: '적용',
      confirmText: '적용',
      cancelText: '취소',
    );
    if (mounted && result != null)
      change(utcDay(iso(result.start)), utcDay(iso(result.end)));
  }

  Future<void> push(Widget child) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => child),
    );
    if (changed == true && mounted) await load(refresh: true);
  }

  void open(String label, List<Json> rows) {
    if (rows.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('이 구간에 방문 기록이 없어요.')));
      return;
    }
    push(EvidenceList(api: widget.api, rows: rows, title: label, range: range));
  }

  Widget profile(ActivityData a) {
    final p = widget.profile;
    final months = history.where((m) => m['visitCount'] > 0).toList()
      ..sort((a, b) => (b['month'] as String).compareTo(a['month']));
    final years = group(months, (m) => (m['month'] as String).substring(0, 4));
    String totals(List<Json> ms) {
      final count = sum(ms.map((m) => m['visitCount'] as int)),
          paid = sum(ms.map((m) => m['withAmount'] as int));
      return '방문 $count회 · ${paid == 0 ? "입력액 없음" : won(sum(amounts(ms)))}${paid == 0 || paid == count ? '' : ' · 미입력 ${count - paid}건'}';
    }

    final completed = a.rows
        .where((r) => reviewsOf(r).isNotEmpty && r['paidKrw'] != null)
        .toList();
    final remaining = a.rows
        .where((r) => reviewsOf(r).isEmpty || r['paidKrw'] == null)
        .toList();
    final favorite = (p['favoriteFood'] as String? ?? '').trim();
    final matches = a.rows
        .where(
          (v) =>
              reviewsOf(v)
                  .any((r) => menuKey(r).contains(favorite.toLowerCase())),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          color: forest,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.white, height: 1.65),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: apricot,
                        foregroundColor: ink,
                        child: Icon(Icons.person_outline),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '${p["nickname"]}님의 기록',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text('관심 음식 · ${favorite.isEmpty ? "미설정" : favorite}'),
                  Text(
                    '활동 지역 · ${(p["activityRegion"] ?? "").toString().trim().isEmpty ? "미설정" : p["activityRegion"]}',
                  ),
                  const Divider(color: Colors.white24),
                  Text('전체 기록 · ${months.length}개월 활동'),
                  Text(totals(months)),
                  if (months.isNotEmpty)
                    Text(
                      '첫 기록 ${monthLabel(months.last["month"] as String)} · 최근 ${monthLabel(months.first["month"] as String)}',
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final entry in {
              '금액 미입력': a.rows.where((r) => r['paidKrw'] == null).toList(),
              if (widget.api.reviewsEnabled)
                '리뷰 미작성': a.rows.where((r) => reviewsOf(r).isEmpty).toList(),
              '기록 완료': completed,
            }.entries)
              ActionChip(
                label: Text('${entry.key} ${entry.value.length}건'),
                onPressed: entry.value.isEmpty
                    ? null
                    : () => open(entry.key, entry.value),
              ),
          ],
        ),
        const SectionTitle(Icons.insights, '선택 기간 활동'),
        Text(
          '방문 ${a.rows.length}회 · ${a.days.length}일 · 식당 ${a.stores.length}곳 · 메뉴 ${a.menus.length}종',
        ),
        const SizedBox(height: 10),
        LinearProgressIndicator(
          value: a.rows.isEmpty ? 0 : completed.length / a.rows.length,
          minHeight: 8,
          borderRadius: BorderRadius.circular(8),
        ),
        Text('금액과 리뷰 모두 기록 ${completed.length}건 / ${a.rows.length}건'),
        if (remaining.isNotEmpty)
          TextButton(
            onPressed: () => open('보완할 기록', remaining),
            child: Text('보완할 기록 ${remaining.length}건 보기'),
          ),
        if (favorite.isNotEmpty)
          ListTile(
            title: Text('관심 음식 · $favorite'),
            subtitle: Text(summary(matches)),
            trailing: const Icon(Icons.chevron_right),
            onTap: matches.isEmpty ? null : () => open(favorite, matches),
          ),
        if (a.rows.isNotEmpty) ...[
          const SectionTitle(Icons.flag_outlined, '방문 이정표'),
          for (final i in {
            1,
            10,
            25,
            50,
            100,
            200,
            365,
            500,
            1000,
          }.where((i) => i <= a.rows.length))
            ListTile(
              title: Text('기간 내 $i번째 방문일'),
              subtitle: Text(dayLabel(dayOf(a.rows[a.rows.length - i]))),
              onTap: () {
                final key = dayOf(a.rows[a.rows.length - i]);
                open(key, a.days[key]!);
              },
            ),
        ],
        const SectionTitle(Icons.calendar_month, '연도별 보관함'),
        if (months.isEmpty) const Text('누적할 방문 기록이 없어요.'),
        for (final e in years.entries)
          ExpansionTile(
            title: Text('${e.key}년 · ${e.value.length}개월 활동'),
            subtitle: Text(totals(e.value)),
            children: [
              TextButton(
                onPressed: () {
                  final year = int.parse(e.key);
                  change(
                    DateTime.utc(year),
                    year == today.year ? today : DateTime.utc(year, 12, 31),
                  );
                },
                child: const Text('이 연도 전체 분석'),
              ),
              for (final m in e.value)
                ListTile(
                  title: Text(monthLabel(m['month'] as String)),
                  subtitle: Text(totals([m])),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    final d = utcDay('${m["month"]}-01');
                    change(
                      d,
                      ym(d) == ym(today)
                          ? today
                          : DateTime.utc(d.year, d.month + 1, 0),
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }

  Widget directory(ActivityData a) {
    final items = reports(a, widget.saved);
    final query = search.text.trim().toLowerCase();
    Widget tile(Report r) => ListTile(
      title: Text(r.title),
      subtitle: Text(r.hint),
      onTap: () => push(ReportView(api: widget.api, report: r, range: range)),
      trailing: IconButton(
        tooltip: pinned.contains(r.title) ? '고정 해제' : '분석 고정',
        icon: Icon(
          pinned.contains(r.title) ? Icons.push_pin : Icons.push_pin_outlined,
        ),
        onPressed: () => setState(() {
          pinned.toggle(r.title);
        }),
      ),
    );
    final filtered = items
        .where((r) => '${r.title} ${r.hint}'.toLowerCase().contains(query))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: '분석 찾기',
            hintText: '예) 단골, 중앙값, 재방문',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    tooltip: '검색 지우기',
                    onPressed: () => setState(search.clear),
                  ),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => push(
            ComparisonPage(
              api: widget.api,
              data: a,
              saved: widget.saved,
              range: range,
              member: widget.profile['id'] as String?,
            ),
          ),
          icon: const Icon(Icons.bar_chart),
          label: const Text('맞춤 비교'),
        ),
        if (query.isNotEmpty) ...[
          Text('검색 결과 ${filtered.length}개'),
          for (final r in filtered) tile(r),
        ] else ...[
          if (pinned.items.isNotEmpty) ...[
            const SectionTitle(Icons.push_pin_outlined, '고정한 분석'),
            for (final r in items.where((r) => pinned.contains(r.title)))
              tile(r),
          ],
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('핀을 눌러 자주 보는 분석을 이 화면에 고정하세요. 고정한 분석은 이 기기에 남아요.'),
          ),
          for (final (i, title) in topics.indexed)
            Card(
              child: ExpansionTile(
                key: PageStorageKey(title),
                title: Text(title),
                subtitle: Text(
                  items.skip(i * 10).take(2).map((r) => r.title).join(' · '),
                ),
                children: [
                  for (final r in items.skip(i * 10).take(10)) tile(r),
                ],
              ),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = data;
    return Scaffold(
      bottomNavigationBar: const DetailNavigation(),
      appBar: AppBar(
        title: const Text('내 활동'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: NavigationBar(
            height: 64,
            selectedIndex: tab,
            onDestinationSelected: (i) {
              setState(() => tab = i);
              if (i != 3 && data == null && pending == null) load();
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.person_outline),
                label: '프로필',
              ),
              NavigationDestination(
                icon: Icon(Icons.local_fire_department),
                label: '연속 기록',
              ),
              NavigationDestination(icon: Icon(Icons.insights), label: '분석'),
              NavigationDestination(
                icon: Icon(Icons.calculate_outlined),
                label: '계산기',
              ),
            ],
          ),
        ),
        actions: [
          if (tab != 3)
            IconButton(
              tooltip: '기록 새로고침',
              onPressed: () => load(refresh: true),
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: tab == 3
                ? const MealTools()
                : ListView(
                    key: ValueKey((tab, range)),
                    padding: const EdgeInsets.all(16),
                    children: [
                      OutlinedButton.icon(
                        onPressed: pick,
                        icon: const Icon(Icons.date_range),
                        label: Text(friendlyDates(range)),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final (label, from) in presets)
                            ChoiceChip(
                              label: Text(label),
                              selected: label == preset,
                              onSelected: (_) => change(from, today),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (failed)
                        ListTile(
                          title: Text(
                            '${monthLabel(pending ?? '')} 기록을 가져오지 못했어요.',
                          ),
                          subtitle: const Text('이전 달까지 받은 기록은 유지돼요.'),
                          trailing: TextButton(
                            onPressed: () => load(),
                            child: const Text('재시도'),
                          ),
                        )
                      else if (a == null) ...[
                        const LinearProgressIndicator(),
                        Text('${monthLabel(pending ?? '')} 불러오는 중…'),
                      ] else ...[
                        TextButton.icon(
                          onPressed: a.rows.isEmpty
                              ? null
                              : () => open('기간별 방문', a.rows),
                          icon: const Icon(Icons.search),
                          label: Text('방문 ${a.rows.length}건 찾기 · CSV'),
                        ),
                        if (tab == 0)
                          profile(a)
                        else if (tab == 1)
                          ActivityStreaks(
                            key: ValueKey(range),
                            data: a,
                            open: open,
                          )
                        else
                          directory(a),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
