import 'dart:js_interop';

import 'package:web/web.dart' as web;

bool _installed = false;

void install(bool Function() pending) {
  if (_installed) return;
  _installed = true;
  web.window.addEventListener(
    'beforeunload',
    ((web.Event event) {
      if (!pending()) return;
      event.preventDefault();
      // Older browsers ignore preventDefault and need a non-empty value.
      (event as web.BeforeUnloadEvent).returnValue = 'unsaved';
    }).toJS,
  );
}
