import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'external_stub.dart' if (dart.library.js_interop) 'external_web.dart';

class NaverSearch extends StatefulWidget {
  const NaverSearch({super.key, required this.api, required this.query});
  final DiaryApi api;
  final String query;

  @override
  State<NaverSearch> createState() => _NaverSearchState();
}

class _NaverSearchState extends State<NaverSearch> {
  late final Future<Json> result = widget.api.get(
    '/search/naver?q=${Uri.encodeQueryComponent(widget.query)}',
  );

  Widget link(String label, String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        raw.contains('\\')) {
      return const SizedBox.shrink();
    }
    return kIsWeb
        ? TextButton(
            onPressed: () => openExternal(uri),
            child: Text('$label · ${uri.host} ↗'),
          )
        : SelectableText('$label · $uri');
  }

  Widget row(Json item) {
    String plain(String key) => (item[key] as String? ?? '')
        .replaceAll(RegExp(r'</?b>', caseSensitive: false), '')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              plain('title'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final field in [
              'category',
              'description',
              'roadAddress',
              'address',
              'telephone',
            ])
              if (plain(field).isNotEmpty) Text(plain(field)),
            link('원본 링크', plain('link')),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('네이버 지역 검색')),
    body: SafeArea(
      child: FutureBuilder<Json>(
        future: result,
        builder: (context, snapshot) {
          final items = snapshot.data == null
              ? <Json>[]
              : objects(snapshot.data!['items']);
          final limited =
              snapshot.error is ApiFailure &&
              (snapshot.error as ApiFailure).status == 429;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('“${widget.query}” · 출처 네이버 지역 검색'),
              link(
                '네이버 지도에서 보기',
                Uri.https(
                  'map.naver.com',
                  '/p/search/${widget.query}',
                ).toString(),
              ),
              if (snapshot.hasError)
                Text(limited ? '네이버 검색 한도에 도달했어요.' : '네이버 검색을 사용할 수 없어요.')
              else if (!snapshot.hasData)
                const LinearProgressIndicator()
              else if (items.isEmpty)
                const Text('네이버 지역 검색 결과가 없어요.')
              else
                for (final item in items) row(item),
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('등록된 식당 목록으로 돌아가기'),
              ),
            ],
          );
        },
      ),
    ),
  );
}
