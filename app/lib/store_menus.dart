import 'package:material_ui/material_ui.dart';
import 'diary_api.dart';

class StoreMenus extends StatefulWidget {
  const StoreMenus({super.key, required this.api, required this.store});
  final DiaryApi api;
  final Json store;

  @override
  State<StoreMenus> createState() => _StoreMenusState();
}

class _StoreMenusState extends State<StoreMenus> {
  final name = TextEditingController();
  Json? catalog;
  bool busy = false;
  String message = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> load({bool submit = false}) async {
    if (busy) return;
    final input = name.text.trim();
    if (submit && input.isEmpty) {
      setState(() => message = '메뉴 이름을 입력해 주세요.');
      return;
    }
    setState(() { busy = true; message = ''; });
    final path = "/stores/${widget.store['id']}/menus";
    try {
      final result = submit
          ? await widget.api.post(path, {'name': input}, requestKey())
          : await widget.api.get(path);
      if (!mounted) return;
      catalog = result;
      if (submit) name.clear();
    } on ApiFailure catch (error) {
      if (mounted) message = error.message;
    } catch (_) {
      if (mounted) message = '연결을 확인하고 다시 시도해 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text("${widget.store['name']} 메뉴")),
    body: ListView(padding: const EdgeInsets.all(24), children: [
      if (busy) const LinearProgressIndicator(),
      if (message.isNotEmpty) Text(message),
      if (catalog == null && !busy)
        OutlinedButton(onPressed: load, child: const Text('다시 불러오기')),
      if (catalog case final data?) ...[
        const Text('등록된 메뉴'),
        if (objects(data['menus']).isEmpty) const Text('아직 등록된 메뉴가 없어요.'),
        for (final menu in objects(data['menus'])) ListTile(title: Text(menu['name'] as String)),
        const Divider(),
        TextField(controller: name, maxLength: 120, enabled: !busy,
          decoration: const InputDecoration(labelText: '제안할 메뉴 이름')),
        FilledButton(onPressed: busy ? null : () => load(submit: true), child: const Text('메뉴 제안')),
        if (objects(data['submitted']).isNotEmpty) const Text('내가 제안한 메뉴 · 검토 대기'),
        for (final menu in objects(data['submitted'])) ListTile(title: Text(menu['name'] as String)),
        if (data['reviewed'] case final List reviewed when reviewed.isNotEmpty) ...[
          const Text('내 메뉴 제안 검토 결과'),
          for (final menu in objects(reviewed))
            ListTile(title: Text(menu['name'] as String),
              subtitle: Text(menu['approved'] == true ? '승인됨' : '반려됨')),
        ],
      ],
    ]),
  );
}
