import 'package:web/web.dart' as web;

String? readSaved(String key) => web.window.localStorage.getItem(key);
void writeSaved(String key, String? value) {
  if (value == null) {
    web.window.localStorage.removeItem(key);
  } else {
    web.window.localStorage.setItem(key, value);
  }
}
