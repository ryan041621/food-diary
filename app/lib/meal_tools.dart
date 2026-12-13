import 'package:material_ui/material_ui.dart';

import 'diary_style.dart';
import 'won.dart';

class MealTool {
  const MealTool(this.name, this.hint, this.fields, this.result);
  final String name, hint;
  final List<String> fields;
  final String Function(List<int>) result;
  String calculate(List<String> raw) {
    final values = <int>[];
    for (final (i, text) in raw.indexed) {
      final v = text.trim();
      final n = int.tryParse(v.replaceAll(',', ''));
      if (!RegExp(r'^(?:[0-9]{1,9}|[0-9]{1,3}(?:,[0-9]{3}){1,2})$')
              .hasMatch(v) ||
          n == null ||
          (fields[i].contains('%') && n > 100) ||
          (!fields[i].startsWith('선택') && n == 0)) {
        throw FormatException('${fields[i]} 값을 확인해 주세요.');
      }
      values.add(n);
    }
    return result(values);
  }
}

String split(int total, int people) {
  final cost = total ~/ people, plus = total % people;
  return plus == 0
      ? '1인당 ${won(cost)}'
      : '$plus명은 ${won(cost + 1)}, ${people - plus}명은 ${won(cost)}';
}

int left(int n) => n < 0 ? 0 : n;
final mealTools = [
  MealTool('더치페이', '1원 단위까지 빠짐없이 나눠요.', [
    '총 결제액 (원)',
    '인원 (명)',
  ], (v) => split(v[0], v[1])),
  MealTool(
    '각자 메뉴와 공용 비용',
    '내 메뉴에 공용 요리와 배달비의 내 몫을 더해요.',
    ['내 메뉴 (원)', '공용 비용 (원)', '나눌 인원 (명)'],
    (v) =>
        '내 몫 약 ${won(v[0] + (v[1] / v[2]).round())} · 공용 비용은 ${split(v[1], v[2])}',
  ),
  MealTool(
    '선결제 정산',
    '균등 분담 시 내가 이미 낸 금액과 비교해요.',
    ['식사 총액 (원)', '참여 인원 (명)', '내가 낸 금액 (원)'],
    (v) {
      if (v[2] > v[0]) throw const FormatException('선결제액은 총액 이하여야 해요.');
      final diff = v[2] - (v[0] / v[1]).round();
      return diff == 0
          ? '정산 완료'
          : '${diff > 0 ? "받을 금액" : "더 낼 금액"} 약 ${won(diff.abs())}';
    },
  ),
  MealTool(
    '할인 쿠폰 비교',
    '정액 쿠폰과 최대 할인액이 있는 정률 쿠폰을 비교해요. 소수점 이하는 버려요.',
    ['주문액 (원)', '정액 할인 (원)', '할인율 (%)', '최대 할인액 (원)'],
    (v) {
      final a = left(v[0] - v[1]),
          b = v[0] - (v[0] * v[2] ~/ 100).clamp(0, v[3]);
      return '정액 ${won(a)} · 정률 ${won(b)}\n${a == b ? "동일한 가격" : "${a < b ? "정액" : "정률"}이 ${won((a - b).abs())} 저렴해요"}';
    },
  ),
  MealTool(
    '포장과 배달 비교',
    '배달료와 포장 할인을 반영해요.',
    ['배달 메뉴값 (원)', '선택 배달료 (원)', '포장 메뉴값 (원)', '선택 포장 할인 (원)'],
    (v) {
      final a = v[0] + v[1], b = left(v[2] - v[3]);
      return '배달 ${won(a)} · 포장 ${won(b)}\n${a == b ? "비용이 같아요" : "${a < b ? "배달" : "포장"}이 ${won((a - b).abs())} 저렴해요"}';
    },
  ),
  MealTool(
    '최소 주문 금액',
    '주문 조건과 배달료를 포함한 최소 결제액을 구해요.',
    ['장바구니 (원)', '최소 주문액 (원)', '선택 배달료 (원)'],
    (v) {
      final more = left(v[1] - v[0]);
      return '추가 주문 ${won(more)} · 최소 결제 ${won(v[0] + more + v[2])}';
    },
  ),
  MealTool(
    '100g당 가격 비교',
    '두 가지 용량의 실질 가격을 비교해요.',
    ['A 가격 (원)', 'A 중량 (g)', 'B 가격 (원)', 'B 중량 (g)'],
    (v) {
      final a = v[0] * 100 / v[1], b = v[2] * 100 / v[3];
      return '100g당 A ${a.toStringAsFixed(2)}원 · B ${b.toStringAsFixed(2)}원\n${a == b ? "같은 단가" : "${a < b ? "A" : "B"}의 단가가 낮아요"}';
    },
  ),
  MealTool(
    '월 식권 손익분기',
    '정기권이 낱장보다 비싸지 않은 최소 이용 횟수를 계산해요.',
    ['정기권 (원)', '한 끼 정상가 (원)', '예상 이용 횟수 (회)'],
    (v) {
      final diff = BigInt.from(v[1]) * BigInt.from(v[2]) - BigInt.from(v[0]);
      return '월 ${(v[0] / v[1]).ceil()}회부터 · 예상 ${diff.abs()}원 ${diff.isNegative ? "추가 부담" : "절약"}';
    },
  ),
  MealTool('남은 예산으로 가능한 식사', '같은 가격으로 몇 번 더 먹을 수 있는지 확인해요.', [
    '남은 예산 (원)',
    '예상 한 끼 (원)',
  ], (v) => '${v[0] ~/ v[1]}끼 가능 · 잔액 ${won(v[0] % v[1])}'),
  MealTool(
    '모임 메뉴 단가 한도',
    '고정 비용을 뺀 뒤 인당 쓸 수 있는 최대 금액을 계산해요.',
    ['모임 예산 (원)', '선택 고정 비용 (원)', '모임 인원 (명)'],
    (v) => v[0] < v[1]
        ? '고정 비용만으로 ${won(v[1] - v[0])} 초과'
        : '한 명당 최대 ${won((v[0] - v[1]) ~/ v[2])}',
  ),
];

