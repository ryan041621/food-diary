import 'dart:async';

import 'package:flutter/widgets.dart';

// Flutter Web temporarily moves focus to the root scope while hidden.
// Inspect the editor after Flutter restores focus, then let the text
// connection close before asking the engine to measure the viewport.
StreamSubscription<bool> watchKeyboardResume(
  Stream<bool> hidden,
  VoidCallback refreshViewport,
) {
  final binding = WidgetsBinding.instance;
  var generation = 0;
  var hadKeyboard = false;
  return hidden.distinct().listen((isHidden) async {
    final current = ++generation;
    if (isHidden) {
      hadKeyboard = binding.platformDispatcher.views.any(
        (view) => view.viewInsets.bottom > 0,
      );
      return;
    }
    if (current == 1) return;
    await binding.endOfFrame;
    if (generation != current) return;
    final focus = FocusManager.instance.primaryFocus;
    final editor = focus?.context?.findAncestorStateOfType<EditableTextState>();
    if (editor == null && !hadKeyboard) return;
    if (editor != null) {
      focus!.unfocus();
      await binding.endOfFrame;
    }
    if (generation == current) refreshViewport();
  });
}
