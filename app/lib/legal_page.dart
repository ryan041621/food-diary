import 'package:material_ui/material_ui.dart';

import 'legal_text.dart';

enum LegalDocument {
  terms('이용약관', termsText),
  privacy('개인정보 처리방침', privacyText);

  const LegalDocument(this.title, this.text);
  final String title, text;

  void open(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => LegalPage(this)),
  );
}

/// Shows the text generated from docs/ by scripts/legal-pages.mjs. Only the
/// few Markdown forms those documents use are supported.
class LegalPage extends StatelessWidget {
  const LegalPage(this.document, {super.key});
  final LegalDocument document;

  static final _item = RegExp(r'^( *)(-|\d+\.) (.*)$');

  Widget _line(String line, TextTheme theme) {
    if (line.startsWith('### ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text(line.substring(4), style: theme.titleSmall),
      );
    }
    if (line.startsWith('## ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 26, bottom: 8),
        child: Semantics(
          header: true,
          child: Text(line.substring(3), style: theme.titleMedium),
        ),
      );
    }
    final item = _item.firstMatch(line);
    final text = _bold(item?[3] ?? line, theme.bodyMedium);
    if (item == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: text,
      );
    }
    return Padding(
      padding: EdgeInsets.only(left: item[1]!.length * 8, top: 3, bottom: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 22,
            child: Text(
              item[2] == '-' ? '·' : item[2]!,
              style: theme.bodyMedium?.copyWith(height: 1.6),
            ),
          ),
          Expanded(child: text),
        ],
      ),
    );
  }

  static Widget _bold(String text, TextStyle? style) {
    final parts = text.split('**');
    return Text.rich(
      TextSpan(
        style: style?.copyWith(height: 1.6),
        children: [
          for (final (i, part) in parts.indexed)
            TextSpan(
              text: part,
              style: i.isOdd
                  ? const TextStyle(fontWeight: FontWeight.w700)
                  : null,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(document.title)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 32),
              children: [
                Text('시행일 $legalVersion', style: theme.bodySmall),
                for (final line in document.text.trim().split('\n'))
                  if (line.isNotEmpty) _line(line, theme),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LegalLinks extends StatelessWidget {
  const LegalLinks({super.key});
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    children: [
      for (final document in LegalDocument.values)
        TextButton(
          onPressed: () => document.open(context),
          child: Text(document.title),
        ),
    ],
  );
}

/// The three confirmations every new member gives, by email or social sign-in.
/// Place inside a [Form].
class ConsentFields extends StatelessWidget {
  const ConsentFields({super.key, required this.enabled});
  final bool enabled;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ConsentCheck(
        label: '만 14세 이상이에요 (필수)',
        error: '만 14세 이상만 가입할 수 있어요.',
        enabled: enabled,
      ),
      ConsentCheck(
        label: '이용약관에 동의해요 (필수)',
        error: '이용약관에 동의해 주세요.',
        enabled: enabled,
        document: LegalDocument.terms,
      ),
      ConsentCheck(
        label: '개인정보 처리방침에 동의해요 (필수)',
        error: '개인정보 처리방침에 동의해 주세요.',
        enabled: enabled,
        document: LegalDocument.privacy,
      ),
    ],
  );
}

/// A required, initially unchecked box that takes part in form validation.
class ConsentCheck extends StatelessWidget {
  const ConsentCheck({
    super.key,
    required this.label,
    required this.error,
    required this.enabled,
    this.document,
  });
  final String label, error;
  final bool enabled;
  final LegalDocument? document;

  @override
  Widget build(BuildContext context) => FormField<bool>(
    initialValue: false,
    validator: (checked) => checked == true ? null : error,
    builder: (field) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(label),
                value: field.value,
                onChanged: enabled
                    ? (checked) {
                        field.didChange(checked == true);
                        if (field.hasError) field.validate();
                      }
                    : null,
              ),
            ),
            if (document case final document?)
              TextButton(
                onPressed: () => document.open(context),
                child: Text('보기', semanticsLabel: '${document.title} 보기'),
              ),
          ],
        ),
        if (field.errorText case final String message)
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
  );
}
