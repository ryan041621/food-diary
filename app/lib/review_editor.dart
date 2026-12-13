import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';

class ReviewEditor extends StatefulWidget {
  const ReviewEditor({super.key, required this.api, required this.review});
  final DiaryApi api;
  final Json review;
  @override
  State<ReviewEditor> createState() => _ReviewEditorState();
}

class _ReviewEditorState extends State<ReviewEditor> {
  late int stars = widget.review['stars'] as int;
  late final body = TextEditingController(
    text: widget.review['body'] as String?,
  );
  bool busy = false, stale = false;
  String? message;
  @override
  void dispose() {
    body.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await widget.api.editReview(widget.review, stars, body.text.trim());
      if (mounted) Navigator.pop(context, true);
    } on ApiFailure catch (e) {
      stale = e.status == 409 || e.status == 404;
      message = e.message;
    } catch (_) {
      message = '연결을 확인하고 다시 저장해 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      title: const Text('별점·한줄평 수정'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.review['menuName'] as String),
          Text(
            widget.review['visibility'] == 'public'
                ? '수정한 내용도 공개돼요.'
                : '나만 볼 수 있는 리뷰예요.',
          ),
          Wrap(
            children: [
              for (int n = 1; n <= 5; n++)
                IconButton(
                  tooltip: '수정 $n점',
                  onPressed: busy || stale
                      ? null
                      : () => setState(() => stars = n),
                  icon: Icon(
                    n <= stars ? Icons.star : Icons.star_border,
                    color: const Color(0xffbc650c),
                  ),
                ),
            ],
          ),
          TextField(
            controller: body,
            enabled: !busy && !stale,
            maxLength: 1000,
            maxLines: 4,
            decoration: const InputDecoration(labelText: '한줄평 수정'),
          ),
          if (message != null) Text(message!),
          if (busy) const LinearProgressIndicator(),
        ],
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, stale),
          child: Text(stale ? '최신 리뷰 불러오기' : '취소'),
        ),
        if (!stale)
          FilledButton(
            onPressed: busy ? null : save,
            child: const Text('수정 저장'),
          ),
      ],
    ),
  );
}
