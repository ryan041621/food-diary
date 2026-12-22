import 'dart:async';
import 'dart:io';

import 'package:geolocator_android/geolocator_android.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import 'diary_api.dart';
import 'meal_photo.dart';

/// 웹이 아닌 빌드의 촬영. 안드로이드는 기기의 카메라 앱을 연다.
Future<({MealPhoto photo, Json? position})?> captureMeal({
  int limit = 1024,
}) async {
  if (!Platform.isAndroid) return null;
  final shot = await ImagePickerAndroid().getImageFromSource(
    source: ImageSource.camera,
    // 큰 원본은 prepareMealPhoto의 10MB 제한을 넘을 수 있어 먼저 줄인다.
    options: const ImagePickerOptions(
      maxWidth: 2048,
      maxHeight: 2048,
      imageQuality: 92,
    ),
  );
  if (shot == null) return null;
  final file = File(shot.path);
  try {
    final photo = await prepareMealPhoto(
      await file.readAsBytes(),
      limit: limit,
    );
    return (photo: photo, position: await _position());
  } finally {
    // 위치 정보가 남을 수 있는 원본을 앱 임시 폴더에 두지 않는다.
    try {
      await file.delete();
    } on FileSystemException {
      // 이미 지워졌으면 할 일이 없다.
    }
  }
}

// 웹의 GeolocationPositionError와 같은 번호를 쓴다. 1 권한, 2 확인 불가, 3 시간 초과.
Future<Json> _position() async {
  final locator = GeolocatorAndroid();
  try {
    var allowed = await locator.checkPermission();
    if (allowed == LocationPermission.denied) {
      allowed = await locator.requestPermission();
    }
    if (allowed != LocationPermission.whileInUse &&
        allowed != LocationPermission.always) {
      return {'locationError': 1};
    }
    final here = await locator.getCurrentPosition(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.best,
        timeLimit: const Duration(seconds: 10),
      ),
    );
    return {
      'latitude': here.latitude,
      'longitude': here.longitude,
      'accuracyM': here.accuracy,
    };
  } on TimeoutException {
    return {'locationError': 3};
  } catch (_) {
    return {'locationError': 2};
  }
}
