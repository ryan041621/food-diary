import 'dart:async';
import 'dart:io';

import 'device_channel.dart';

/// 안드로이드는 저장할 위치를 고르는 창을 연다. 결과 안내는 MainActivity가 띄운다.
void downloadCsv(String name, String text) {
  if (!Platform.isAndroid) throw UnsupportedError('Web only');
  unawaited(
    deviceChannel
        .invokeMethod<void>('saveCsv', {'name': name, 'text': text})
        .catchError((Object _) {}),
  );
}
