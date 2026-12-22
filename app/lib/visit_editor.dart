import 'page_layout.dart';
import 'date_label.dart';
import 'diary_navigation.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';

class VisitEditor extends StatefulWidget {
  const VisitEditor({super.key, required this.api, required this.visit});
  final DiaryApi api;
  final Json visit;
  @override
  State<VisitEditor> createState() => _VisitEditorState();
}

class _VisitEditorState extends State<VisitEditor> {
  late Json visit = widget.visit;
  late String date = visit['recordedDate'] as String;
  late String store = visit['storeId'] as String;
  late String name = visit['storeName'] as String;
  late final note = TextEditingController(
    text: visit['privateNote'] as String?,
  );
  final query = TextEditingController();
  List<Json>? matches;
  bool busy = false, stale = false;
  String message = '';
  @override
  void dispose() {
    query.dispose();
    note.dispose();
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
      if ([409, 423, 404].contains(e.status)) stale = true;
    } catch (_) {
      message = '연결을 확인해 주세요. 입력 내용은 유지돼요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pick() async {
    final today = DateTime.parse(koreanDate(DateTime.now()));
    final initial = DateTime.parse(date);
    final value = await showDatePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: today,
      initialDate: initial.isAfter(today) || initial.year < 1900
          ? today
          : initial,
      helpText: '방문 날짜 선택',
      cancelText: '취소',
      confirmText: '선택',
    );
    if (mounted && value != null)
      setState(() => date = value.toIso8601String().substring(0, 10));
  }

  Future<void> save({bool remove = false}) async {
    if (remove) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('방문을 삭제할까요?'),
          content: Text(
            "${visit['storeName']} · ${dayLabel(visit['recordedDate'] as String)}\n결제액과 개인 메모도 삭제되며 복구할 수 없어요.",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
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
    await run(() async {
      final id = visit['id'] as String;
      final version = visit['expenseVersion'] as int;
      if (remove) {
        await widget.api.deleteVisit(id, version);
      } else {
        await widget.api.put('/visits/$id', {
          'version': version,
          'storeId': store,
          'recordedDate': date,
          'privateNote': note.text.trim(),
        });
      }
      if (mounted) Navigator.pop(context, true);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: DetailNavigation(
      busy: busy,
      hasDraft: () =>
          date != visit['recordedDate'] ||
          store != visit['storeId'] ||
          note.text != (visit['privateNote'] ?? ''),
    ),
    appBar: AppBar(title: const Text('방문 정보 수정')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(name, style: Theme.of(context).textTheme.titleLarge),
            OutlinedButton(
              onPressed: busy ? null : pick,
              child: Text('방문 날짜 · ${dayLabel(date)}'),
            ),
            if (visit['canMove'] == true) ...[
              TextField(
                controller: query,
                enabled: !busy,
                maxLength: 120,
                buildCounter: lateCounter,
                decoration: const InputDecoration(labelText: '변경할 식당 이름 또는 주소'),
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        final response = await widget.api.get(
                          '/search?q=${Uri.encodeQueryComponent(query.text.trim())}',
                        );
                        matches = objects(response['stores']);
                      }),
                child: const Text('식당 찾기'),
              ),
              if (matches?.isEmpty == true) const Text('검색 결과가 없어요.'),
              for (final item in matches ?? <Json>[])
                ListTile(
                  title: Text(item['name'] as String),
                  subtitle: Text(item['address'] as String),
                  onTap: busy
                      ? null
                      : () => setState(() {
                          store = item['id'] as String;
                          name = item['name'] as String;
                          matches = null;
                          query.clear();
                        }),
                ),
            ] else
              const Text('리뷰, 인증 또는 영수증 이력이 있는 방문은 식당 변경과 삭제가 제한돼요.'),
            TextField(
              controller: note,
              enabled: !busy,
              maxLength: 500,
              buildCounter: lateCounter,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: '개인 메모',
                helperText: '나만 볼 수 있어요.',
              ),
            ),
            if (busy) const LinearProgressIndicator(),
            if (message.isNotEmpty) Text(message),
            if (stale)
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        final latest = await widget.api.get(
                          "/visits/${visit['id']}",
                        );
                        if (!mounted) return;
                        visit = latest;
                        date = latest['recordedDate'] as String;
                        store = latest['storeId'] as String;
                        name = latest['storeName'] as String;
                        note.text = latest['privateNote'] as String? ?? '';
                        stale = false;
                        matches = null;
                      }),
                child: const Text('변경 취소하고 다시 불러오기'),
              )
            else ...[
              FilledButton(
                onPressed: busy ? null : () => save(),
                child: const Text('방문 정보 저장'),
              ),
              if (visit['canMove'] == true)
                TextButton(
                  onPressed: busy ? null : () => save(remove: true),
                  child: const Text('방문 삭제'),
                ),
            ],
          ],
        ),
      ),
    ),
  );
}
