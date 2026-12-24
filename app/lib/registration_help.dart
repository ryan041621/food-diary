import 'package:material_ui/material_ui.dart';

import 'naver_result.dart';

// Display only. Never use this data to seed a controller or a request.
typedef StoreReference = ({String title, String address, String link});

class RegistrationHelp extends StatelessWidget {
  const RegistrationHelp({
    super.key,
    required this.reference,
    required this.name,
    required this.address,
    required this.enabled,
    this.onChanged,
    this.manual = true,
  });
  // 공공데이터로 채웠으면 직접 입력 안내를 숨긴다(UI-072).
  final bool manual;

  final StoreReference? reference;
  final TextEditingController name, address;
  final bool enabled;
  final VoidCallback? onChanged;

  Future<void> enterPair(BuildContext context) async {
    final pair = await showDialog<({String name, String address})>(
      context: context,
      builder: (_) => _PairDialog(
        replacing: name.text.isNotEmpty || address.text.isNotEmpty,
      ),
    );
    if (!context.mounted || pair == null) return;
    name.text = pair.name;
    address.text = pair.address;
    onChanged?.call();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (reference case final ref?)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '네이버 지역 검색 · 선택한 식당',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              Text(ref.title, style: Theme.of(context).textTheme.titleMedium),
              Text(ref.address.isEmpty ? '주소 정보 없음' : ref.address),
              naverSourceLink('원본 링크', ref.link),
            ],
          ),
        ),
      if (manual) ...[
        const Text('간판이나 영수증에서 직접 확인한 이름과 주소를 입력해 주세요.'),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: enabled ? () => enterPair(context) : null,
            icon: const Icon(Icons.content_paste),
            label: const Text('이름과 주소 한 번에 입력'),
          ),
        ),
      ],
      const SizedBox(height: 8),
    ],
  );
}

class _PairDialog extends StatefulWidget {
  const _PairDialog({required this.replacing});
  final bool replacing;
  @override
  State<_PairDialog> createState() => _PairDialogState();
}

class _PairDialogState extends State<_PairDialog> {
  String text = '';
  String? error;

  void apply() {
    final lines = text
        .split(RegExp(r'[\r\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (lines.length != 2 ||
        lines.first.characters.length > 120 ||
        lines.last.characters.length > 240) {
      setState(() => error = '이름은 120자, 주소는 240자 이내로 두 줄을 입력해 주세요.');
      return;
    }
    Navigator.pop(context, (name: lines.first, address: lines.last));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('이름과 주소 입력'),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('직접 확인한 식당 이름과 주소를 두 줄로 붙여 넣으세요.'),
        const SizedBox(height: 12),
        TextField(
          autofocus: true,
          minLines: 2,
          maxLines: 4,
          onChanged: (s) => setState(() {
            text = s;
            error = null;
          }),
          decoration: InputDecoration(
            hintText: '첫 줄은 식당 이름\n둘째 줄은 주소',
            errorText: error,
            errorMaxLines: 4,
          ),
        ),
        if (widget.replacing) const Text('적용하면 기존 이름과 주소를 바꿔요.'),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      FilledButton(onPressed: apply, child: const Text('입력란에 적용')),
    ],
  );
}
