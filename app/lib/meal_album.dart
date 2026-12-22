import 'date_label.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'diary_style.dart';
import 'food_photo.dart';

class MealAlbum extends StatefulWidget {
  const MealAlbum({
    super.key,
    required this.api,
    required this.visits,
    required this.openReviews,
  });
  final DiaryApi api;
  final List<Json> visits;
  final ValueChanged<Json> openReviews;

  @override
  State<MealAlbum> createState() => _MealAlbumState();
}

class _MealAlbumState extends State<MealAlbum> {
  final search = TextEditingController();
  int minimum = 0;
  String order = '최근순';
  void browse(List<({Json visit, Json review})> photos) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('사진 넘겨보기')),
          body: SafeArea(
            child: PageView.builder(
              itemCount: photos.length,
              itemBuilder: (ctx, i) {
                final (:visit, :review) = photos[i];
                return Column(
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (_, box) => Center(
                          child: FoodPhoto(
                            api: widget.api,
                            id: review['foodUploadId'],
                            menuName: review['menuName'],
                            height: box.maxHeight,
                            expandable: true,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    ),
                    ListTile(
                      title: Text(
                        "${review['menuName']} · ★ ${review['stars']}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        "${dayLabel(visit['recordedDate'] as String)} · ${visit['storeName']}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Text('${i + 1} / ${photos.length}'),
                      onTap: () {
                        Navigator.pop(ctx);
                        widget.openReviews(visit);
                      },
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final term = search.text.trim().toLowerCase();
    final photos = [
      for (final visit in widget.visits)
        for (final review in objects(visit['reviews'] ?? []))
          if (review['foodUploadId'] is String &&
              (review['stars'] as int) >= minimum &&
              ((visit['storeName'] as String).toLowerCase().contains(term) ||
                  (review['menuName'] as String).toLowerCase().contains(term)))
            (visit: visit, review: review),
    ];
    if (order != '최근순')
      photos.sort((a, b) {
        final diff = (a.visit['recordedDate'] as String).compareTo(
          b.visit['recordedDate'],
        );
        if (order == '오래된 순') return diff;
        final rating = (b.review['stars'] as int).compareTo(a.review['stars']);
        return rating == 0 ? -diff : rating;
      });
    final count = photos.map((p) => p.visit['id']).toSet().length;
    return CustomScrollView(
      scrollCacheExtent: const ScrollCacheExtent.pixels(0),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: '식당명 또는 메뉴명',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: '검색어 지우기',
                            icon: const Icon(Icons.clear),
                            onPressed: () => setState(search.clear),
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    PopupMenuButton<String>(
                      tooltip: '사진 정렬',
                      onSelected: (o) => setState(() => order = o),
                      itemBuilder: (_) => [
                        for (final o in ['최근순', '오래된 순', '별점 높은 순'])
                          PopupMenuItem(value: o, child: Text(o)),
                      ],
                      child: Chip(label: Text(order)),
                    ),
                    if (photos.isNotEmpty)
                      ActionChip(
                        tooltip: '사진을 한 장씩 크게 넘겨봐요',
                        avatar: const Icon(Icons.slideshow, size: 18),
                        label: const Text('넘겨보기'),
                        onPressed: () => browse(photos),
                      ),
                    for (final entry in {0: '전체', 4: '4점 이상', 5: '5점'}.entries)
                      ChoiceChip(
                        label: Text(entry.value),
                        selected: minimum == entry.key,
                        onSelected: (_) => setState(() => minimum = entry.key),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    photos.isEmpty
                        ? term.isEmpty && minimum == 0
                              ? '이 달에 저장한 음식 사진이 없어요.'
                              : '조건에 맞는 사진이 없어요.'
                        : '사진 ${photos.length}장 · 방문 $count건',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: MediaQuery.sizeOf(context).width < 320 ? 1 : 2,
              mainAxisExtent: 168 + MediaQuery.textScalerOf(context).scale(74),
              crossAxisSpacing: 10,
              mainAxisSpacing: 12,
            ),
            itemCount: photos.length,
            itemBuilder: (_, index) {
              final (:visit, :review) = photos[index];
              final menu = review['menuName'] as String;
              final id = review['foodUploadId'] as String;
              final day = dayLabel(visit['recordedDate'] as String);
              return Material(
                key: ValueKey(id),
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    SizedBox(
                      height: 134,
                      child: ColoredBox(
                        color: mint,
                        child: Center(
                          child: FoodPhoto(
                            api: widget.api,
                            id: id,
                            menuName: menu,
                            height: 134,
                            expandable: true,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: InkWell(
                        onTap: () => widget.openReviews(visit),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                menu,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Text(
                                visit['storeName'] as String,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      "$day · ★ ${review['stars']}",
                                      style: const TextStyle(color: forest),
                                    ),
                                  ),
                                  const Icon(
                                    Icons.chevron_right,
                                    color: forest,
                                    semanticLabel: '방문 리뷰 보기',
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
