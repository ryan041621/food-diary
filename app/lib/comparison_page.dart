import 'page_layout.dart';
import 'date_label.dart';
import 'pinned_items.dart';
import 'diary_navigation.dart';

import 'package:material_ui/material_ui.dart';

import 'activity_data.dart';
import 'activity_results.dart';
import 'comparison.dart';
import 'diary_api.dart';
import 'visit_csv.dart';
import 'csv_stub.dart' if (dart.library.js_interop) 'csv_web.dart';

String comparisonCsv(Comparison c, String range, List<ComparisonRow> rows) {
  final out = StringBuffer('\ufeff번호,기간,기준,지표,그룹,방문 수,금액 입력 수,값,단위\r\n');
  for (final r in rows) {
    out.writeln(
      [
            c.id,
            csvCell(range),
            csvCell(c.axis.label),
            csvCell(c.metric.label),
            csvCell(r.label),
            r.rows.length,
            amounts(r.rows).length,
            r.value ?? '',
            c.metric.unit,
          ].join(',') +
          '\r',
    );
  }
  return out.toString();
}

class ComparisonPage extends StatefulWidget {
  const ComparisonPage({
    super.key,
    required this.api,
    required this.data,
    required this.saved,
    required this.range,
    this.member,
  });
  final String? member;
  final DiaryApi api;
  final ActivityData data;
  final Set<String> saved;
  final String range;
  @override
  State<ComparisonPage> createState() => _ComparisonPageState();
}

