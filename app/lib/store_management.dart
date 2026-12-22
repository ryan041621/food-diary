import 'page_layout.dart';
import 'date_label.dart';
import 'diary_navigation.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'location_review.dart';

class StoreManagement extends StatefulWidget {
  const StoreManagement({
    super.key,
    required this.api,
    required this.canAct,
    this.onStoreChanged,
  });
  final DiaryApi api;
  final bool canAct;
  final ValueChanged<String>? onStoreChanged;
  @override
  State<StoreManagement> createState() => _StoreManagementState();
}

class _StoreManagementState extends State<StoreManagement> {
  static const labels = {'merge': '중복 병합', 'move': '주소 이전', 'close': '폐업'};
  final query = TextEditingController(),
      reason = TextEditingController(),
      address = TextEditingController();
  List<Json> results = [], history = [];
  Json? source, target;
  // Nothing is preselected: these changes cannot be undone from here.
  String? action;
  String key = requestKey(), message = '';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    run(search);
  }

  @override
  void dispose() {
    query.dispose();
    reason.dispose();
    address.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await task();
    } catch (e) {
      if (!mounted) return;
      if (e is ApiFailure && e.accessDenied) {
        history = [];
        resetForm();
      }
      message += e is ApiFailure ? e.message : '연결을 확인하고 다시 시도해 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> search() async {
    final term = Uri.encodeQueryComponent(query.text.trim());
    results = [];
    history = objects((await widget.api.get('/admin/stores?q=$term'))['items']);
    if (widget.canAct && mounted && (source == null || action == 'merge')) {
      final rows = objects((await widget.api.get('/search?q=$term'))['stores']);
      results = rows.where((r) => r['id'] != source?['id']).toList();
    }
  }

  void resetForm() {
    action = null;
    source = null;
    target = null;
    results = [];
    query.clear();
    reason.clear();
    address.clear();
    key = requestKey();
  }

  String describe(Json item) => "${item['name']} · ${item['address']}";
  Future<void> submit() async {
    if (action == null ||
        reason.text.trim().isEmpty ||
        (action == 'move' && address.text.trim().isEmpty) ||
        (action == 'merge' && target == null)) {
      setState(() => message = '변경 내용과 검토 사유를 입력해 주세요.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${labels[action]} 처리할까요?'),
        content: Text(
          [
            describe(source!),
            if (action == 'merge') '대표 식당 · ${describe(target!)}',
            if (action == 'move') '새 주소 · ${address.text.trim()}',
            reason.text.trim(),
            '기존 방문과 리뷰는 유지합니다. 처리 후 이 화면에서 취소할 수 없어요.',
          ].join('\n\n'),
        ),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('변경 확정'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    await run(() async {
      await widget.api.post("/admin/stores/${source!['id']}", {
        'action': action,
        'reason': reason.text.trim(),
        if (action == 'move') 'address': address.text.trim(),
        if (action == 'merge') 'targetId': target!['id'],
      }, key);
      if (mounted) {
        widget.onStoreChanged?.call(source!['id'] as String);
        Navigator.pop(context, true);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: DetailNavigation(
      busy: busy,
      hasDraft: () => address.text.isNotEmpty || reason.text.isNotEmpty,
    ),
    appBar: AppBar(title: Text(widget.canAct ? '식당 정보 관리' : '식당 변경 이력')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: spaced([
            if (busy) const LinearProgressIndicator(),
            if (source != null) ...[
              Text(
                '변경할 식당 · ${describe(source!)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () {
                        resetForm();
                        run(search);
                      },
                child: const Text('다른 식당 선택'),
              ),
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () async {
                        final saved = await Navigator.push<bool>(
                          context,
                          MaterialPageRoute<bool>(
                            builder: (_) =>
                                StoreLocation(api: widget.api, store: source!),
                          ),
                        );
                        if (mounted && saved == true)
                          Navigator.pop(context, true);
                      },
                child: const Text('식당 위치 검토'),
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final label in labels.entries)
                    ChoiceChip(
                      label: Text(label.value),
                      selected: label.key == action,
                      onSelected: busy
                          ? null
                          : (_) => setState(() {
                              action = label.key;
                              key = requestKey();
                              target = null;
                              message = '';
                            }),
                    ),
                ],
              ),
              if (action == null) const Text('어떤 변경인지 골라 주세요.'),
              if (action == 'move')
                TextField(
                  controller: address,
                  enabled: !busy,
                  maxLength: 240,
                  buildCounter: lateCounter,
                  decoration: const InputDecoration(labelText: '새 주소'),
                  onChanged: (_) => key = requestKey(),
                ),
            ],
            if (source == null || action == 'merge') ...[
              TextField(
                controller: query,
                enabled: !busy,
                maxLength: 120,
                buildCounter: lateCounter,
                onSubmitted: (_) => run(search),
                decoration: InputDecoration(
                  labelText: source == null ? '식당 이름 또는 주소' : '남겨 둘 대표 식당 검색',
                ),
              ),
              OutlinedButton(
                onPressed: busy ? null : () => run(search),
                child: const Text('검색'),
              ),
              if (widget.canAct &&
                  source == null &&
                  results.isEmpty &&
                  !busy &&
                  message.isEmpty)
                const Text('일치하는 영업 중 식당이 없어요.'),
              for (final row in results)
                ListTile(
                  title: Text(row['name'] as String),
                  subtitle: Text(row['address'] as String),
                  onTap: busy
                      ? null
                      : () => setState(() {
                          if (source == null) {
                            source = row;
                            query.clear();
                            results = results.where((r) => r != row).toList();
                          } else {
                            target = row;
                            results = [];
                          }
                          message = '';
                          key = requestKey();
                        }),
                ),
              if (target != null) Text('대표 식당 · ${describe(target!)}'),
            ],
            if (message.isNotEmpty) Text(message),
            if (source != null && action != null) ...[
              TextField(
                controller: reason,
                enabled: !busy,
                maxLength: 500,
                buildCounter: lateCounter,
                onChanged: (_) => key = requestKey(),
                decoration: const InputDecoration(labelText: '검토 사유'),
              ),
              FilledButton(
                onPressed: busy ? null : submit,
                child: const Text('변경 내용 확인'),
              ),
            ] else if (source == null) ...[
              const Divider(),
              const Text('최근 변경 내역'),
              if (history.isEmpty && !busy && message.isEmpty)
                const Text('변경 내역이 없어요.'),
              for (final row in history)
                ListTile(
                  title: Text("${labels[row['action']]} · ${row['name']}"),
                  subtitle: Text(
                    [
                      row['address'],
                      if (row['targetName'] != null)
                        "→ ${row['targetName']} · ${row['targetAddress']}",
                      row['reason'],
                      "${row['reviewer']} · ${dayLabel(koreanDate(DateTime.parse(row['decidedAt'] as String)))}",
                    ].join('\n'),
                  ),
                ),
            ],
          ]),
        ),
      ),
    ),
  );
}
