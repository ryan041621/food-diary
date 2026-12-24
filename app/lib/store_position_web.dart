import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'store_position.dart';

const canLocate = true;

Future<StorePosition?> locateStore() async {
  final result = Completer<StorePosition?>();
  web.window.navigator.geolocation.getCurrentPosition(
    ((web.GeolocationPosition position) {
      final c = position.coords;
      result.complete((
        latitude: c.latitude,
        longitude: c.longitude,
        accuracy: c.accuracy,
      ));
    }).toJS,
    ((web.GeolocationPositionError _) => result.complete(null)).toJS,
    web.PositionOptions(
      enableHighAccuracy: true,
      maximumAge: 0,
      timeout: 10000,
    ),
  );
  return result.future.timeout(
    const Duration(seconds: 15),
    onTimeout: () => null,
  );
}

/// UI-073: 이미 허용된 경우에만 위치를 읽는다. 권한을 새로 묻지 않는다.
Future<StorePosition?> locateQuietly() async {
  try {
    final status = await web.window.navigator.permissions
        .query({'name': 'geolocation'}.jsify()! as JSObject)
        .toDart;
    if (status.state != 'granted') return null;
  } catch (_) {
    return null;
  }
  final result = Completer<StorePosition?>();
  web.window.navigator.geolocation.getCurrentPosition(
    ((web.GeolocationPosition position) {
      final c = position.coords;
      result.complete((
        latitude: c.latitude,
        longitude: c.longitude,
        accuracy: c.accuracy,
      ));
    }).toJS,
    ((web.GeolocationPositionError _) => result.complete(null)).toJS,
    web.PositionOptions(
      enableHighAccuracy: false,
      maximumAge: 300000,
      timeout: 5000,
    ),
  );
  return result.future.timeout(
    const Duration(seconds: 7),
    onTimeout: () => null,
  );
}