class _ComparisonPageState extends State<ComparisonPage> {
  late final engine = Breakdown(widget.data, widget.saved);
  Comparison c = const Comparison(AxisKey.weekday, Measure.total);
  late final pins = PinnedItems(widget.member, 'comparisons');
  int minimum = 1;
  String sort = '높은 순';
  ComparisonRow? base;
  late List<ComparisonRow> all = engine.calculate(c);
  void select(Comparison next) => setState(() {
    c = next;
    base = null;
    all = engine.calculate(c);
  });
  Future<void> pick<T>(
    String title,
    List<T> options,
    String Function(T) label,
    String Function(T) detail,
    ValueChanged<T> apply,
  ) async {
    String query = '';
    final picked = await showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, change) {
          final words = query.trim().split(RegExp(r'\s+'));
          final found = options
              .where(
                (o) =>
                    words.every((s) => '${label(o)} ${detail(o)}'.contains(s)),
              )
              .toList();
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: FractionallySizedBox(
              heightFactor: .85,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      decoration: InputDecoration(
                        labelText: title,
                        prefixIcon: const Icon(Icons.search),
                      ),
                      onChanged: (s) => change(() => query = s),
                    ),
                  ),
                  if (found.isEmpty) const Text('일치하는 항목이 없어요.'),
                  Expanded(
                    child: ListView.builder(
                      key: ValueKey(query),
                      itemCount: found.length,
                      itemBuilder: (_, i) => ListTile(
                        title: Text(label(found[i])),
                        subtitle: Text(detail(found[i])),
                        onTap: () => Navigator.pop(ctx, found[i]),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted && picked != null) apply(picked);
  }

  Future<void> export(List<ComparisonRow> rows) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('비교 결과 저장'),
        content: Text(
          '${c.name}\n현재 표시된 ${rows.length}개 그룹의 집계값을 저장해요. 식당별 비교는 식당 이름이 포함돼요. 공용 기기에서는 주의하세요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              try {
                downloadCsv(
                  'food-diary-${c.id}-${iso(widget.data.start)}-${iso(widget.data.end)}.csv',
                  comparisonCsv(c, widget.range, rows),
                );
              } catch (_) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('다운로드할 수 없어요. 브라우저 설정을 확인해 주세요.'),
                  ),
                );
              }
              Navigator.pop(ctx);
            },
            child: const Text('CSV 저장'),
          ),
        ],
      ),
    );
  }

  Future<void> open(ComparisonRow row) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => EvidenceList(
          api: widget.api,
          rows: row.rows,
          title: row.label,
          range: widget.range,
        ),
      ),
    );
    if (mounted && changed == true) Navigator.pop(context, true);
  }

  String delta(num value) {
    final diff = value - base!.value!;
    final sign = diff < 0
        ? '−'
        : diff > 0
        ? '+'
        : '';
    return '기준 대비 $sign${c.metric.format(diff.abs())}${c.metric.unit == '%' ? 'p' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final rows = all.where((r) => r.rows.length >= minimum).toList();
    rows.sort((a, b) {
      final x = a.value, y = b.value;
      if (x == null && y != null) return 1;
      if (x != null && y == null) return -1;
      if (sort != '이름 순' && x != null && y != null && x != y)
        return sort == '높은 순' ? y.compareTo(x) : x.compareTo(y);
      return a.label.compareTo(b.label);
    });
    final peak = rows.fold<num>(0, (p, r) => (r.value ?? 0) > p ? r.value! : p);
    final metric = c.metric;
    final pinned = pins.items
        .map((id) => Comparison.fromId(int.tryParse(id) ?? 0))
        .nonNulls
        .toList();
    return Scaffold(
      bottomNavigationBar: const DetailNavigation(),
      appBar: AppBar(
        title: const Text('맞춤 비교'),
        actions: [
          IconButton(
            tooltip: '보고서 찾기',
            icon: const Icon(Icons.search),
            onPressed: () => pick(
              '이름으로 찾기',
              [
                for (final a in AxisKey.values)
                  for (final m in Measure.values) Comparison(a, m),
              ],
              (r) => r.name,
              (r) => r.axis.hint,
              select,
            ),
          ),
          IconButton(
            tooltip: '비교 CSV 저장',
            icon: const Icon(Icons.download_outlined),
            onPressed: rows.isEmpty ? null : () => export(rows),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: spaced([
                        Text(friendlyDates(widget.range)),
                        Card(
                          child: Column(
                            children: [
                              ListTile(
                                title: Text(c.axis.label),
                                subtitle: Text(c.axis.hint),
                                trailing: const Icon(Icons.expand_more),
                                onTap: () => pick(
                                  '분류 기준',
                                  AxisKey.values,
                                  (a) => a.label,
                                  (a) => a.hint,
                                  (a) => select(Comparison(a, metric)),
                                ),
                              ),
                              ListTile(
                                title: Text(metric.label),
                                subtitle: Text(metric.hint),
                                trailing: const Icon(Icons.expand_more),
                                onTap: () => pick(
                                  '비교 지표',
                                  Measure.values,
                                  (m) => m.label,
                                  (m) => m.hint,
                                  (m) => select(Comparison(c.axis, m)),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Text(
                          '첫 방문과 연속 기록은 선택 기간 안에서만 계산해요. 금액 미입력은 지출 계산에서 제외해요.',
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            PopupMenuButton<String>(
                              onSelected: (s) => setState(() => sort = s),
                              itemBuilder: (_) => [
                                for (final s in ['높은 순', '낮은 순', '이름 순'])
                                  PopupMenuItem(value: s, child: Text(s)),
                              ],
                              child: Chip(
                                label: Text(sort),
                                avatar: const Icon(Icons.sort),
                              ),
                            ),
                            PopupMenuButton<int>(
                              onSelected: (n) => setState(() {
                                minimum = n;
                                if ((base?.rows.length ?? 0) < n) base = null;
                              }),
                              itemBuilder: (_) => [
                                for (final n in [1, 2, 3, 5, 10])
                                  PopupMenuItem(
                                    value: n,
                                    child: Text('$n건 이상'),
                                  ),
                              ],
                              child: Chip(label: Text('$minimum건 이상')),
                            ),
                            IconButton(
                              tooltip: pins.contains('${c.id}')
                                  ? '비교 고정 해제'
                                  : '이 비교 고정',
                              onPressed: () => setState(() {
                                pins.toggle('${c.id}');
                              }),
                              icon: Icon(
                                pins.contains('${c.id}')
                                    ? Icons.push_pin
                                    : Icons.push_pin_outlined,
                              ),
                            ),
                          ],
                        ),
                        if (pinned.isNotEmpty)
                          Wrap(
                            spacing: 6,
                            children: [
                              for (final p in pinned)
                                ActionChip(
                                  label: Text(p.name),
                                  onPressed: () => select(p),
                                ),
                            ],
                          ),
                        if (base != null)
                          TextButton(
                            onPressed: () => setState(() => base = null),
                            child: Text(
                              '비교 기준 해제 · ${friendlyDates(base!.label)}',
                            ),
                          ),
                        if (rows.isEmpty)
                          Text(
                            all.isEmpty
                                ? '선택한 기간에 방문이 없어요.'
                                : '최소 방문 수를 낮춰 보세요.',
                          ),
                      ], 8),
                    ),
                  ),
                ),
                SliverList.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final r = rows[i], v = r.value;
                    return Card(
                      margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                      child: ListTile(
                        onTap: () => open(r),
                        title: Text(
                          '${friendlyDates(r.label)} · ${metric.format(v)}',
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (v != null)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                ),
                                child: LinearProgressIndicator(
                                  value: peak == 0 ? 0 : v / peak,
                                ),
                              ),
                            Text(
                              '방문 ${r.rows.length}건 · 금액 입력 ${amounts(r.rows).length}건',
                            ),
                            if (v != null && base != null)
                              Text(base == r ? '비교 기준' : delta(v)),
                          ],
                        ),
                        trailing: v == null
                            ? null
                            : IconButton(
                                tooltip: '비교 기준 선택',
                                icon: Icon(
                                  base == r
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_unchecked,
                                ),
                                onPressed: () =>
                                    setState(() => base = base == r ? null : r),
                              ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
