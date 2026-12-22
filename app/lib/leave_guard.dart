import 'package:flutter/foundation.dart' show visibleForTesting;

import 'leave_guard_stub.dart'
    if (dart.library.js_interop) 'leave_guard_web.dart'
    as platform;

/// Asks the browser to confirm before the page itself is left while a screen
/// holds unsaved input. Sessions live in memory, so leaving the document (for
/// example two very fast browser back presses) also signs the user out.
class LeaveGuard {
  static final _checks = <Object, bool Function()>{};

  static void add(Object owner, bool Function() hasDraft) {
    _checks[owner] = hasDraft;
    platform.install(_pending);
  }

  static void remove(Object owner) => _checks.remove(owner);

  static bool _pending() {
    for (final check in _checks.values.toList()) {
      try {
        if (check()) return true;
      } catch (_) {
        // A disposed controller must not block leaving the page.
      }
    }
    return false;
  }

  @visibleForTesting
  static bool get pending => _pending();
}
