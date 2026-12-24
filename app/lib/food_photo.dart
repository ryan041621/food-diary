import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'photo_preview.dart';

class FoodPhoto extends StatefulWidget {
  const FoodPhoto({
    super.key,
    required this.api,
    required this.id,
    required this.menuName,
    this.height = 160,
    this.expandable = false,
    this.publicReview = false,
    this.fit = BoxFit.cover,
    this.thumbnail = false,
  });
  // Fills a small box and never shows a retry button inside it.
  final bool thumbnail;
  final DiaryApi api;
  final String id;
  final String menuName;
  final double height;
  final bool publicReview;
  final bool expandable;
  // Only the expandable preview fills a box, so only it can crop.
  final BoxFit fit;

  @override
  State<FoodPhoto> createState() => _FoodPhotoState();
}

class _FoodPhotoState extends State<FoodPhoto> {
  Future<Uint8List>? bytes;

  Future<Uint8List> load() => widget.api.photo(
    widget.api.origin
        .resolve(
          widget.publicReview
              ? '/v1/reviews/${widget.id}/photo'
              : '/v1/food-photos/${widget.id}',
        )
        .toString(),
  );

  @override
  void didUpdateWidget(FoodPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id ||
        oldWidget.api != widget.api ||
        oldWidget.publicReview != widget.publicReview)
      bytes = null;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: bytes ??= load(),
    builder: (_, snapshot) {
      if (snapshot.connectionState != ConnectionState.done)
        return SizedBox(height: widget.height);
      if (snapshot.hasError && widget.thumbnail) {
        return const ColoredBox(
          color: Color(0xffe3f2e8),
          child: Icon(Icons.restaurant_outlined, size: 22),
        );
      }
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () => setState(() {
            bytes = null;
          }),
          child: const Text('사진 다시 불러오기'),
        );
      }
      if (widget.expandable) {
        return PhotoPreview(
          snapshot.requireData,
          '${widget.menuName} 사진',
          height: widget.height,
          width: double.infinity,
          fit: widget.fit,
        );
      }
      return Image.memory(
        snapshot.requireData,
        height: widget.height,
        width: widget.thumbnail ? double.infinity : null,
        fit: widget.thumbnail ? BoxFit.cover : null,
        cacheHeight: (widget.height * MediaQuery.devicePixelRatioOf(context))
            .ceil()
            .clamp(1, 1024),
        semanticLabel: '${widget.menuName} 사진',
        errorBuilder: (_, _, _) => const Text('사진 표시 실패'),
      );
    },
  );
}
