import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';

class VisitFilters {
  const VisitFilters({this.start, this.end, this.minimum, this.maximum});
  final int? start, end, minimum, maximum;
  bool get active =>
      start != null || end != null || minimum != null || maximum != null;
  bool get amountSet => minimum != null || maximum != null;
  bool includes(Json row) {
    final day = DateTime.parse(row['recordedDate'] as String).day;
    if (day < (start ?? 1) || day > (end ?? 31)) return false;
    final amount = row['paidKrw'];
    return !amountSet ||
        (amount is int &&
            amount >= (minimum ?? 0) &&
            amount <= (maximum ?? 2147483647));
  }
}

class FilterDialog extends StatefulWidget {
  const FilterDialog({super.key, required this.current, required this.month});
  final VisitFilters current;
  final DateTime month;
  @override
  State<FilterDialog> createState() => _FilterDialogState();
}

class _FilterDialogState extends State<FilterDialog> {
  late final inputs = [
    widget.current.start,
    widget.current.end,
    widget.current.minimum,
    widget.current.maximum,
  ].map((n) => TextEditingController(text: n?.toString() ?? '')).toList();
  String? error;
  @override
  void dispose() {
    for (final c in inputs) {
      c.dispose();
    }
    super.dispose();
  }

  void apply() {
    final maxDay = DateTime(widget.month.year, widget.month.month + 1, 0).day;
    final values = inputs.map((c) {
      final v = c.text.trim();
      if (v.isEmpty) return null;
      return RegExp(r'^[0-9]+$').hasMatch(v) ? int.tryParse(v) ?? -1 : -1;
    }).toList();
    final start = values[0] ?? 1,
        end = values[1] ?? maxDay,
        min = values[2] ?? 0,
        max = values[3] ?? 2147483647;
    if (start < 1 || end > maxDay || start > end) {
      setState(() => error = '1일부터 $maxDay일 사이로 순서대로 입력해 주세요.');
    } else if (min < 0 || max > 2147483647 || min > max) {
      setState(() => error = '금액은 0~2,147,483,647원 사이로 작은 값부터 입력해 주세요.');
    } else {
      Navigator.pop(
        context,
        VisitFilters(
          start: values[0],
          end: values[1],
          minimum: values[2],
          maximum: values[3],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text('${widget.month.month}월 상세 검색'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('필요한 조건만 입력하세요. 금액 범위를 지정하면 결제액 미입력 건은 제외돼요.'),
        for (int i = 0; i < 4; i++)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TextField(
              controller: inputs[i],
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: const ['시작일', '종료일', '최소 금액', '최대 금액'][i],
                suffixText: i < 2 ? '일' : '원',
              ),
            ),
          ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, const VisitFilters()),
        child: const Text('초기화'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      FilledButton(onPressed: apply, child: const Text('적용')),
    ],
  );
}
