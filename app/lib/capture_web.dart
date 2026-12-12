import 'dart:convert';
import 'dart:js_interop';

import 'diary_api.dart';
import 'meal_photo.dart';

@JS('captureMeal')
external JSPromise<JSString?> _captureMeal();

Future<({MealPhoto photo, Json? position})?> captureMeal() async {
  final value = await _captureMeal().toDart;
  if (value == null) return null;
  final shot = jsonDecode(value.toDart) as Json;
  return (
    photo: await prepareMealPhoto(base64Decode(shot['photo'] as String)),
    position: shot['position'] as Json?,
  );
}
