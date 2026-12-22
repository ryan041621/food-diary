import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'diary_style.dart';
import 'naver_result.dart';

/// Naver results shown in place when no registered store matches.
class NaverInline extends StatefulWidget {
  const NaverInline({
    super.key,
    required this.api,
    required this.term,
    required this.onOpen,
    this.empty = '검색 결과가 없어요. 다른 검색어를 입력해 보세요.',
  });
  final DiaryApi api;
  final String term, empty;
  final VoidCallback? onOpen;
  @override
  State<NaverInline> createState() => _NaverInlineState();
}

class _NaverInlineState extends State<NaverInline> {
  late final Future<List<Json>> results = load();
  Future<List<Json>> load() async => objects(
    (await widget.api.get(
      '/search/naver?q=${Uri.encodeQueryComponent(widget.term)}',
    ))['items'],
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Json>>(
    future: results,
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return const Text('푸드다이어리에 등록된 식당이 없어요. 네이버 지역 검색도 지금은 사용할 수 없어요.');
      if (!snapshot.hasData) return const LinearProgressIndicator();
      final items = snapshot.requireData;
      if (items.isEmpty) return Text(widget.empty);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('푸드다이어리에 등록된 식당은 없어요. 네이버 지역 검색 결과예요.'),
          SectionTitle(Icons.travel_explore, '네이버 검색 결과 ${items.length}곳'),
          for (final item in items)
            Card(
              child: ListTile(
                title: Text(naverText(item, 'title')),
                subtitle: Text(
                  [
                    naverText(item, 'category'),
                    [
                      for (final k in ['roadAddress', 'address'])
                        naverText(item, k),
                    ].firstWhere((s) => s.isNotEmpty, orElse: () => ''),
                  ].where((s) => s.isNotEmpty).join('\n'),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: widget.onOpen,
              ),
            ),
        ],
      );
    },
  );
}
