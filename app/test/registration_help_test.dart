import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/registration_help.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final (id, nameLength, addressLength) in [
    ('QA-126-TC07', 120, 240),
    ('QA-126-TC08', 121, 240),
    ('QA-126-TC09', 120, 241),
  ]) {
    testWidgets('$id 이름 $nameLength자와 주소 $addressLength자 적용', (tester) async {
      final name = TextEditingController(text: '기존 식당');
      final address = TextEditingController(text: '기존 주소');
      addTearDown(name.dispose);
      addTearDown(address.dispose);
      var changes = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RegistrationHelp(
              reference: null,
              name: name,
              address: address,
              enabled: true,
              onChanged: () => changes++,
            ),
          ),
        ),
      );
      await tester.tap(find.text('이름과 주소 한 번에 입력'));
      await tester.pumpAndSettle();
      final first = '가' * nameLength;
      final second = '길' * addressLength;
      await tester.enterText(
        find.byType(TextField),
        ' $first \r\n  \n $second ',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('입력란에 적용'));
      await tester.pumpAndSettle();
      if (id == 'QA-126-TC07') {
        expect(find.byType(AlertDialog), findsNothing);
        expect((name.text, address.text, changes), (first, second, 1));
      } else {
        expect(find.textContaining('두 줄을 입력해 주세요'), findsOneWidget);
        expect((name.text, address.text, changes), ('기존 식당', '기존 주소', 0));
      }
    });
  }
}
