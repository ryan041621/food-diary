import 'date_label.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'diary_style.dart';
import 'won.dart';

int daysLeft(String month, DateTime now) {
  final date = koreanDate(now);
  if (!date.startsWith('$month-')) return 0;
  final today = DateTime.parse(date);
  return DateTime.utc(today.year, today.month + 1, 0).day - today.day + 1;
}

class MonthlyBudget extends StatelessWidget {
  const MonthlyBudget({
    super.key,
    required this.month,
    required this.api,
    required this.budget,
    required this.spent,
    required this.missing,
    required this.onChange,
  });
  final String month;
  final DiaryApi api;
  final Json? budget;
  final int spent, missing;
  final ValueChanged<Json> onChange;

  Future<void> edit(BuildContext context) async {
    final result = await showDialog<Json>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _BudgetDialog(month: month, api: api, budget: budget),
    );
    if (context.mounted && result != null) onChange(result);
  }

  @override
  Widget build(BuildContext context) {
    final amount = budget?['amount'] as int?;
    final trial = budget?['version'] == null;
    if (amount == null)
      return OutlinedButton.icon(
        icon: const Icon(Icons.savings_outlined),
        label: Text(trial ? '식비 예산 계산해 보기' : '월 식비 예산 설정'),
        onPressed: () => edit(context),
      );
    final ratio = spent / amount;
    final remaining = amount - spent;
    final days = daysLeft(month, DateTime.now());
    final color = remaining < 0 ? Theme.of(context).colorScheme.error : forest;
    final percent = ratio > 0 && ratio < 0.001
        ? '0.1% 미만'
        : '${((spent * 1000) ~/ amount / 10).toStringAsFixed(1)}%';
    return Card(
      color: remaining < 0
          ? Theme.of(context).colorScheme.errorContainer
          : mint,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '식비 예산 ${won(amount)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: ratio.clamp(0.0, 1.0),
              color: color,
              backgroundColor: Colors.white,
              minHeight: 9,
              borderRadius: BorderRadius.circular(6),
              semanticsLabel: '식비 예산 사용률',
            ),
            const SizedBox(height: 8),
            Text('사용 ${won(spent)} · $percent'),
            Text(
              remaining < 0
                  ? '예산 ${won(-remaining)} 초과'
                  : remaining == 0
                  ? '예산을 모두 사용했어요'
                  : '남은 예산 ${won(remaining)}',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(color: color),
            ),
            if (days > 0)
              Text(
                '오늘 포함 $days일 · 하루 권장 ${won(remaining > 0 ? remaining ~/ days : 0)}',
              ),
            if (missing > 0) Text('결제액 미입력 $missing건은 계산에서 제외했어요.'),
            if (trial) const Text('계산용 예산이에요. 이 화면을 닫으면 사라져요.'),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => edit(context),
                child: const Text('예산 변경'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BudgetDialog extends StatefulWidget {
  const _BudgetDialog({
    required this.month,
    required this.api,
    required this.budget,
  });
  final String month;
  final DiaryApi api;
  final Json? budget;
  @override
  State<_BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends State<_BudgetDialog> {
  late final input = TextEditingController(
    text: widget.budget?['amount']?.toString() ?? '',
  );
  bool busy = false, conflict = false;
  String? error;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> save({bool clear = false}) async {
    if (busy) return;
    final text = input.text.trim();
    final amount = clear ? null : int.tryParse(text.replaceAll(',', ''));
    if (!clear &&
        (!RegExp(r'^(?:[0-9]{1,9}|[0-9]{1,3}(?:,[0-9]{3}){1,2})$')
                .hasMatch(text) ||
            amount == null ||
            amount < 1)) {
      setState(() => error = '1원부터 999,999,999원까지 입력해 주세요.');
      return;
    }
    final version = widget.budget?['version'];
    if (version == null) {
      Navigator.pop(context, {'amount': amount});
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final updated = await widget.api.put('/me/budget', {
        'month': widget.month,
        'amount': amount,
        'version': version,
      });
      if (mounted) Navigator.pop(context, updated);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        conflict = e is ApiFailure && e.status == 409;
        error = conflict
            ? '다른 기기에서 예산이 바뀌었어요. 최신 예산을 확인해 주세요.'
            : '저장 결과를 확인하지 못했어요. 다시 시도해 주세요.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      title: Text('${monthLabel(widget.month)} 식비 예산'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.budget?['version'] == null
                ? '계산만 가능해요. 나의 식생활을 닫으면 예산이 사라져요.'
                : '내 계정에 이 달의 예산만 저장해요. 방문 기록은 바뀌지 않아요.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: input,
            enabled: !busy && !conflict,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '월 예산 (원)',
              hintText: '300,000',
            ),
          ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (busy) const LinearProgressIndicator(),
        ],
      ),
      actions: [
        if (conflict)
          TextButton(
            onPressed: () =>
                Navigator.pop(context, <String, dynamic>{'reload': true}),
            child: const Text('최신 예산 불러오기'),
          )
        else ...[
          if (widget.budget?['amount'] != null)
            TextButton(
              onPressed: busy ? null : () => save(clear: true),
              child: const Text('예산 해제'),
            ),
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: busy ? null : () => save(),
            child: Text(widget.budget?['version'] == null ? '계산하기' : '예산 저장'),
          ),
        ],
      ],
    ),
  );
}
