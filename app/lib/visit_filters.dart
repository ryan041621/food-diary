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
    widget.current.minimum,
    widget.current.maximum,
  ].map((n) => TextEditingController(text: n?.toString() ?? '')).toList();
  late int? start = widget.current.start, end = widget.current.end;
  int get lastDay => DateTime(widget.month.year, widget.month.month + 1, 0).day;
  Future<void> pickDays() async {
    final today = DateTime.parse(koreanDate(DateTime.now()));
    final month = widget.month;
    var last = DateTime(month.year, month.month, lastDay);
    if (last.isAfter(today)) last = today;
    DateTime day(int n) =>
        DateTime(month.year, month.month, n.clamp(1, last.day));
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(month.year, month.month),
      lastDate: last,
      initialDateRange: DateTimeRange(
        start: day(start ?? 1),
        end: day(end ?? last.day),
      ),
      helpText: '${month.month}월 중 기간',
      saveText: '적용',
      cancelText: '취소',
      confirmText: '적용',
    );
    if (mounted && picked != null)
      setState(() {
        start = picked.start.day;
        end = picked.end.day;
      });
  }

  String? error;
  @override
  void dispose() {
    for (final c in inputs) {
      c.dispose();
    }
    super.dispose();
  }

  void apply() {
    final values = inputs.map((c) {
      final v = c.text.trim();
      if (v.isEmpty) return null;
      return RegExp(r'^[0-9]+$').hasMatch(v) ? int.tryParse(v) ?? -1 : -1;
    }).toList();
    final min = values[0] ?? 0, max = values[1] ?? 2147483647;
    if (min < 0 || max > 2147483647 || min > max) {
      setState(() => error = '금액은 0~2,147,483,647원 사이로 작은 값부터 입력해 주세요.');
    } else {
      Navigator.pop(
        context,
        VisitFilters(
          start: start,
          end: end,
          minimum: values[0],
          maximum: values[1],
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
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.date_range),
          onPressed: pickDays,
          label: Text(
            start == null && end == null
                ? '기간 고르기'
                : '${widget.month.month}월 ${start ?? 1}일 ~ ${end ?? lastDay}일',
          ),
        ),
        if (start != null || end != null)
          TextButton(
            onPressed: () => setState(() => start = end = null),
            child: const Text('기간 지우기'),
          ),
        for (int i = 0; i < 2; i++)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TextField(
              controller: inputs[i],
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: const ['최소 금액', '최대 금액'][i],
                suffixText: '원',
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
