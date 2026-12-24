import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'diary_style.dart';
import 'public_restaurant_search.dart';
import 'store_position.dart';

// UI-073: 앱에 없는 식당을 검색하면 공공데이터에서 내 위치에 가까운 순으로 먼저 보여 준다.
// 위치 권한이 이미 있으면 바로 찾고, 없으면 버튼을 눌렀을 때만 권한을 묻는다.
class PublicNearby extends StatefulWidget {
  const PublicNearby({
    super.key,
    required this.api,
    required this.term,
    required this.onPick,
    required this.quiet,
    required this.ask,
  });
  final DiaryApi api;
  final String term;
  final void Function(PublicRestaurant row) onPick;
  final Future<StorePosition?> Function() quiet, ask;
  @override
  State<PublicNearby> createState() => _PublicNearbyState();
}

class _PublicNearbyState extends State<PublicNearby> {
  StorePosition? here;
  PublicResults? found;
  bool loading = true, asked = false;
  String? note;

  @override
  void initState() {
    super.initState();
    if (widget.term.characters.length >= 2) {
      load(widget.quiet);
    } else {
      loading = false;
    }
  }

  Future<void> load(Future<StorePosition?> Function() locate) async {
    setState(() {
      loading = true;
      note = null;
    });
    try {
      here = await locate();
      if (!mounted) return;
      if (here == null) {
        setState(() {
          loading = false;
          if (asked) note = '위치를 확인할 수 없어요. 위치 권한을 확인해 주세요.';
        });
        return;
      }
      final result = await findPublicRestaurants(widget.api, widget.term, here: here);
      if (mounted) {
        setState(() {
          found = result;
          loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          note = '공공데이터에서 가까운 식당을 찾지 못했어요.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.term.characters.length < 2) return const SizedBox.shrink();
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(),
      );
    }
    final list = found;
    if (list == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (note != null) Text(note!),
          OutlinedButton.icon(
            icon: const Icon(Icons.my_location),
            label: const Text('내 위치에서 가까운 곳 찾기'),
            onPressed: () {
              asked = true;
              load(widget.ask);
            },
          ),
          const SizedBox(height: 8),
        ],
      );
    }
    if (!list.nearby || list.items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(bottom: 8),
        child: Text('내 위치 근처의 공공데이터에서는 찾지 못했어요.'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(Icons.near_me, '가까운 식당'),
        const Text('눌러서 이름·주소·위치가 채워진 채로 등록해요.'),
        for (final row in list.items)
          Card(
            child: ListTile(
              title: Text(row.name),
              subtitle: Text(row.address),
              trailing: Text(publicDistance(here, row)),
              onTap: () => widget.onPick(row),
            ),
          ),
        Text(
          '출처: 행정안전부 일반음식점 인허가 정보(공공데이터포털)',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
