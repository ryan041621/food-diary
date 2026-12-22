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
