import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:food_diary/diary_api.dart';
import 'package:food_diary/meal_photo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('rejects damaged and oversized input', () async {
    for (final bytes in [Uint8List(0), Uint8List(20), Uint8List(10485761)]) {
      await expectLater(prepareMealPhoto(bytes), throwsA(isA<ApiFailure>()));
    }
  });
  test('scales long side and discards trailing data', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xff884422), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(2048, 1024);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    final result = await prepareMealPhoto(
      Uint8List.fromList([
        ...Uint8List.sublistView(data!),
        ...utf8.encode('private-camera-data'),
      ]),
    );
    final trial = await prepareMealPhoto(
      Uint8List.sublistView(data),
      limit: 512,
    );
    final dims = ByteData.sublistView(trial.bytes);
    expect(dims.getUint32(16), 512);
    expect(dims.getUint32(20), 256);
    final header = ByteData.sublistView(result.bytes);
    expect(header.getUint32(16), 1024);
    expect(header.getUint32(20), 512);
    expect([2, 6], contains(result.bytes[25]));
    expect(latin1.decode(result.bytes), isNot(contains('private-camera-data')));
    expect(result.contentType, 'image/png');
  });
  test(
    'portrait JPEG becomes a decodable PNG preview on web and native',
    () async {
      final bytes = base64Decode(
        '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAUDBAQEAwUEBAQFBQUGBwwIBwcHBw8LCwkM'
        'EQ8SEhEPERETFhwXExQaFRERGCEYGh0dHx8fExciJCIeJBweHx7/2wBDAQUFBQcGBw4I'
        'CA4eFBEUHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4e'
        'Hh4eHh7/wAARCABQACgDASIAAhEBAxEB/8QAFQABAQAAAAAAAAAAAAAAAAAAAAf/xAAU'
        'EAEAAAAAAAAAAAAAAAAAAAAA/8QAFgEBAQEAAAAAAAAAAAAAAAAAAAcI/8QAFBEBAAAA'
        'AAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8ApADMSugAAAAAAAAAAAAAAAAAAAAAAAAA'
        'AAP/2Q==',
      );
      for (final limit in [32, 512]) {
        final photo = await prepareMealPhoto(bytes, limit: limit);
        final codec = await ui.instantiateImageCodec(photo.bytes);
        final preview = (await codec.getNextFrame()).image;
        expect(preview.width, limit == 32 ? 16 : 40);
        expect(preview.height, limit == 32 ? 32 : 80);
        preview.dispose();
        codec.dispose();
      }
    },
  );
}
