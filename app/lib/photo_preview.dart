import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

class PhotoPreview extends StatelessWidget {
  const PhotoPreview(
    this.bytes,
    this.label, {
    super.key,
    this.height = 140,
    this.width,
  });
  final Uint8List bytes;
  final String label;
  final double height;
  final double? width;
  Widget image() => Image.memory(
    bytes,
    fit: BoxFit.contain,
    semanticLabel: label,
    errorBuilder: (_, _, _) => const Text('미리보기 실패'),
  );
  @override
  Widget build(BuildContext context) => Tooltip(
    message: '$label 확대',
    child: InkWell(
      onTap: () => showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Expanded(
                child: InteractiveViewer(
                  maxScale: 6,
                  child: Center(child: image()),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('닫기'),
              ),
            ],
          ),
        ),
      ),
      child: SizedBox(width: width, height: height, child: image()),
    ),
  );
}
