import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/diary_style.dart';
import 'package:food_diary/nearby.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'nearby search uses bundled Hangul while composing and retyping',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = DiaryApi(
        Uri.parse('https://worker.example'),
        MockClient((_) async => throw StateError('typing must stay local')),
      )..naverEnabled = true;
      await t.pumpWidget(
        MaterialApp(
          theme: diaryTheme(),
          home: Nearby(api: api),
        ),
      );
      expect(
        diaryTheme().appBarTheme.titleTextStyle?.fontFamilyFallback,
        contains('DiaryHangul'),
      );
      final field = find.widgetWithText(TextField, '동네와 음식 이름');
      await t.ensureVisible(field);
      await t.showKeyboard(field);
      final editable = t.widget<EditableText>(find.byType(EditableText));
      expect(editable.style.fontFamilyFallback, contains('DiaryHangul'));
      for (final text in [
        'ㅇ',
        '이',
        '인',
        '인ㅊ',
        '인천',
        '인천 맛ㅈ',
        '인천 맛지',
        '인천 맛집',
        '',
        '인천 맛집',
      ]) {
        final value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
          composing: text.isEmpty
              ? TextRange.empty
              : TextRange(start: text.length - 1, end: text.length),
        );
        t.testTextInput.updateEditingValue(value);
        await t.pump();
        expect(editable.controller.value, value);
      }
      await t.enterText(field, '인천 맛집');
      expect(editable.controller.text, '인천 맛집');
      expect(editable.controller.value.composing, TextRange.empty);
    },
  );
}
