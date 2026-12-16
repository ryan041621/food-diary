import 'package:material_ui/material_ui.dart';

import 'naver_map.dart';

const hasNaverMap = false;
Widget naverFrame(
  List<MapPoint?> points, {
  ValueChanged<int>? onSelect,
  ValueChanged<MapPoint?>? onPick,
}) => const SizedBox.shrink();
