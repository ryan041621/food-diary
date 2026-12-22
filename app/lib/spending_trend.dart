import 'date_label.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'won.dart';

class SpendingTrend extends StatelessWidget {
  const SpendingTrend({
    super.key,
    required this.month,
    required this.rows,
    required this.history,
    required this.onSelect,
  });
  final DateTime month;
  final List<Json> rows, history;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final amounts = rows.map((r) => r['paidKrw']).whereType<int>();
    final months = {for (final h in history) h['month'] as String: h};
    final series = <({String label, int visits, int count, int sum})>[];
    for (int offset = 0; offset < 6; offset++) {
      final date = DateTime(month.year, month.month - offset);
      if (date.year < 1900) break;
      final label = date.toIso8601String().substring(0, 7);
      final h = months[label];
      series.add((
        label: label,
        visits: offset == 0 ? rows.length : h?['visitCount'] as int? ?? 0,
        count: offset == 0 ? amounts.length : h?['withAmount'] as int? ?? 0,
        sum: offset == 0
            ? amounts.fold<int>(0, (a, b) => a + b)
            : h?['paidKrw'] as int? ?? 0,
      ));
    }
    final peak = series.fold<int>(0, (n, m) => n > m.sum ? n : m.sum);
    final sum = series.fold<int>(0, (n, m) => n + m.sum);
    final count = series.fold<int>(0, (n, m) => n + m.count);
    final missing = series.fold<int>(0, (n, m) => n + m.visits - m.count);
    return ExpansionTile(
      key: ValueKey(month),
      tilePadding: EdgeInsets.zero,
      title: Text('선택한 달까지 ${series.length}개월 지출'),
      subtitle: Text(
        '${count == 0 ? "입력액 없음" : won(sum)}${missing == 0 ? '' : ' · 미입력 $missing건'}',
      ),
      children: [
        const Text('입력한 금액만 합산해요. 다른 달을 누르면 그 달의 통계가 열려요.'),
        for (final (index, m) in series.indexed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            onTap: index == 0 ? null : () => onSelect(-index),
            title: Text(
              '${monthLabel(m.label)} · ${m.visits == 0
                  ? "방문 없음"
                  : m.count == 0
                  ? "금액 미입력"
                  : won(m.sum)}',
            ),
            subtitle: m.visits == 0
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '방문 ${m.visits}건${m.count == 0 || m.count == m.visits ? '' : ' · 미입력 ${m.visits - m.count}건'}',
                      ),
                      if (m.count > 0)
                        LinearProgressIndicator(
                          value: peak == 0 ? 0 : m.sum / peak,
                          semanticsLabel: '최대 월 지출 대비 ${monthLabel(m.label)}',
                        ),
                    ],
                  ),
            trailing: index == 0 ? null : const Icon(Icons.chevron_right),
          ),
      ],
    );
  }
}
