import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/keyboard_resume.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'interrupted search keeps the draft and only refreshes on return',
    (t) async {
      var refreshes = 0, submitted = 0;
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final hidden = StreamController<bool>(sync: true);
      addTearDown(hidden.close);
      final listener = watchKeyboardResume(hidden.stream, () => refreshes++);
      addTearDown(listener.cancel);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextField(
              controller: controller,
              onSubmitted: (_) => submitted++,
            ),
            bottomNavigationBar: const SizedBox(
              height: 64,
              child: Text('기록하기'),
            ),
          ),
        ),
      );
      final transition = t.binding.handleAppLifecycleStateChanged;
      transition(AppLifecycleState.resumed);
      await t.enterText(find.byType(TextField), '한옥집');
      t.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(t.view.resetViewInsets);
      await t.pump();
      transition(AppLifecycleState.inactive);
      transition(AppLifecycleState.resumed);
      await t.pump();
      expect(t.testTextInput.isVisible, isTrue);
      expect(refreshes, 0);

      transition(AppLifecycleState.inactive);
      transition(AppLifecycleState.hidden);
      // Model Flutter Web suspending the editor before the document event.
      FocusManager.instance.primaryFocus!.unfocus();
      await t.pump();
      hidden.add(true);
      await t.pump();
      expect(refreshes, 0);
      // Flutter may refocus the host before the browser shows the page.
      transition(AppLifecycleState.inactive);
      transition(AppLifecycleState.resumed);
      await t.pump();
      expect(refreshes, 0);
      t.view.resetViewInsets();
      hidden.add(false);
      await t.showKeyboard(find.byType(TextField));
      transition(AppLifecycleState.inactive);
      transition(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(refreshes, 1);
      expect(t.testTextInput.isVisible, isFalse);
      expect(find.text('한옥집').hitTestable(), findsOneWidget);
      expect(find.text('기록하기').hitTestable(), findsOneWidget);
      expect(submitted, 0);

      transition(AppLifecycleState.inactive);
      transition(AppLifecycleState.hidden);
      hidden.add(true);
      hidden.add(false);
      transition(AppLifecycleState.inactive);
      transition(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(refreshes, 1);
      await t.tap(find.byType(TextField));
      await t.pump();
      expect(t.testTextInput.isVisible, isTrue);
      expect(controller.text, '한옥집');
    },
  );
}
