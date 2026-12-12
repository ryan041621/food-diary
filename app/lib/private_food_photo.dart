import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';

class PrivateFoodPhoto extends StatefulWidget {
  const PrivateFoodPhoto({
    super.key,
    required this.api,
    required this.id,
    required this.menuName,
    this.height = 160,
  });
  final DiaryApi api;
  final String id;
  final String menuName;
  final double height;

  @override
  State<PrivateFoodPhoto> createState() => _PrivateFoodPhotoState();
}

class _PrivateFoodPhotoState extends State<PrivateFoodPhoto> {
  Future<Uint8List>? bytes;

  Future<Uint8List> load() => widget.api.photo(
    widget.api.origin.resolve('/v1/food-photos/${widget.id}').toString(),
  );

  @override
  void didUpdateWidget(PrivateFoodPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.api != widget.api) bytes = null;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: bytes ??= load(),
    builder: (_, snapshot) {
      if (snapshot.connectionState != ConnectionState.done)
        return SizedBox(height: widget.height);
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () => setState(() {
            bytes = null;
          }),
          child: const Text('사진 다시 불러오기'),
        );
      }
      return Image.memory(
        snapshot.requireData,
        height: widget.height,
        cacheHeight: (widget.height * MediaQuery.devicePixelRatioOf(context))
            .ceil()
            .clamp(1, 1024),
        semanticLabel: '${widget.menuName} 사진',
        errorBuilder: (_, _, _) => const Text('사진 표시 실패'),
      );
    },
  );
}
