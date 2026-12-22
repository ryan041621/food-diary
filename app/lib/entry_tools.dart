import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'won.dart';

int? parsePayment(String raw) {
  final s = raw.trim();
  if (!RegExp(r'^(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)$').hasMatch(s))
    return null;
  final value = int.tryParse(s.replaceAll(',', ''));
  return value != null && value <= 2147483647 ? value : null;
}

Future<int?> splitPayment(BuildContext context, String amount) {
  var total = parsePayment(amount), people = 2;
  var touched = amount.trim().isNotEmpty;
  return showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        final valid = total != null && people >= 2 && people <= 999;
        final share = valid ? total! ~/ people : 0,
            extra = valid ? total! % people : 0;
        return AlertDialog(
          scrollable: true,
          title: const Text('내 몫 계산'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: amount,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '전체 결제액'),
                onChanged: (s) => update(() {
                  touched = true;
                  total = parsePayment(s);
                }),
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: '2',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '인원 수'),
                onChanged: (s) =>
                    update(() => people = int.tryParse(s, radix: 10) ?? 0),
              ),
              const SizedBox(height: 12),
              Text(
                !touched
                    ? '전체 결제액을 입력하면 한 사람 몫을 계산해요.'
                    : !valid
                    ? '총액과 인원 수(2~999명)를 확인해 주세요.'
                    : extra == 0
                    ? '모두 ${won(share)}씩 내요.'
                    : '${people - extra}명은 ${won(share)}, $extra명은 ${won(share + 1)}씩 내요.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('취소'),
            ),
            if (valid)
              for (final n in [share, if (extra > 0) share + 1])
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, n),
                  child: Text('${won(n)} 입력'),
                ),
          ],
        );
      },
    ),
  );
}

const visitOrders = ['최근순', '오래된 순', '식당 이름순', '높은 금액순', '낮은 금액순'];
List<Json> orderedVisits(Iterable<Json> visits, String order) {
  final rows = visits.toList();
  if (order == visitOrders.first) return rows;
  rows.sort((a, b) {
    int recent() => (b['recordedDate'] as String).compareTo(a['recordedDate']);
    if (order == '오래된 순') return -recent();
    if (order == '식당 이름순') {
      final n = (a['storeName'] ?? '').toString().compareTo(
        (b['storeName'] ?? '').toString(),
      );
      return n == 0 ? recent() : n;
    }
    final x = a['paidKrw'] as int?, y = b['paidKrw'] as int?;
    if (x == y) return recent();
    if (x == null) return 1;
    if (y == null) return -1;
    return order == '높은 금액순' ? y.compareTo(x) : x.compareTo(y);
  });
  return rows;
}

class VisitOrder extends StatelessWidget {
  const VisitOrder(this.value, this.select, {super.key});
  final String value;
  final ValueChanged<String> select;
  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: '방문 정렬',
    initialValue: value,
    onSelected: select,
    itemBuilder: (_) => [
      for (final o in visitOrders) PopupMenuItem(value: o, child: Text(o)),
    ],
    child: Chip(avatar: const Icon(Icons.sort), label: Text(value)),
  );
}
