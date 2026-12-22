import 'page_layout.dart';
import 'personal_map.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'naver_map.dart';
import 'public_store.dart';

const _plans = {'saved': '미분류', 'want': '가고 싶어요', 'again': '다시 갈래요'};

class FavoriteDetails extends StatefulWidget {
  const FavoriteDetails({
    super.key,
    required this.api,
    required this.ids,
    required this.details,
    required this.onChanged,
  });
  final DiaryApi api;
  final List<String> ids;
  final Json details;
  final ValueChanged<Json> onChanged;
  @override
  State<FavoriteDetails> createState() => _FavoriteDetailsState();
}

class _FavoriteDetailsState extends State<FavoriteDetails> {
  String filter = 'all', term = '';
  final search = TextEditingController();
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  bool loading = false;
  Future<void> refresh() async {
    if (loading) return;
    setState(() => loading = true);
    try {
      final data = await widget.api.get('/me/favorites');
      if (mounted) widget.onChanged(data);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('즐겨찾기를 다시 불러오지 못했어요.')));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> edit(String id, Json data) async {
    final result = await showDialog<Json>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _FavoriteEditor(api: widget.api, id: id, data: data),
    );
    if (!mounted || result == null) return;
    if (result['reload'] == true) {
      await refresh();
      return;
    }
    widget.onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final ids = widget.ids.where((id) {
      final d = widget.details[id] as Json;
      return (filter == 'all' || d['plan'] == filter) &&
          [
            'name',
            'address',
            'tags',
            'note',
          ].any((key) => (d[key] as String).toLowerCase().contains(term));
    }).toList();
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: ids.length + 1,
      itemBuilder: (context, i) {
        if (i == 0)
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: spaced([
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: search,
                      decoration: const InputDecoration(
                        labelText: '식당·주소·태그·메모 검색',
                      ),
                      onChanged: (value) =>
                          setState(() => term = value.trim().toLowerCase()),
                    ),
                  ),
                  IconButton(
                    onPressed: loading ? null : refresh,
                    icon: const Icon(Icons.refresh),
                    tooltip: '즐겨찾기 새로고침',
                  ),
                ],
              ),
              if (!loading)
                PersonalMapButton(
                  api: widget.api,
                  names: {
                    for (final id in ids)
                      if (widget.details[id]['active'] == true)
                        id: widget.details[id]['name'] as String,
                  },
                ),
              Wrap(
                spacing: 5,
                children: [
                  for (final e in {'all': '전체', ..._plans}.entries)
                    ChoiceChip(
                      label: Text(e.value),
                      selected: filter == e.key,
                      onSelected: (_) => setState(() => filter = e.key),
                    ),
                ],
              ),
              Text(
                ids.isEmpty
                    ? '조건에 맞는 식당이 없어요.'
                    : '${ids.length}곳 · 식당을 누르면 정보를 볼 수 있어요.',
              ),
              if (loading) const LinearProgressIndicator(),
              const SizedBox(height: 6),
            ]),
          );
        final id = ids[i - 1];
        final d = widget.details[id] as Json;
        return Card(
          key: ValueKey(id),
          child: ListTile(
            onTap: loading || d['active'] != true
                ? null
                : () => openPublicStore(context, widget.api, id),
            title: Text(d['name'] as String),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    if (d['active'] != true) '영업 종료 또는 이전',
                    d['address'],
                    if (d['plan'] != 'saved') _plans[d['plan']],
                    if (d['tags'] != '') d['tags'],
                    if (d['note'] != '') d['note'],
                  ].join('\n'),
                ),
                if (d['active'] == true) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.edit_calendar_outlined),
                        label: const Text('방문 기록'),
                        onPressed: loading
                            ? null
                            : () => Navigator.pop(context, <String, dynamic>{
                                'id': id,
                                'name': d['name'],
                                'address': d['address'],
                              }),
                      ),
                      NaverMapButton(d['name'] as String),
                    ],
                  ),
                ],
              ],
            ),
            trailing: IconButton(
              tooltip: '분류와 메모 편집',
              icon: const Icon(Icons.edit_outlined),
              onPressed: loading ? null : () => edit(id, d),
            ),
          ),
        );
      },
    );
  }
}

class _FavoriteEditor extends StatefulWidget {
  const _FavoriteEditor({
    required this.api,
    required this.id,
    required this.data,
  });
  final DiaryApi api;
  final String id;
  final Json data;
  @override
  State<_FavoriteEditor> createState() => _FavoriteEditorState();
}

class _FavoriteEditorState extends State<_FavoriteEditor> {
  late String plan = widget.data['plan'] as String;
  late final tags = TextEditingController(text: widget.data['tags'] as String);
  late final note = TextEditingController(text: widget.data['note'] as String);
  bool busy = false, confirm = false, stale = false;
  String? error;
  @override
  void dispose() {
    tags.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.api.put('/me/favorite-details', {
        'storeId': widget.id,
        'revision': widget.data['revision'],
        'plan': plan,
        'tags': tags.text
            .split(',')
            .map((t) => t.trim())
            .where((t) => t.isNotEmpty)
            .toSet()
            .join(','),
        'note': note.text.trim(),
        'remove': confirm,
      });
      if (mounted) Navigator.pop(context, data);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        stale = e is ApiFailure && e.status == 409;
        error = stale
            ? '다른 기기에서 변경됐어요. 새로 불러오면 작성 중인 내용은 사라져요.'
            : '저장하지 못했어요. 다시 시도해 주세요.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      title: Text(widget.data['name'] as String),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: spaced([
          if (confirm)
            const Text('즐겨찾기에서 해제하면 분류와 태그, 개인 메모가 삭제돼요. 방문 기록은 유지돼요.')
          else ...[
            Wrap(
              spacing: 4,
              children: [
                for (final e in _plans.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: e.key == plan,
                    onSelected: busy
                        ? null
                        : (_) => setState(() => plan = e.key),
                  ),
              ],
            ),
            TextField(
              controller: tags,
              enabled: !busy,
              maxLength: 100,
              buildCounter: lateCounter,
              decoration: const InputDecoration(
                labelText: '태그 (쉼표로 구분)',
                hintText: '혼밥, 가족 모임',
              ),
            ),
            TextField(
              controller: note,
              enabled: !busy,
              maxLength: 500,
              buildCounter: lateCounter,
              maxLines: 3,
              decoration: const InputDecoration(labelText: '나만 보는 메모'),
            ),
          ],
          if (error != null) Text(error!),
          if (busy) const LinearProgressIndicator(),
        ]),
      ),
      actions: [
        if (stale)
          TextButton(
            onPressed: () =>
                Navigator.pop(context, <String, dynamic>{'reload': true}),
            child: const Text('다시 불러오기'),
          )
        else ...[
          if (!confirm)
            TextButton(
              onPressed: busy ? null : () => setState(() => confirm = true),
              child: const Text('즐겨찾기 해제'),
            ),
          TextButton(
            onPressed: busy
                ? null
                : () {
                    if (confirm) {
                      setState(() => confirm = false);
                    } else {
                      Navigator.pop(context);
                    }
                  },
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: busy ? null : submit,
            child: Text(confirm ? '해제 확인' : '저장'),
          ),
        ],
      ],
    ),
  );
}
