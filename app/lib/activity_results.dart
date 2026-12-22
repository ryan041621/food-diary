import 'date_label.dart';
import 'diary_navigation.dart';

import 'package:material_ui/material_ui.dart';

import 'activity_data.dart';
import 'diary_api.dart';
import 'diary_style.dart';
import 'expense_editor.dart';
import 'public_store.dart';
import 'visit_reviews.dart';
import 'visit_csv.dart';

class EvidenceList extends StatefulWidget {
  const EvidenceList({
    super.key,
    required this.api,
    required this.rows,
    required this.title,
    required this.range,
  });
  final DiaryApi api;
  final List<Json> rows;
  final String title, range;
  @override
  State<EvidenceList> createState() => _EvidenceListState();
}

class _EvidenceListState extends State<EvidenceList> {
  String term = '', sort = '최근순';
  final query = TextEditingController();
  final selected = <String>{};
  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> edit(Json row, bool review) async {
    final changed = await Navigator.push(
      context,
      MaterialPageRoute<dynamic>(
        builder: (_) => review
            ? VisitReviews(api: widget.api, visit: row)
            : ExpenseEditor(api: widget.api, visitId: row['id'] as String),
      ),
    );
    if (mounted && (review || changed == true)) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows
        .where(
          (r) => [
            dayOf(r),
            dayLabel(dayOf(r)),
            r['storeName'] as String,
            ...reviewsOf(r).map(menuKey),
          ].any((s) => s.toLowerCase().contains(term)),
        )
        .toList();
    int cost(Json r) => r['paidKrw'] as int? ?? -1;
    rows.sort(
      (a, b) => switch (sort) {
        '오래된순' => dayOf(a).compareTo(dayOf(b)),
        '결제액순' => cost(b).compareTo(cost(a)),
        '식당순' => (a['storeName'] as String).compareTo(b['storeName'] as String),
        _ => dayOf(b).compareTo(dayOf(a)),
      },
    );
    final shown = selected.isEmpty
        ? rows
        : rows.where((r) => selected.contains(r['id'])).toList();
    return Scaffold(
      bottomNavigationBar: const DetailNavigation(),
      appBar: AppBar(title: Text(friendlyDates(widget.title))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView.builder(
            padding: const EdgeInsets.all(14),
            itemCount: rows.length + 1,
            itemBuilder: (context, i) {
              if (i == 0)
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: query,
                      onChanged: (v) => setState(() {
                        term = v.trim().toLowerCase();
                        selected.clear();
                      }),
                      decoration: const InputDecoration(
                        labelText: '날짜·식당·메뉴 찾기',
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final s in ['최근순', '오래된순', '결제액순', '식당순'])
                          ChoiceChip(
                            label: Text(s),
                            selected: sort == s,
                            onSelected: (_) => setState(() => sort = s),
                          ),
                      ],
                    ),
                    Text(
                      '${selected.isEmpty ? "결과" : "선택"} ${summary(shown)}${amounts(shown).length == shown.length || amounts(shown).isEmpty ? '' : ' · 미입력 ${shown.length - amounts(shown).length}건'}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Wrap(
                      children: [
                        ExportVisits(month: widget.range, rows: shown),
                        if (selected.isNotEmpty)
                          TextButton(
                            onPressed: () => setState(selected.clear),
                            child: const Text('선택 해제'),
                          ),
                      ],
                    ),
                    if (rows.isEmpty) const Text('조건에 맞는 방문이 없어요.'),
                  ],
                );
              final r = rows[i - 1], id = r['id'] as String;
              return Card(
                child: ExpansionTile(
                  key: ValueKey(id),
                  leading: Checkbox(
                    value: selected.contains(id),
                    onChanged: (on) => setState(() {
                      if (on == true) {
                        selected.add(id);
                      } else {
                        selected.remove(id);
                      }
                    }),
                  ),
                  title: Text(r['storeName'] as String),
                  subtitle: Text('${dayLabel(dayOf(r))} · ${spend([r])}'),
                  children: [
                    for (final m in reviewsOf(r))
                      ListTile(
                        dense: true,
                        title: Text(m['menuName'] as String),
                        trailing: Text('★ ${m["stars"]}'),
                      ),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: () =>
                              openPublicStore(context, widget.api, storeOf(r)),
                          child: const Text('식당 정보'),
                        ),
                        if (widget.api.reviewsEnabled)
                          TextButton(
                            onPressed: () => edit(r, true),
                            child: const Text('메뉴 리뷰'),
                          ),
                        TextButton(
                          onPressed: () => edit(r, false),
                          child: const Text('지출 수정'),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class ReportView extends StatefulWidget {
  const ReportView({
    super.key,
    required this.api,
    required this.report,
    required this.range,
  });
  final DiaryApi api;
  final Report report;
  final String range;
  @override
  State<ReportView> createState() => _ReportViewState();
}

class _ReportViewState extends State<ReportView> {
  late final findings = widget.report.calculate();
  bool reverse = false;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      bottomNavigationBar: const DetailNavigation(),
      appBar: AppBar(title: Text(widget.report.title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: findings.length + 1,
            itemBuilder: (_, i) {
              if (i == 0)
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      friendlyDates(widget.range),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(widget.report.hint),
                    const Text('금액은 입력한 방문만 합산해요. 항목을 누르면 해당 방문을 볼 수 있어요.'),
                    if (findings.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(22),
                        child: Text('조건에 맞는 기록이 없어요. 기간을 바꿔 보세요.'),
                      ),
                    if (findings.length > 1)
                      TextButton.icon(
                        onPressed: () => setState(() => reverse = !reverse),
                        icon: const Icon(Icons.swap_vert),
                        label: Text(reverse ? '기본 순서' : '역순 보기'),
                      ),
                  ],
                );
              final f = findings[reverse ? findings.length - i : i - 1];
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: mint,
                    foregroundColor: forest,
                    child: Text('$i'),
                  ),
                  title: Text(friendlyDates(f.name)),
                  subtitle: Text(friendlyDates(f.value)),
                  trailing: f.rows.isEmpty
                      ? null
                      : const Icon(Icons.chevron_right),
                  onTap: f.rows.isEmpty
                      ? null
                      : () async {
                          final reload = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EvidenceList(
                                api: widget.api,
                                rows: f.rows,
                                title: f.name,
                                range: widget.range,
                              ),
                            ),
                          );
                          if (mounted && reload == true)
                            Navigator.pop(context, true);
                        },
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
