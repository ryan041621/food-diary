import 'diary_navigation.dart';
import 'won.dart';

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'page_layout.dart';

class MenuQueue extends StatefulWidget {
  const MenuQueue({super.key, required this.api});
  final DiaryApi api;
  @override
  State<MenuQueue> createState() => _MenuQueueState();
}

class _MenuQueueState extends State<MenuQueue> {
  final reason = TextEditingController();
  List<Json> items = [];
  bool busy = false;
  String message = '';
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> load({Json? item, bool? approve}) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      if (item != null) {
        await widget.api.post("/admin/menus/${item['id']}", {
          'approve': approve,
          'reason': reason.text.trim(),
        }, requestKey());
        if (!mounted) return;
        message = '검토 결과를 저장했어요. ';
        items.remove(item);
      }
      final result = await widget.api.get('/admin/menus');
      items = objects(result['items']).toList();
    } catch (e) {
      if (!mounted) return;
      if (e is ApiFailure && e.accessDenied) {
        items = [];
        reason.clear();
      }
      message += e is ApiFailure ? e.message : '목록을 다시 확인해 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> decide(Json item, bool approve) async {
    reason.clear();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("${item['name']} · ${approve ? '승인' : '반려'}"),
        content: TextField(
          controller: reason,
          maxLength: 500,
          buildCounter: lateCounter,
          decoration: const InputDecoration(labelText: '검토 사유 (필수)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () {
              if (reason.text.trim().isNotEmpty) Navigator.pop(ctx, true);
            },
            child: const Text('결정 저장'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await load(item: item, approve: approve);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: DetailNavigation(busy: busy),
    appBar: AppBar(
      title: const Text('메뉴 제안 검토'),
      actions: [
        IconButton(
          onPressed: busy ? null : load,
          icon: const Icon(Icons.refresh),
          tooltip: '대기 목록 새로고침',
        ),
      ],
    ),
    body: PageWidth(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (message.isNotEmpty) Text(message),
          if (items.isEmpty && !busy && message.isEmpty)
            const Text('검토할 메뉴가 없어요.'),
          for (final item in items)
            ExpansionTile(
              key: ValueKey(item['id']),
              title: Text("${item['storeName']} · ${item['name']}"),
              subtitle: Text(
                "${item['address']}\n${item['priceKrw'] == null ? '가격 미입력' : "${won(item['priceKrw'])}"} · 동의 ${item['agreements']} · 이견 ${item['disagreements']}",
              ),
              children: [
                if ((item['storeState'] ?? 'active') != 'active')
                  const Text('이전·병합·폐업 처리된 식당으로 반려만 가능합니다.'),
                for (final id in item['boardIds'] as List)
                  BoardPreview(
                    key: ValueKey(id),
                    api: widget.api,
                    id: id as String,
                  ),
                Wrap(
                  children: [
                    for (final approve in [
                      false,
                      if ((item['storeState'] ?? 'active') == 'active') true,
                    ])
                      TextButton(
                        onPressed: busy ? null : () => decide(item, approve),
                        child: Text(approve ? '승인' : '반려'),
                      ),
                  ],
                ),
              ],
            ),
        ],
      ),
    ),
  );
}

class BoardPreview extends StatefulWidget {
  const BoardPreview({
    super.key,
    required this.api,
    required this.id,
    this.storeEvidence = false,
  });
  final bool storeEvidence;
  final DiaryApi api;
  final String id;
  @override
  State<BoardPreview> createState() => _BoardPreviewState();
}

class _BoardPreviewState extends State<BoardPreview> {
  Future<Uint8List> load() => widget.api.photo(
    widget.api.origin
        .resolve(
          '/v1/${widget.storeEvidence ? 'store-evidence' : 'menu-boards'}/${widget.id}',
        )
        .toString(),
  );
  late var photo = load();
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: photo,
    builder: (_, state) {
      if (state.hasError)
        return TextButton(
          onPressed: () => setState(() {
            photo = load();
          }),
          child: Text(widget.storeEvidence ? '간판 사진 다시 불러오기' : '메뉴판 다시 불러오기'),
        );
      if (!state.hasData) return const LinearProgressIndicator();
      return SizedBox(
        height: 320,
        child: InteractiveViewer(
          maxScale: 5,
          child: Image.memory(
            state.requireData,
            semanticLabel: widget.storeEvidence ? '간판 사진' : '제안 메뉴판',
          ),
        ),
      );
    },
  );
}
