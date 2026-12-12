import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';

const _actions = {'hide': '숨김', 'restore': '숨김 해제', 'dismiss': '조치 없이 종결'};
const _targets = {
  'review': '리뷰',
  'comment': '댓글',
  'member': '회원',
  'store': '식당',
  'menu': '메뉴',
};

String _time(String value) =>
    DateTime.parse(value)
        .toUtc()
        .add(const Duration(hours: 9))
        .toIso8601String()
        .substring(0, 16)
        .replaceFirst('T', ' ');

class ReportQueue extends StatefulWidget {
  const ReportQueue({super.key, required this.api, required this.canAct});
  final DiaryApi api;
  final bool canAct;

  @override
  State<ReportQueue> createState() => _ReportQueueState();
}

class _ReportQueueState extends State<ReportQueue> {
  final reports = <Json>[];
  bool busy = false;
  bool closed = false;
  String? cursor;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool more = false}) async {
    if (busy) return;
    setState(() {
      if (!more) {
        cursor = null;
        reports.clear();
      }
      busy = true;
      error = null;
    });
    try {
      final params = Uri(
        queryParameters: {
          'status': closed ? 'closed' : 'pending',
          if (cursor != null) 'cursor': cursor!,
        },
      ).query;
      final data = await widget.api.get('/admin/reports?$params');
      if (!mounted) return;
      reports.addAll(objects(data['items']));
      cursor = data['nextCursor'] as String?;
    } catch (e) {
      if (e is ApiFailure && (e.status == 401 || e.status == 403)) {
        reports.clear();
        cursor = null;
      }
      error = e is ApiFailure ? e.message : '신고 목록을 불러오지 못했어요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> decide(Json item, String action) async {
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _Decision(api: widget.api, item: item, action: action),
    );
    if (result == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result)));
    await load();
  }

  Widget entry(Json item) {
    final kind = item['entityType'];
    final history = objects(item['history']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "${_targets[kind]} · ${_time(item['createdAt'] as String)}",
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text("신고 사유 · ${item['reason']}"),
            const Divider(),
            Text(item['content'] as String? ?? '비공개 또는 삭제된 콘텐츠입니다.'),
            if (history.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('처리 이력 ${history.length}건'),
                children: [
                  for (final event in history)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        "${_actions[event['action']]} · ${event['reason']}",
                      ),
                      subtitle: Text(
                        "${_time(event['recordedAt'] as String)} · 담당자 ${event['actor']}",
                      ),
                    ),
                ],
              ),
            if (widget.canAct)
              Wrap(
                spacing: 8,
                children: [
                  for (final action in [
                    if (!closed &&
                        (kind == 'review' || kind == 'comment') &&
                        item['content'] != null)
                      'hide',
                    if (!closed) 'dismiss',
                    if (closed && item['canRestore'] == true) 'restore',
                  ])
                    OutlinedButton(
                      onPressed: busy ? null : () => decide(item, action),
                      child: Text(_actions[action]!),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.canAct ? '신고 검토' : '신고 감사'),
      actions: [
        IconButton(
          onPressed: busy ? null : () => load(),
          tooltip: '새로고침',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final completed in [false, true])
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child: ChoiceChip(
                      label: Text(completed ? '처리 완료' : '검토 대기'),
                      selected: closed == completed,
                      onSelected: busy
                          ? null
                          : (_) {
                              closed = completed;
                              load();
                            },
                    ),
                  ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            Expanded(
              child: ListView.builder(
                key: ValueKey(closed),
                padding: const EdgeInsets.all(12),
                itemCount: reports.length + 1,
                itemBuilder: (_, i) {
                  if (i < reports.length) return entry(reports[i]);
                  if (busy) return const SizedBox.shrink();
                  if (error != null)
                    return Column(
                      children: [
                        Text(error!),
                        TextButton(
                          onPressed: () => load(more: cursor != null),
                          child: const Text('다시 시도'),
                        ),
                      ],
                    );
                  if (cursor != null)
                    return TextButton(
                      onPressed: () => load(more: true),
                      child: const Text('더 보기'),
                    );
                  return reports.isEmpty
                      ? const Center(child: Text('신고 내역이 없어요.'))
                      : const SizedBox.shrink();
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Decision extends StatefulWidget {
  const _Decision({
    required this.api,
    required this.item,
    required this.action,
  });
  final DiaryApi api;
  final Json item;
  final String action;
  @override
  State<_Decision> createState() => _DecisionState();
}

class _DecisionState extends State<_Decision> {
  final reason = TextEditingController();
  String key = requestKey();
  String? error;
  bool busy = false;

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (reason.text.trim().isEmpty) {
      setState(() => error = '처리 근거를 입력해 주세요.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.post("/admin/reports/${widget.item['id']}/actions", {
        'action': widget.action,
        'reason': reason.text.trim(),
        'expectedVersion': widget.item['version'],
      }, key);
      if (mounted) Navigator.pop(context, '처리 이력을 저장했어요.');
    } catch (e) {
      if (!mounted) return;
      if (e is ApiFailure && [401, 403, 404, 409].contains(e.status)) {
        Navigator.pop(context, e.message);
        return;
      }
      setState(() {
        busy = false;
        error = e is ApiFailure ? e.message : '연결을 확인하고 다시 시도해 주세요.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${_actions[widget.action]} 처리할까요?'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.action == 'restore')
            const Text('작성자가 공개한 콘텐츠는 다시 노출될 수 있어요.'),
          TextField(
            controller: reason,
            enabled: !busy,
            maxLength: 1000,
            maxLines: 4,
            onChanged: (_) => key = requestKey(),
            decoration: InputDecoration(labelText: '처리 근거', errorText: error),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      FilledButton(onPressed: busy ? null : submit, child: const Text('확인')),
    ],
  );
}
