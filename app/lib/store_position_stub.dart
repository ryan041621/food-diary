import 'dart:io';

import 'package:geolocator_android/geolocator_android.dart';

import 'store_position.dart';

final canLocate = Platform.isAndroid;

/// 웹이 아닌 빌드의 현재 위치. 권한 거절·꺼진 위치·시간 초과는 웹처럼 null이다.
Future<StorePosition?> locateStore() async {
  if (!canLocate) return null;
  final locator = GeolocatorAndroid();
  try {
    var allowed = await locator.checkPermission();
    if (allowed == LocationPermission.denied) {
      allowed = await locator.requestPermission();
    }
    if (allowed != LocationPermission.whileInUse &&
        allowed != LocationPermission.always) {
      return null;
    }
    final here = await locator.getCurrentPosition(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.best,
        timeLimit: const Duration(seconds: 10),
      ),
    );
    return (
      latitude: here.latitude,
      longitude: here.longitude,
      accuracy: here.accuracy,
    );
  } catch (_) {
    return null;
  }
}

/// UI-073: 이미 허용된 경우에만 위치를 읽는다. 권한을 새로 묻지 않는다.
Future<StorePosition?> locateQuietly() async {
  if (!canLocate) return null;
  final locator = GeolocatorAndroid();
  try {
    final allowed = await locator.checkPermission();
    if (allowed != LocationPermission.whileInUse &&
        allowed != LocationPermission.always) {
      return null;
    }
    Position? here;
    try {
      here = await locator.getCurrentPosition(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: const Duration(seconds: 5),
        ),
      );
    } catch (_) {
      here = await locator.getLastKnownPosition();
    }
    if (here == null) return null;
    return (
      latitude: here.latitude,
      longitude: here.longitude,
      accuracy: here.accuracy,
    );
  } catch (_) {
    return null;
  }
}
