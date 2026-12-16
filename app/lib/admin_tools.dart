import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'diary_navigation.dart';
import 'store_requests.dart';
import 'report_queue.dart';
import 'menu_queue.dart';
import 'store_management.dart';
import 'location_review.dart';

class AdminTools extends StatelessWidget {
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('관리 도구')),
    bottomNavigationBar: const DetailNavigation(),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children:
          [
                OutlinedButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          ReportQueue(api: api, canAct: role == 'moderator'),
                    ),
                  ),
                  child: Text(role == 'moderator' ? '신고 검토' : '신고 감사'),
                ),
                if (role == 'moderator')
                  OutlinedButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => MenuQueue(api: api),
                      ),
                    ),
                    child: const Text('메뉴 제안 검토'),
                  ),
                OutlinedButton(
                  onPressed: () async {
                    final changed = await Navigator.push<bool>(
                      context,
                      MaterialPageRoute<bool>(
                        builder: (_) => StoreManagement(
                          onStoreChanged: onStoreChanged,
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
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => RevisitQueue(api: api),
                      ),
                    ),
                    child: const Text('재방문 심사'),
                  ),
                if (api.reviewsEnabled && !api.photoPilot)
                  TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => StoreRequests(api: api, admin: true),
                      ),
                    ),
                    child: const Text('식당 등록·수정 검토'),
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
  );
}
