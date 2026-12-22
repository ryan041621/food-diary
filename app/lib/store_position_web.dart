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
