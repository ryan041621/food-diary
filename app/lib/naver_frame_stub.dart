import 'package:material_ui/material_ui.dart';

import 'naver_map.dart';

const hasNaverMap = false;
Widget naverFrame(
  List<MapPoint?> points, {
  List<String>? names,
  ValueChanged<int>? onSelect,
  ValueChanged<MapPoint?>? onPick,
  bool reference = false,
}) => const SizedBox.shrink();
