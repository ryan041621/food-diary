import 'package:web/web.dart' as web;

const canOpenExternal = true;

void openExternal(Uri target) {
  web.window.open(target.toString(), '_blank', 'noopener,noreferrer');
}
