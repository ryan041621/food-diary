import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'favorite_memory.dart' if (dart.library.js_interop) 'favorite_web.dart';

/// Pins stay on this device, separately for each account and screen.
class PinnedItems {
  PinnedItems(String? member, String screen)
    : key = member == null
          ? null
          : 'food-diary.pins.$screen.${sha256.convert(utf8.encode(member))}' {
    try {
      final saved = key == null ? null : readSaved(key!);
      if (saved != null)
        items.addAll((jsonDecode(saved) as List).whereType<String>());
    } catch (_) {
      // A blocked or damaged browser store only means starting without pins.
    }
  }
  final String? key;
  final items = <String>{};
  bool contains(String item) => items.contains(item);
  void toggle(String item) {
    if (!items.remove(item)) items.add(item);
    if (key == null) return;
    try {
      writeSaved(key!, items.isEmpty ? null : jsonEncode(items.toList()));
    } catch (_) {
      // Keep the pin for this visit even when it cannot be stored.
    }
  }
}
