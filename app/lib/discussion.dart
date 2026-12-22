import 'page_layout.dart';
import 'diary_navigation.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';

String _failure(Object e) =>
    e is ApiFailure ? e.message : '연결을 확인하고 다시 시도해 주세요.';

Future<void> reportContent(
  BuildContext context,
  DiaryApi api,
  String type,
  String id,
) async {
  final sent = await showDialog<bool>(
    context: context,
    builder: (_) => _ReportDialog(api: api, type: type, id: id),
  );
  if (sent == true && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('신고가 접수됐어요.')));
  }
}

class _ReportDialog extends StatefulWidget {
  const _ReportDialog({
    required this.api,
    required this.type,
    required this.id,
  });
  final DiaryApi api;
  final String type;
  final String id;
  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  final reason = TextEditingController();
  String key = requestKey();
  bool sending = false;
  String? error;

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (reason.text.trim().isEmpty) {
      setState(() => error = '신고 사유를 입력해 주세요.');
      return;
    }
    setState(() {
      sending = true;
      error = null;
    });
    try {
      await widget.api.post('/reports', {
        'entityType': widget.type,
        'entityId': widget.id,
        'reason': reason.text.trim(),
      }, key);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          sending = false;
          error = _failure(e);
        });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.type == 'comment' ? '댓글 신고' : '리뷰 신고'),
    content: SingleChildScrollView(
      child: TextField(
        controller: reason,
        enabled: !sending,
        onChanged: (_) => key = requestKey(),
        maxLength: 1000,
        buildCounter: lateCounter,
        maxLines: 4,
        decoration: InputDecoration(labelText: '신고 사유', errorText: error),
      ),
    ),
    actions: [
      TextButton(
        onPressed: sending ? null : () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      FilledButton(
        onPressed: sending ? null : send,
        child: const Text('신고 접수'),
      ),
    ],
  );
}

class Discussion extends StatefulWidget {
  const Discussion({
    super.key,
    required this.api,
    required this.reviewId,
    required this.viewer,
  });
  final DiaryApi api;
  final String reviewId;
  final String? viewer;
  @override
  State<Discussion> createState() => _DiscussionState();
}

class _DiscussionState extends State<Discussion> {
  final draft = TextEditingController();
  final scroll = ScrollController();
  final items = <Json>[];
  String? next;
  String? error;
  bool busy = false;
  bool loaded = false;
  String key = requestKey();
  String get path => '/reviews/${widget.reviewId}/comments';

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    draft.dispose();
    scroll.dispose();
    super.dispose();
  }

  void failed(Object e) {
    if (!mounted) return;
    setState(() {
      error = _failure(e);
      busy = false;
      if (e is ApiFailure && [401, 403, 404].contains(e.status)) {
        items.clear();
        loaded = false;
        next = null;
      }
    });
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.get(
        next == null ? path : '$path?cursor=${Uri.encodeQueryComponent(next!)}',
      );
      if (!mounted) return;
      setState(() {
        items.addAll(objects(result['items']));
        next = result['nextCursor'] as String?;
        loaded = true;
        busy = false;
      });
    } catch (e) {
      failed(e);
    }
  }

  Future<void> send() async {
    if (draft.text.trim().isEmpty) {
      setState(() => error = '댓글을 입력해 주세요.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final comment = await widget.api.post(path, {
        'body': draft.text.trim(),
      }, key);
      if (!mounted) return;
      setState(() {
        key = requestKey();
        draft.clear();
        items.removeWhere((it) => it['id'] == comment['id']);
        items.insert(0, comment);
        busy = false;
      });
      if (scroll.hasClients) scroll.jumpTo(0);
    } catch (e) {
      failed(e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: DetailNavigation(
      busy: busy,
      hasDraft: () => draft.text.trim().isNotEmpty,
    ),
    appBar: AppBar(title: const Text('댓글')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            children: [
              if (busy) const LinearProgressIndicator(),
              Expanded(
                child: ListView.builder(
                  controller: scroll,
                  itemCount: items.length + 1,
                  itemBuilder: (_, i) {
                    if (i == items.length) {
                      if (busy) return const SizedBox.shrink();
                      if (!loaded || next != null)
                        return TextButton(
                          onPressed: load,
                          child: Text(loaded ? '댓글 더 보기' : '다시 시도'),
                        );
                      return items.isEmpty
                          ? const Center(child: Text('아직 댓글이 없어요.'))
                          : const SizedBox.shrink();
                    }
                    final item = items[i];
                    return ListTile(
                      title: Text(item['nickname'] as String),
                      subtitle: Text(item['body'] as String),
                      trailing:
                          widget.viewer != null &&
                              widget.viewer != item['memberId']
                          ? TextButton(
                              onPressed: () => reportContent(
                                context,
                                widget.api,
                                'comment',
                                item['id'] as String,
                              ),
                              child: const Text('신고'),
                            )
                          : null,
                    );
                  },
                ),
              ),
              if (error != null) Text(error!),
              if (widget.viewer == null)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('로그인하면 댓글을 남길 수 있어요.'),
                )
              else
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: draft,
                          enabled: loaded && !busy,
                          maxLength: 500,
                          buildCounter: lateCounter,
                          maxLines: 2,
                          onChanged: (_) => key = requestKey(),
                          decoration: const InputDecoration(labelText: '댓글 쓰기'),
                        ),
                      ),
                      TextButton(
                        onPressed: loaded && !busy ? send : null,
                        child: const Text('등록'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
