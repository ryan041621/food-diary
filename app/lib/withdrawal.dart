import 'page_layout.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'social_login.dart';

class Withdrawal extends StatefulWidget {
  const Withdrawal({
    super.key,
    required this.api,
    required this.email,
    this.social,
    this.challenge,
  });
  final DiaryApi api;
  final String email;
  final SocialLogin? social;
  final String? challenge;
  @override
  State<Withdrawal> createState() => _WithdrawalState();
}

class _WithdrawalState extends State<Withdrawal> {
  final password = TextEditingController();
  final confirmation = TextEditingController();
  late String? challenge = widget.challenge;
  late DiaryApi? verified = challenge != null ? widget.api : null;
  String error = '';
  bool busy = false;
  @override
  void dispose() {
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await action();
    } catch (e) {
      error = e is ApiFailure ? e.message : '처리 상태를 확인하지 못했어요. 다시 시도해 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> authenticate([String? provider]) async {
    final value = password.text;
    password.clear();
    final result = await widget.api.post(
      '/me/withdrawal-challenge',
      {},
      requestKey(),
    );
    if (!mounted) return;
    final ticket = result['challenge'] as String;
    if (provider != null) {
      await widget.social!.start(widget.api, provider, withdrawal: ticket);
      return;
    }
    final api = DiaryApi(widget.api.origin, widget.api.client);
    await api.loginWithPassword(widget.email, value);
    verified = api;
    challenge = ticket;
  }

  Future<void> submit() async {
    if (confirmation.text.trim() != '탈퇴' ||
        verified == null ||
        challenge == null)
      return;
    final result = await verified!.put('/me/withdrawal', {
      'challenge': challenge,
      'confirm': true,
    });
    if (result['status'] != 'processing') throw const FormatException();
    verified!.signOut();
    widget.api.signOut();
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('회원 탈퇴')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: spaced([
              const Text(
                '탈퇴하면 계정 접근이 차단되고 프로필, 방문 기록, 결제액, 리뷰와 댓글이 삭제됩니다. 되돌릴 수 없습니다.',
              ),
              const SizedBox(height: 12),
              const Text(
                '신고·심사에 필요한 일부 기록은 남습니다. 인증 계정과 저장된 사진 파일은 별도 삭제 절차를 거칩니다.',
              ),
              const SizedBox(height: 24),
              if (verified == null) ...[
                if (widget.email.isNotEmpty) ...[
                  Text(widget.email),
                  TextField(
                    controller: password,
                    obscureText: true,
                    enabled: !busy,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(labelText: '현재 비밀번호'),
                  ),
                  FilledButton(
                    onPressed: busy ? null : () => run(() => authenticate()),
                    child: const Text('비밀번호로 다시 인증'),
                  ),
                ] else ...[
                  const Text('가입할 때 사용한 계정으로 다시 인증하세요. 인증 후 최종 확인이 필요합니다.'),
                  for (final provider
                      in widget.social?.providers ?? const <String>[])
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => run(() => authenticate(provider)),
                      child: Text('${providerNames[provider]}로 다시 인증'),
                    ),
                ],
              ] else ...[
                const Text('탈퇴하려면 인증 요청 후 5분 안에 아래에 “탈퇴”를 입력하고 확정하세요.'),
                TextField(
                  controller: confirmation,
                  enabled: !busy,
                  decoration: const InputDecoration(labelText: '탈퇴 확인'),
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: confirmation,
                  builder: (_, v, _) => FilledButton(
                    onPressed: busy || v.text.trim() != '탈퇴'
                        ? null
                        : () => run(submit),
                    child: const Text('회원 탈퇴 확정'),
                  ),
                ),
              ],
              if (busy) const LinearProgressIndicator(),
              if (error.isNotEmpty) Text(error),
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(context, false),
                child: const Text('취소'),
              ),
            ]),
          ),
        ),
      ),
    ),
  );
}