class MealTools extends StatelessWidget {
  const MealTools({super.key});
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      const SectionTitle(Icons.calculate_outlined, '식비 계산기'),
      const Text('계산값은 방문이나 지출에 저장하지 않아요. 선택 항목은 0원으로 계산할 수 있어요.'),
      for (final tool in mealTools)
        Card(
          child: ListTile(
            title: Text(tool.name),
            subtitle: Text(tool.hint),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => _Calculate(tool),
            ),
          ),
        ),
    ],
  );
}

class _Calculate extends StatefulWidget {
  const _Calculate(this.tool);
  final MealTool tool;
  @override
  State<_Calculate> createState() => _CalculateState();
}

class _CalculateState extends State<_Calculate> {
  late final inputs = widget.tool.fields
      .map(
        (name) => TextEditingController(text: name.startsWith('선택') ? '0' : ''),
      )
      .toList();
  String answer = '';
  @override
  void dispose() {
    for (final c in inputs) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.tool.name),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.tool.hint),
        for (final (i, c) in inputs.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TextField(
              controller: c,
              keyboardType: TextInputType.number,
              onChanged: (_) {
                if (answer.isNotEmpty) setState(() => answer = '');
              },
              decoration: InputDecoration(labelText: widget.tool.fields[i]),
            ),
          ),
        if (answer.isNotEmpty)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                answer,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('닫기'),
      ),
      FilledButton(
        onPressed: () => setState(() {
          FocusScope.of(context).unfocus();
          try {
            answer = widget.tool.calculate(inputs.map((c) => c.text).toList());
          } on FormatException catch (e) {
            answer = e.message;
          }
        }),
        child: const Text('계산하기'),
      ),
    ],
  );
}
