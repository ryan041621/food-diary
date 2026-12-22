import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';

Future<Json?> chooseRegion(
  BuildContext context,
  DiaryApi api,
  List<Json> path, {
  String emptyMessage = '등록된 지역이 없어요.',
}) {
  var term = '';
  final choices = api.get(
    path.isEmpty
        ? '/ranking-regions'
        : "/ranking-regions?parentId=${path.last['id']}",
  );
  return showDialog<Json>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(['시도 선택', '시군구 선택', '읍면동 선택'][path.length]),
      content: SizedBox(
        width: 360,
        child: FutureBuilder<Json>(
          future: choices,
          builder: (_, state) {
            if (state.hasError) return const Text('지역을 불러오지 못했어요. 다시 선택해 주세요.');
            if (!state.hasData) return const LinearProgressIndicator();
            final items = objects(state.requireData['items']);
            if (items.isEmpty) return Text(emptyMessage);
            return StatefulBuilder(
              builder: (_, update) {
                final filtered = items
                    .where(
                      (item) =>
                          (item['name'] as String).toLowerCase().contains(term),
                    )
                    .toList();
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      decoration: const InputDecoration(labelText: '지역 검색'),
                      onChanged: (value) =>
                          update(() => term = value.trim().toLowerCase()),
                    ),
                    if (filtered.isEmpty) const Text('검색 결과가 없어요.'),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: filtered.length,
                        itemBuilder: (_, i) => ListTile(
                          title: Text(filtered[i]['name'] as String),
                          onTap: () => Navigator.pop(ctx, filtered[i]),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('닫기'),
        ),
      ],
    ),
  );
}
