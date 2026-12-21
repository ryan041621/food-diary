import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'menu_ocr.dart';

// web/menu-ocr.js가 정의한다. 사진은 기기 안에서만 읽고 서버로 보내지 않는다.
@JS('readMenuBoard')
external JSPromise<JSString> _readMenuBoard(JSUint8Array image);

MenuReader? get menuReader => globalContext.has('readMenuBoard') ? _read : null;

Future<List<MenuLine>> _read(Uint8List image) async => MenuLine.fromJson(
  jsonDecode((await _readMenuBoard(image.toJS).toDart).toDart),
);
