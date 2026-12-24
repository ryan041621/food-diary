import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'diary_navigation.dart';
import 'location_review.dart';
import 'page_layout.dart';

// DEV-102: 회원이 ‘위치가 달라요’로 알린 식당. 누르면 기존 위치 검토 화면을 연다.
class LocationReports extends StatefulWidget {
  const LocationReports({super.key, required this.api});
  final DiaryApi api;
  @override
  State<LocationReports> createState() => _LocationReportsState();
}

class _LocationReportsState extends State<LocationReports> {
  List<Json>? items;
  String message = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final data = await widget.api.get('/admin/location-reports');
      if (mounted) {
        setState(() {
          items = [for (final row in data['items'] as List) row as Json];
          message = '';
        });
      }
    } catch (error) {
      if (mounted) setState(() => message = error is ApiFailure ? error.message : '위치 알림을 불러오지 못했어요.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('식당 위치 알림')),
    bottomNavigationBar: const DetailNavigation(),
    body: PageWidth(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('회원이 공공데이터 위치가 다르다고 알린 식당이에요. 위치를 검토해 저장하면 목록에서 빠져요.'),
          const SizedBox(height: 12),
          if (message.isNotEmpty) Text(message),
          if (items == null && message.isEmpty)
            const Center(child: CircularProgressIndicator()),
          if (items case final list? when list.isEmpty)
            const Text('지금 확인할 위치 알림이 없어요.'),
          for (final row in items ?? const <Json>[])
            ListTile(
              title: Text(row['name'] as String? ?? ''),
              subtitle: Text("${row['address']} · 알림 ${row['reports']}건"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                await Navigator.push<bool>(
                  context,
                  MaterialPageRoute<bool>(
                    builder: (_) => StoreLocation(api: widget.api, store: row),
                  ),
                );
                if (mounted) await load();
              },
            ),
        ],
      ),
    ),
  );
}
