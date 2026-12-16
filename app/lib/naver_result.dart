import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'external_stub.dart' if (dart.library.js_interop) 'external_web.dart';

String naverText(Json item, String key) => (item[key] as String? ?? '')
    .replaceAll(RegExp(r'</?b>', caseSensitive: false), '')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'");

Widget naverSourceLink(String label, String raw) {
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      raw.contains('\\')) {
    return const SizedBox.shrink();
  }
  return kIsWeb
      ? TextButton(
          onPressed: () => openExternal(uri),
          child: Text('$label · ${uri.host} ↗'),
        )
      : SelectableText('$label · $uri');
}
