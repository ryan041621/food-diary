import 'package:web/web.dart' as web;

void openExternal(Uri target) {
  web.window.open(target.toString(), '_blank', 'noopener,noreferrer');
}
