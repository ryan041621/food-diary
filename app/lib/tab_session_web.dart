import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Only an account's existing hashed draft namespace is sent, never auth data.
class TabSession {
  static const name = 'food-diary.session-end.v1';
  static final _account = RegExp(r'^food-diary\.stores\.[a-f0-9]{64}$');
  web.BroadcastChannel? _channel;
  late final StreamSubscription<web.Event> _subscription;

  TabSession(void Function(String) receive) {
    void accept(String? value) {
      if (value != null && _account.hasMatch(value)) receive(value);
    }

    try {
      final channel = web.BroadcastChannel(name);
      _channel = channel;
      _subscription = const web.EventStreamProvider<web.MessageEvent>('message')
          .forTarget(channel)
          .listen((event) {
            final data = event.data;
            if (data.isA<JSString>()) accept((data as JSString).toDart);
          });
    } catch (_) {
      _channel?.close();
      _channel = null;
      _subscription = const web.EventStreamProvider<web.StorageEvent>('storage')
          .forTarget(web.window)
          .listen((event) {
            if (event.key == name) accept(event.newValue);
          });
    }
  }

  void notify(String account) {
    try {
      if (_channel case final channel?) {
        channel.postMessage(account.toJS);
      } else {
        // Old browsers deliver storage events only to other tabs.
        final storage = web.window.localStorage;
        storage.setItem(name, account);
        storage.removeItem(name);
      }
    } catch (_) {
      // Storage restrictions must not block local logout.
    }
  }

  void closeCapture() {
    final dialog = web.document.getElementById('meal-capture');
    if (dialog != null) (dialog as web.HTMLDialogElement).close();
  }

  void dispose() {
    _subscription.cancel();
    _channel?.close();
  }
}
