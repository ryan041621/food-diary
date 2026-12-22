import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'menu_ocr.dart';

const _origin = String.fromEnvironment('FOOD_DIARY_API_ORIGIN');
const _device = MethodChannel('food_diary/device');

/// 안드로이드는 웹과 같은 인식 도구를 화면에 보이지 않는 WebView에서 돌린다(MenuBoard.kt).
/// 도구와 모델만 운영 주소에서 받고, 사진은 휴대폰 밖으로 보내지 않는다.
MenuReader? get menuReader =>
    Platform.isAndroid && _origin.startsWith('https://') ? _read : null;

Future<List<MenuLine>> _read(Uint8List image) async {
  final menus = await _device.invokeMethod<String>('readMenuBoard', {
    'photo': image,
    'origin': _origin,
  });
  return MenuLine.fromJson(jsonDecode(menus!));
}
