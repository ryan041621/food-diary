import 'dart:ui' as ui;
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';

import 'diary_api.dart';

Future<MealPhoto?> pickMealPhoto({int limit = 1024}) async {
  final bytes = await pickImageFile();
  return bytes == null ? null : prepareMealPhoto(bytes, limit: limit);
}

/// 원본 파일 바이트. 메뉴판 글자 인식처럼 기기 안에서만 쓰고 업로드하지 않는다.
Future<Uint8List?> pickImageFile() async {
  const types = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
  };
  final file = await openFile(
    acceptedTypeGroups: [
      XTypeGroup(
        label: '음식 사진',
        extensions: types.keys.toList(),
        mimeTypes: types.values.toSet().toList(),
      ),
    ],
  );
  if (file == null) return null;
  final type = types[file.name.split('.').last.toLowerCase()];
  final length = await file.length();
  if (type == null || length < 1 || length > 10485760) {
    throw const ApiFailure(
      400,
      'PHOTO_INVALID',
      '10 MB 이하의 JPEG, PNG 또는 WebP 사진을 선택해 주세요.',
    );
  }
  return file.readAsBytes();
}

// Re-encode pixels only. Original file names and camera metadata stay on device.
Future<MealPhoto> prepareMealPhoto(Uint8List bytes, {int limit = 1024}) async {
  const invalid = ApiFailure(
    400,
    'PHOTO_INVALID',
    '사진을 열 수 없어요. 다른 사진을 선택해 주세요.',
  );
  if (bytes.isEmpty || bytes.length > 10485760) throw invalid;
  if (limit < 1 || limit > 1024) throw invalid;
  ui.Codec? codec;
  ui.Image? image;
  try {
    // Encoded ImageDescriptor dimensions are unsupported on Flutter web.
    // The codec owns the buffer and supplies the decoded dimensions here.
    codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (width, height) {
        final longest = math.max(width, height);
        if (longest > 16384 || width * height > 50000000) throw invalid;
        if (longest <= limit) return const ui.TargetImageSize();
        return ui.TargetImageSize(
          width: math.max(1, (width * limit / longest).round()),
          height: math.max(1, (height * limit / longest).round()),
        );
      },
    );
    if (codec.frameCount != 1) throw invalid;
    image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) throw invalid;
    return MealPhoto('food.png', 'image/png', Uint8List.sublistView(png));
  } catch (_) {
    throw invalid;
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}
