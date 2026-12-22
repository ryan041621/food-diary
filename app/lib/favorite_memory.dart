import 'dart:async';
import 'dart:io';

import 'device_channel.dart';

final _saved = <String, String>{};
final _session = <String, String>{};

/// 앱을 껐다 켜도 남는 값(기억한 이메일 등)을 첫 화면 전에 읽어 둔다.
Future<void> loadSaved() async {
  if (!Platform.isAndroid) return;
  try {
    _saved.addAll(
      await deviceChannel.invokeMapMethod<String, String>('readSaved') ?? {},
    );
  } catch (_) {
    // 저장소를 읽지 못해도 로그인할 수 있어야 한다.
  }
}

String? readSaved(String key) => _saved[key];
void writeSaved(String key, String? value) {
  if (value == null) {
    _saved.remove(key);
  } else {
    _saved[key] = value;
  }
  if (Platform.isAndroid) {
    unawaited(
      deviceChannel
          .invokeMethod<void>('writeSaved', {'key': key, 'value': value})
          .catchError((Object _) {}),
    );
  }
}

// 작성 중인 방문은 웹의 탭처럼 앱이 켜져 있는 동안만 보관한다.
String? readSession(String key) => _session[key];
void writeSession(String key, String? value) {
  if (value == null) {
    _session.remove(key);
  } else {
    _session[key] = value;
  }
}
