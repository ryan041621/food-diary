import 'date_label.dart';
import 'page_layout.dart';
import 'food_photo.dart';
import 'diary_style.dart';
import 'diary_navigation.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';

const _actions = {
  'warn': '경고',
  'restrict': '커뮤니티 이용 제한',
  'hold_xp': '방문 XP 보류',
  'release_xp': 'XP 보류 해제',
  'revoke_xp': '방문 XP 회수',
  'accept': '이의 수용',
  'reject': '이의 기각',
  'appeal': '이의 신청',
  'hide': '숨김',
  'restore': '숨김 해제',
  'dismiss': '조치 없이 종결',
};
const _targets = {
  'review': '리뷰',
  'comment': '댓글',
  'member': '회원',
  'store': '식당',
  'menu': '메뉴',
};

String _time(String value) {
  final local = DateTime.parse(value).toUtc().add(const Duration(hours: 9));
  final text = local.toIso8601String();
  return '${dayLabel(text.substring(0, 10))} ${text.substring(11, 16)}';
}

/// What a warning or restriction was about, so an appeal can answer it.
String? _about(Json item) {
  final target = item['target'];
  if (target is! Json) return null;
  final written = target['createdAt'];
  final body = (target['body'] as String? ?? '').trim();
  return [
    [
      _targets[target['type']] ?? '대상',
      target['storeName'],
      target['menuName'],
      if (written is String) '${_time(written)} 작성',
    ].whereType<String>().join(' · '),
    if (body.isNotEmpty) '“$body”',
  ].join('\n');
}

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
      if (e is ApiFailure && e.accessDenied) {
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

  Future<void> compare(Json pair) async {
    late final images = Future.wait([
      for (final field in ['reported', 'candidate'])
        widget.api.photo(
          widget.api.origin
              .resolve("/v1/reviews/${pair[field]}/photo")
              .toString(),
        ),
    ]);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('공개 사진 비교'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "같은 작성자의 다른 방문 사진입니다. 밝기 변화 64개 중 ${pair['distance']}개가 다릅니다.",
                ),
                const Text('구도가 비슷하면 다른 음식도 일치할 수 있어요. 사진 유사도만으로 제재하지 마세요.'),
                FutureBuilder(
                  future: images,
                  builder: (_, state) {
                    if (state.hasError)
                      return const Text('사진을 확인할 수 없어요. 공개 상태가 바뀌었을 수 있습니다.');
                    if (!state.hasData) return const LinearProgressIndicator();
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final (i, bytes) in state.requireData.indexed)
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(i == 0 ? '신고된 리뷰' : '비교 후보'),
                              InteractiveViewer(
                                child: Image.memory(
                                  bytes,
                                  width: 220,
                                  height: 180,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, _, _) =>
                                      const Text('사진을 표시할 수 없어요.'),
                                ),
                              ),
                            ],
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('닫기'),
          ),
        ],
      ),
    );
  }

  String? target;
  List<Json> get filtered => target == null
      ? reports
      : reports.where((r) => r['entityType'] == target).toList();

  /// Closing without action stays apart from penalties; heavy ones are red.
  List<Widget> actions(Json item, String kind, bool held) {
    final open = !closed && item['content'] != null;
    final penalties = [
      if (open && (kind == 'review' || kind == 'comment')) 'hide',
      if (open && ['review', 'comment', 'member'].contains(kind)) 'warn',
      if (!held && open && kind == 'review') 'hold_xp',
      if (open && ['review', 'comment', 'member'].contains(kind)) 'restrict',
      if (open && kind == 'review') 'revoke_xp',
    ];
    final red = Theme.of(context).colorScheme.error;
    return [
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final action in [
            if (!closed) 'dismiss',
            if (held) 'release_xp',
            if (closed && item['canRestore'] == true) 'restore',
          ])
            FilledButton.tonal(
              onPressed: busy ? null : () => decide(item, action),
              child: Text(_actions[action]!),
            ),
        ],
      ),
      if (penalties.isNotEmpty) ...[
        const Divider(height: 28),
        const Text('제재', style: TextStyle(color: muted)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final action in penalties)
              OutlinedButton(
                style: ['restrict', 'revoke_xp'].contains(action)
                    ? OutlinedButton.styleFrom(
                        foregroundColor: red,
                        side: BorderSide(color: red),
                      )
                    : null,
                onPressed: busy ? null : () => decide(item, action),
                child: Text(_actions[action]!),
              ),
          ],
        ),
      ],
    ];
  }

  Widget entry(Json item) {
    final kind = item['entityType'];
    final history = objects(item['history']);
    final held =
        !closed && history.isNotEmpty && history.last['action'] == 'hold_xp';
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
            if (item['photoReviewId'] case final String photo
                when kind == 'review') ...[
              const SizedBox(height: 10),
              FoodPhoto(
                api: widget.api,
                id: photo,
                menuName: '신고된 리뷰',
                publicReview: true,
                height: 200,
                expandable: true,
                fit: BoxFit.contain,
              ),
            ],
            if (held) const Text('방문 XP 보류 중 · 신고 종결 시 보류가 끝납니다.'),
            if (item['photoComparison'] case final Json pair
                when widget.canAct && !closed)
              OutlinedButton(
                onPressed: busy ? null : () => compare(pair),
                child: const Text('유사 사진 비교'),
              ),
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
            if (widget.canAct) ...actions(item, kind as String, held),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: DetailNavigation(busy: busy),
    appBar: AppBar(
      title: Text(widget.canAct ? '신고 검토' : '신고 감사'),
      actions: [
        TextButton(
          onPressed: busy
              ? null
              : () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => SanctionsPage(
                        api: widget.api,
                        admin: true,
                        canAct: widget.canAct,
                      ),
                    ),
                  );
                  if (mounted) await load();
                },
          child: const Text('이의 심사'),
        ),
        PopupMenuButton<String>(
          tooltip: '신고 대상 필터',
          enabled: !busy,
          onSelected: (v) => setState(() => target = v == 'all' ? null : v),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'all', child: Text('전체 대상')),
            for (final pair in _targets.entries)
              PopupMenuItem(value: pair.key, child: Text(pair.value)),
          ],
        ),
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
            if (target != null)
              TextButton(
                onPressed: () => setState(() => target = null),
                child: Text(
                  "불러온 신고 중 ${_targets[target]} ${filtered.length}건 · 필터 해제",
                ),
              ),
            if (busy) const LinearProgressIndicator(),
            Expanded(
              child: ListView.builder(
                key: ValueKey(closed),
                padding: const EdgeInsets.all(12),
                itemCount: filtered.length + 1,
                itemBuilder: (_, i) {
                  if (i < filtered.length) return entry(filtered[i]);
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
  final days = TextEditingController();
  String key = requestKey();
  String? error;
  bool busy = false;

  @override
  void dispose() {
    reason.dispose();
    days.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final duration = int.tryParse(days.text.trim());
    if (widget.action == 'restrict' &&
        (duration == null || duration < 1 || duration > 365)) {
      setState(() => error = '제한 기간은 1~365일로 입력해 주세요.');
      return;
    }
    if (reason.text.trim().isEmpty) {
      setState(() => error = '사유를 입력해 주세요.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final filing = widget.action == 'appeal';
      final deciding = ['accept', 'reject'].contains(widget.action);
      final path = filing
          ? '/appeals'
          : deciding
          ? "/admin/appeals/${widget.item['appealId']}/actions"
          : "/admin/reports/${widget.item['id']}/actions";
      await widget.api.post(path, {
        'reason': reason.text.trim(),
        if (filing)
          'sanctionId': widget.item['id']
        else ...{
          'action': widget.action,
          'expectedVersion': widget.item['version'],
          if (widget.action == 'restrict') 'days': duration,
        },
      }, key);
      if (mounted)
        Navigator.pop(context, filing ? '이의 신청을 접수했어요.' : '처리 이력을 저장했어요.');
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
    title: Text(
      widget.action == 'appeal'
          ? '이의 신청하기'
          : '${_actions[widget.action]} 처리할까요?',
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: spaced([
          if (widget.action == 'appeal')
            if (_about(widget.item) case final String about) Text(about),
          if (widget.action == 'restrict') ...[
            const Text('공개 리뷰 등록과 공개 전환, 댓글, 팔로우, 좋아요를 제한합니다.'),
            TextField(
              controller: days,
              enabled: !busy,
              keyboardType: TextInputType.number,
              onChanged: (_) => key = requestKey(),
              decoration: const InputDecoration(labelText: '제한 기간 (일)'),
            ),
          ],
          if (widget.action == 'hold_xp')
            const Text('신고는 검토 중으로 유지합니다. 이 방문의 XP를 개인 성장과 순위에서 잠시 제외합니다.'),
          if (widget.action == 'release_xp')
            const Text('신고는 검토 중으로 유지합니다. 유효한 방문 XP가 다시 반영됩니다.'),
          if (widget.action == 'revoke_xp')
            const Text('이 리뷰가 속한 방문의 기본 XP와 인증 보너스를 회수합니다.'),
          if ([
            'warn',
            'restrict',
            'revoke_xp',
            'accept',
            'reject',
          ].contains(widget.action))
            const Text('사유가 해당 회원에게 표시됩니다. 신고자 정보는 입력하지 마세요.'),
          if (widget.action == 'restore')
            const Text('작성자가 공개한 콘텐츠는 다시 노출될 수 있어요.'),
          TextField(
            controller: reason,
            enabled: !busy,
            maxLength: 1000,
            buildCounter: lateCounter,
            maxLines: 4,
            onChanged: (_) => key = requestKey(),
            decoration: InputDecoration(
              labelText: widget.action == 'appeal' ? '이의 신청 사유' : '처리 근거',
              errorText: error,
            ),
          ),
        ]),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      FilledButton(
        onPressed: busy ? null : submit,
        child: Text(widget.action == 'appeal' ? '보내기' : '확인'),
      ),
    ],
  );
}

class SanctionsPage extends StatefulWidget {
  const SanctionsPage({
    super.key,
    required this.api,
    this.admin = false,
    this.canAct = false,
  });
  final DiaryApi api;
  final bool admin;
  final bool canAct;

  @override
  State<SanctionsPage> createState() => _SanctionsPageState();
}

class _SanctionsPageState extends State<SanctionsPage> {
  Future<Json>? data;

  void refresh() => setState(() {
    data = null;
  });
  Future<void> open(Json item, String action) async {
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _Decision(api: widget.api, item: item, action: action),
    );
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result)));
    refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: const DetailNavigation(),
    appBar: AppBar(
      title: Text(widget.admin ? '이의 심사' : '내 이용 내역'),
      actions: [
        IconButton(
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
          tooltip: '새로고침',
        ),
      ],
    ),
    body: FutureBuilder<Json>(
      future: data ??= widget.api.get(
        widget.admin ? '/admin/appeals' : '/me/sanctions',
      ),
      builder: (_, snapshot) {
        if (snapshot.connectionState != ConnectionState.done)
          return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError)
          return Center(
            child: TextButton(
              onPressed: refresh,
              child: const Text('내역 다시 불러오기'),
            ),
          );
        final rows = objects(snapshot.requireData['items']);
        if (rows.isEmpty)
          return Center(
            child: Text(widget.admin ? '심사할 이의 신청이 없어요.' : '받은 조치가 없어요.'),
          );
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: rows.length,
              itemBuilder: (_, i) {
                final item = rows[i];
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "${_actions[item['kind']]} · ${_time(item['createdAt'] as String)}",
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (_about(item) case final String about)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(about),
                          ),
                        Text("사유 · ${item['reason']}"),
                        if (item['expiresAt'] case final String expires)
                          Text("제한 종료 · ${_time(expires)} (한국 시간)"),
                        if (item['xp'] != null) Text("대상 XP · ${item['xp']}"),
                        if (item['appeal'] != null)
                          Text("신청 사유 · ${item['appeal']}"),
                        if (item['decision'] != null)
                          Text(
                            "${_actions[item['decision']]} · ${item['decisionReason']}",
                          )
                        else if (widget.admin && widget.canAct)
                          Wrap(
                            children: [
                              for (final action in ['accept', 'reject'])
                                TextButton(
                                  onPressed: () => open(item, action),
                                  child: Text(_actions[action]!),
                                ),
                            ],
                          )
                        else if (item['appealId'] == null)
                          TextButton(
                            onPressed: () => open(item, 'appeal'),
                            child: const Text('이의 신청하기'),
                          )
                        else
                          const Text('심사 대기 중'),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    ),
  );
}
