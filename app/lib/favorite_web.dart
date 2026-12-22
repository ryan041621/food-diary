import 'package:web/web.dart' as web;

String? readSaved(String key) => web.window.localStorage.getItem(key);
void writeSaved(String key, String? value) {
  if (value == null) {
    web.window.localStorage.removeItem(key);
  } else {
    web.window.localStorage.setItem(key, value);
  }
}

String? readSession(String key) => web.window.sessionStorage.getItem(key);
void writeSession(String key, String? value) {
  if (value == null) {
    web.window.sessionStorage.removeItem(key);
  } else {
    web.window.sessionStorage.setItem(key, value);
  }
}

// localStorage는 바로 읽을 수 있어 미리 준비할 것이 없다.
Future<void> loadSaved() async {}
