import 'date_label.dart';
import 'diary_navigation.dart';

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'meal_photo.dart';
import 'visit_editor.dart';

class ExpenseEditor extends StatefulWidget {
  const ExpenseEditor({
    super.key,
    required this.api,
    required this.visitId,
    this.pickPhoto,
  });
  final DiaryApi api;
  final String visitId;
  final Future<MealPhoto?> Function()? pickPhoto;
  @override
  State<ExpenseEditor> createState() => _ExpenseEditorState();
}

class _ExpenseEditorState extends State<ExpenseEditor> {
  final amount = TextEditingController();
  Json? visit;
  bool busy = false, remove = false, conflict = false;
  String message = '';
  MealPhoto? selected;
  String? uploadId;
  Future<Uint8List>? preview;

  @override
  void initState() {
    super.initState();
    run(load);
  }

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await action();
    } on ApiFailure catch (e) {
      message = e.message;
      conflict = e.status == 409;
    } catch (_) {
      message = '연결을 확인하고 다시 시도해 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() async {
    final current = await widget.api.get('/visits/${widget.visitId}');
    if (!mounted) return;
    visit = current;
    amount.text = current['paidKrw']?.toString() ?? '';
    remove = false;
    conflict = false;
    selected = null;
    uploadId = null;
    preview = null;
  }

  Future<void> pick() async {
    final photo =
        await (widget.pickPhoto?.call() ??
            pickMealPhoto(limit: widget.api.photoPilot ? 512 : 1024));
    if (!mounted || photo == null) return;
    selected = photo;
    uploadId = photoIdKey();
    remove = false;
  }

  Future<void> save() async {
    final raw = amount.text.trim();
    final paid = int.tryParse(raw);
    if (raw.isNotEmpty &&
        (!RegExp(r'^[0-9]+$').hasMatch(raw) ||
            paid == null ||
            paid > 2147483647)) {
      setState(() => message = '결제액을 0원 이상의 정수로 입력해 주세요.');
      return;
    }
    if (remove) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('영수증을 삭제할까요?'),
          content: const Text('저장한 영수증은 복구할 수 없어요.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('취소'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('삭제'),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
    }
    await run(() => persist(paid));
  }

  Future<void> persist(int? paid) async {
    if (selected != null) {
      await widget.api.putReceipt(uploadId!, selected!);
      if (!mounted) return;
    }
    final patch = <String, dynamic>{
      if (paid != visit!['paidKrw']) 'paidKrw': paid,
      if (remove || selected != null) 'receiptUploadId': uploadId,
    };
    if (patch.isNotEmpty)
      await widget.api.editExpense(
        widget.visitId,
        visit!['expenseVersion'] as int,
        patch,
      );
    if (mounted) Navigator.pop(context, patch.isNotEmpty);
  }

  Widget receipt(Uint8List bytes) => SizedBox(
    height: 300,
    child: InteractiveViewer(
      maxScale: 6,
      child: Image.memory(
        bytes,
        semanticLabel: '비공개 영수증',
        errorBuilder: (_, _, _) => const Text('영수증을 표시할 수 없어요.'),
      ),
    ),
  );
  Widget existing(String id) {
    Future<Uint8List> read() => widget.api.photo(
      widget.api.origin.resolve('/v1/receipts/$id').toString(),
    );
    return FutureBuilder<Uint8List>(
      future: preview ??= read(),
      builder: (_, state) {
        if (state.hasError)
          return TextButton(
            onPressed: () => setState(() {
              preview = null;
            }),
            child: const Text('영수증 다시 불러오기'),
          );
        if (!state.hasData) return const LinearProgressIndicator();
        return receipt(state.requireData);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final old = visit?['receiptUploadId'] as String?;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        bottomNavigationBar: DetailNavigation(
          busy: busy,
          hasDraft: () =>
              remove ||
              selected != null ||
              amount.text.trim() != (visit?['paidKrw']?.toString() ?? ''),
        ),
        appBar: AppBar(title: const Text('방문 · 지출 수정')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (visit != null) ...[
                          Text(
                            "${visit!['storeName']} · ${dayLabel(visit!['recordedDate'] as String)}",
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (visit!.containsKey('canMove'))
                            OutlinedButton(
                              onPressed: busy
                                  ? null
                                  : () async {
                                      if (remove ||
                                          selected != null ||
                                          amount.text.trim() !=
                                              (visit!['paidKrw']?.toString() ??
                                                  '')) {
                                        setState(
                                          () => message =
                                              '지출 변경을 먼저 저장하거나 취소해 주세요.',
                                        );
                                        return;
                                      }
                                      final changed =
                                          await Navigator.push<bool>(
                                            context,
                                            MaterialPageRoute<bool>(
                                              builder: (_) => VisitEditor(
                                                api: widget.api,
                                                visit: visit!,
                                              ),
                                            ),
                                          );
                                      if (context.mounted && changed == true)
                                        Navigator.pop(context, true);
                                    },
                              child: const Text('날짜 · 식당 · 개인 메모 · 삭제'),
                            ),
                          const SizedBox(height: 16),
                          const Text('리뷰를 공개해도 결제액과 영수증은 나만 볼 수 있어요.'),
                          const SizedBox(height: 12),
                          TextField(
                            controller: amount,
                            enabled: !busy,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: '결제액 (원)',
                              helperText: '비워 두면 미입력으로 저장돼요.',
                            ),
                          ),
                          if (widget.api.reviewsEnabled) ...[
                            const SizedBox(height: 16),
                            const Text('영수증 1장 (선택) · 카드번호와 개인정보는 가려 주세요.'),
                            if (selected != null)
                              receipt(selected!.bytes)
                            else if (remove)
                              const Text('저장하면 영수증이 삭제돼요.')
                            else if (old != null)
                              existing(old),
                            OutlinedButton(
                              onPressed: busy ? null : () => run(pick),
                              child: Text(
                                old == null && selected == null
                                    ? '영수증 선택'
                                    : '영수증 교체',
                              ),
                            ),
                            if (selected != null || remove)
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () => setState(() {
                                        selected = null;
                                        uploadId = null;
                                        remove = false;
                                      }),
                                child: const Text('영수증 변경 취소'),
                              )
                            else if (old != null)
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () => setState(() => remove = true),
                                child: const Text('영수증 삭제'),
                              ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (busy) const LinearProgressIndicator(),
                        if (message.isNotEmpty) Text(message),
                        if (!busy && (visit == null || conflict))
                          TextButton(
                            onPressed: () => run(load),
                            child: Text(
                              conflict ? '수정 내용 버리고 다시 불러오기' : '다시 불러오기',
                            ),
                          )
                        else if (visit != null)
                          FilledButton(
                            onPressed: busy ? null : save,
                            child: const Text('지출 저장'),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
