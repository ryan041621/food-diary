import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';

class HostedVisits extends StatefulWidget {
  const HostedVisits({super.key, required this.api});
  final DiaryApi api;

  @override
  State<HostedVisits> createState() => _HostedVisitsState();
}

class _HostedVisitsState extends State<HostedVisits> {
  final email = TextEditingController();
  final password = TextEditingController();
  final amount = TextEditingController();
  final visitId = TextEditingController();
  List<Json>? recent;
  bool signedIn = false;
  bool busy = false;
  String message = '';
  String key = requestKey();
  String? pendingDate;
  int? pendingAmount;

  @override
  void dispose() {
    for (final controller in [email, password, amount, visitId]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() { busy = true; message = ''; });
    try {
      await action();
    } on ApiFailure catch (error) {
      if (!mounted) return;
      message = error.message;
      if (error.status == 401) logout();
    } catch (_) {
      if (mounted) message = '연결을 확인하고 다시 시도해 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void logout() {
    widget.api.signOut();
    signedIn = false;
    recent = null;
    visitId.clear();
    amount.clear();
    key = requestKey();
    pendingDate = null;
    pendingAmount = null;
  }

  Future<void> login() async {
    final secret = password.text;
    password.clear();
    await widget.api.loginWithPassword(email.text, secret);
    if (!mounted) return;
    signedIn = true;
    await loadRecent();
  }

  Future<void> loadRecent() async {
    final result = await widget.api.get('/visits');
    if (mounted) recent = objects(result['items']);
  }

  Future<void> save() async {
    final text = amount.text.trim();
    final paid = int.tryParse(text);
    if (text.isNotEmpty && (paid == null || paid < 0 || paid > 2147483647)) {
      message = '결제액을 0원 이상의 정수로 입력해 주세요.';
      return;
    }
    if (paid != pendingAmount || pendingDate == null) {
      key = requestKey();
      pendingDate = koreanDate(DateTime.now());
      pendingAmount = paid;
    }
    final visit = await widget.api.post('/visits', {
      'storeId': '00000000-0000-4000-8000-000000000010',
      'recordedDate': pendingDate,
      'paidKrw': paid,
    }, key);
    if (!mounted) return;
    visitId.text = visit['id'] as String;
    pendingDate = null;
    message = '방문을 저장했습니다.';
    try {
      await loadRecent();
    } on ApiFailure catch (error) {
      if (error.status == 401) rethrow;
      message = '방문을 저장했습니다. 목록을 새로고침해 주세요.';
    } catch (_) {
      message = '방문을 저장했습니다. 목록을 새로고침해 주세요.';
    }
  }

  Future<void> read() async {
    final id = visitId.text.trim();
    if (!RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$', caseSensitive: false).hasMatch(id)) {
      message = '저장한 방문 ID를 입력해 주세요.';
      return;
    }
    final visit = await widget.api.get('/visits/$id');
    if (!mounted) return;
    final paid = visit['paidKrw'];
    message = "${visit['recordedDate']} · ${paid == null ? '결제액 미입력' : '${paid}원'}";
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('푸드 다이어리')),
    body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480),
      child: ListView(padding: const EdgeInsets.all(24), children: [
        if (!signedIn) ...[
          TextField(controller: email, keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: '이메일')),
          TextField(controller: password, obscureText: true,
            decoration: const InputDecoration(labelText: '비밀번호')),
          FilledButton(onPressed: busy ? null : () => run(login), child: const Text('로그인')),
        ] else ...[
          const Text('방문 테스트 식당'),
          TextField(controller: amount, enabled: !busy, keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '결제액 (원, 선택)')),
          FilledButton(onPressed: busy ? null : () => run(save), child: const Text('새 방문 저장')),
          TextField(controller: visitId, enabled: !busy, decoration: const InputDecoration(labelText: '방문 ID')),
          OutlinedButton(onPressed: busy ? null : () => run(read), child: const Text('방문 조회')),
          const Divider(),
          const Text('최근 방문 20건'),
          TextButton(onPressed: busy ? null : () => run(loadRecent), child: const Text('목록 새로고침')),
          if (recent?.isEmpty == true) const Text('아직 저장한 방문이 없어요.'),
          for (final visit in recent ?? <Json>[])
            ListTile(title: Text(visit['recordedDate'] as String),
              subtitle: Text(visit['paidKrw'] == null ? '결제액 미입력' : "${visit['paidKrw']}원"),
              onTap: busy ? null : () {
                visitId.text = visit['id'] as String;
                run(read);
              }),
          TextButton(onPressed: busy ? null : () => setState(() { logout(); message = ''; }), child: const Text('로그아웃')),
        ],
        if (busy) const LinearProgressIndicator(),
        if (message.isNotEmpty) Text(message),
      ]),
    )),
  );
}
