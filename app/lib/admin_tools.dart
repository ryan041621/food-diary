import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'diary_navigation.dart';
import 'store_requests.dart';
import 'report_queue.dart';
import 'menu_queue.dart';
import 'page_layout.dart';
import 'store_management.dart';
import 'location_review.dart';
import 'location_reports.dart';

class AdminTools extends StatefulWidget {
  const AdminTools({
    super.key,
    required this.api,
    required this.role,
    this.onStoreChanged,
  });
  final DiaryApi api;
  final String role;
  final ValueChanged<String>? onStoreChanged;
  @override
  State<AdminTools> createState() => _AdminToolsState();
}

class _AdminToolsState extends State<AdminTools> {
  DiaryApi get api => widget.api;
  String get role => widget.role;
  Json waiting = {};

  @override
  void initState() {
    super.initState();
    count();
  }

  // Counts are a convenience: without them the plain menu still works.
  Future<void> count() async {
    try {
      final data = await api.get('/admin/pending');
      if (mounted) setState(() => waiting = data);
    } catch (_) {}
  }

  String waitingLabel(String name, String key) => switch (waiting[key]) {
    final int n when n > 0 => '$name $n',
    _ => name,
  };

  Future<void> open(Widget page) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => page),
    );
    if (mounted) await count();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('관리 도구')),
    bottomNavigationBar: const DetailNavigation(),
    body: PageWidth(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children:
            [
                  OutlinedButton(
                    onPressed: () => open(
                      ReportQueue(api: api, canAct: role == 'moderator'),
                    ),
                    child: Text(
                      [
                        waitingLabel(
                          role == 'moderator' ? '신고 검토' : '신고 감사',
                          'reports',
                        ),
                        if (waiting['appeals'] case final int n when n > 0)
                          '이의 $n',
                      ].join(' · '),
                    ),
                  ),
                  if (role == 'moderator')
                    OutlinedButton(
                      onPressed: () => open(MenuQueue(api: api)),
                      child: Text(waitingLabel('메뉴 제안 검토', 'menus')),
                    ),
                  OutlinedButton(
                    onPressed: () async {
                      final changed = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute<bool>(
                          builder: (_) => StoreManagement(
                            onStoreChanged: widget.onStoreChanged,
                            api: api,
                            canAct: role == 'moderator',
                          ),
                        ),
                      );
                      if (context.mounted && changed == true)
                        Navigator.pop(context, true);
                    },
                    child: Text(role == 'moderator' ? '식당 정보 관리' : '식당 변경 이력'),
                  ),
                  if (role == 'moderator')
                    OutlinedButton(
                      onPressed: () => open(LocationReports(api: api)),
                      child: Text(waitingLabel('식당 위치 알림', 'locations')),
                    ),
                  if (role == 'moderator')
                    OutlinedButton(
                      onPressed: () => open(RevisitQueue(api: api)),
                      child: Text(waitingLabel('재방문 심사', 'revisits')),
                    ),
                  if (api.reviewsEnabled && !api.photoPilot)
                    TextButton(
                      onPressed: () =>
                          open(StoreRequests(api: api, admin: true)),
                      child: Text(waitingLabel('식당 등록·수정 검토', 'stores')),
                    ),
                ]
                .map(
                  (child) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: child,
                  ),
                )
                .toList(),
      ),
    ),
  );
}
