final _saved = <String, String>{};
String? readSaved(String key) => _saved[key];
void writeSaved(String key, String? value) {
  if (value == null) {
    _saved.remove(key);
  } else {
    _saved[key] = value;
  }
}

String? readSession(String key) => readSaved(key);
void writeSession(String key, String? value) => writeSaved(key, value);
