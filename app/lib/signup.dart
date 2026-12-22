import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'diary_panels.dart';
import 'legal_page.dart';
import 'legal_text.dart';

class Signup extends StatefulWidget {
  const Signup({super.key, required this.api, required this.initialEmail});
  final DiaryApi api;
  final String initialEmail;
  @override
  State<Signup> createState() => _SignupState();
}

class _SignupState extends State<Signup> {
  final form = GlobalKey<FormState>();
  late final email = TextEditingController(text: widget.initialEmail);
  final secret = TextEditingController(), confirm = TextEditingController();
  bool busy = false, visible = false;
  String error = '';
  @override
  void dispose() {
    email.dispose();
    secret.dispose();
    confirm.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await widget.api.requestSignup(
        email.text.trim(),
        secret.text,
        legalVersion: legalVersion,
      );
      if (mounted) Navigator.pop(context, email.text.trim());
    } catch (e) {
      if (mounted)
        setState(() {
          busy = false;
          error = e is ApiFailure
              ? e.message
              : '요청 결과를 확인하지 못했어요. 받은 메일을 먼저 확인해 주세요.';
        });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('이메일로 가입')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Form(
            key: form,
            child: AutofillGroup(
              // Not a lazy list: Form only validates fields that are built, so
              // a consent scrolled off a small screen must stay mounted.
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const JournalHeader('나만의 식사 일기', '처음 오셨나요?'),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 18),
                      child: Text(
                        '인증 메일을 받을 수 있는 이메일을 사용해 주세요. 첫 로그인 후 닉네임을 정할 수 있어요.',
                      ),
                    ),
                    TextFormField(
                      controller: email,
                      enabled: !busy,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(labelText: '이메일'),
                      validator: (s) =>
                          RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                              .hasMatch(s!.trim())
                          ? null
                          : '이메일 형식을 확인해 주세요.',
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: secret,
                      enabled: !busy,
                      obscureText: !visible,
                      autocorrect: false,
                      enableSuggestions: false,
                      autofillHints: const [AutofillHints.newPassword],
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: '비밀번호',
                        helperText: '8자 이상',
                        suffixIcon: IconButton(
                          tooltip: visible ? '비밀번호 숨기기' : '비밀번호 보기',
                          onPressed: () => setState(() => visible = !visible),
                          icon: Icon(
                            visible ? Icons.visibility_off : Icons.visibility,
                          ),
                        ),
                      ),
                      validator: (s) => s!.length < 8 ? '8자 이상 입력해 주세요.' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: confirm,
                      enabled: !busy,
                      obscureText: !visible,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(labelText: '비밀번호 확인'),
                      validator: (s) =>
                          s != secret.text ? '비밀번호가 일치하지 않아요.' : null,
                      onFieldSubmitted: (_) => submit(),
                    ),
                    const SizedBox(height: 18),
                    ConsentCheck(
                      label: '만 14세 이상이에요 (필수)',
                      error: '만 14세 이상만 가입할 수 있어요.',
                      enabled: !busy,
                    ),
                    ConsentCheck(
                      label: '이용약관에 동의해요 (필수)',
                      error: '이용약관에 동의해 주세요.',
                      enabled: !busy,
                      document: LegalDocument.terms,
                    ),
                    ConsentCheck(
                      label: '개인정보 처리방침에 동의해요 (필수)',
                      error: '개인정보 처리방침에 동의해 주세요.',
                      enabled: !busy,
                      document: LegalDocument.privacy,
                    ),
                    if (error.isNotEmpty)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: busy ? null : submit,
                      child: Text(busy ? '요청 중…' : '가입 요청'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
