import 'dart:convert';

import 'diary_api.dart';
import 'favorite_memory.dart' if (dart.library.js_interop) 'favorite_web.dart';

// A tab-local draft belongs to one signed-in account. Never persist a whole
// API response, login token, GPS coordinates, search text or a photo.
class VisitDraft {
  VisitDraft(this.store, this.date, this.amount, {this.retry});
  final Json store;
  final String date, amount;
  final String? retry;

  static bool write(String account, VisitDraft? draft) {
    try {
      writeSession(
        '$account.visit',
        draft == null
            ? null
            : jsonEncode({
                'store': {
                  'id': draft.store['id'],
                  'name': draft.store['name'],
                  'address': draft.store['address'],
                },
                'date': draft.date,
                'amount': draft.amount,
                'retry': draft.retry,
                'expires': DateTime.now()
                    .add(const Duration(hours: 24))
                    .millisecondsSinceEpoch,
              }),
      );
      return true;
    } catch (_) {
      // A storage failure must not block a real save.
      return false;
    }
  }

  static VisitDraft? read(String account) {
    try {
      final raw = readSession('$account.visit');
      if (raw == null) return null;
      final data = jsonDecode(raw) as Json;
      final store = data['store'] as Json;
      final date = data['date'] as String;
      final amount = data['amount'] as String;
      final now = DateTime.now();
      final parsed = DateTime.tryParse(date);
      final retry = data['retry'] as String?;
      if (data['expires'] is int &&
          data['expires'] > now.millisecondsSinceEpoch &&
          parsed != null &&
          parsed.toIso8601String().substring(0, 10) == date &&
          date.compareTo('1900-01-01') >= 0 &&
          date.compareTo(koreanDate(now)) <= 0 &&
          store['id'] is String &&
          store['id'].isNotEmpty &&
          store['name'] is String &&
          (store['address'] == null || store['address'] is String) &&
          (retry == null || RegExp(r'^[0-9a-f]{48}$').hasMatch(retry))) {
        return VisitDraft(store, date, amount, retry: retry);
      }
    } catch (_) {
      // Expired or malformed data can be discarded.
    }
    write(account, null);
    return null;
  }
}
