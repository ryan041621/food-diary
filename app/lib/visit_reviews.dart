import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'meal_photo.dart';

String _photoId() {
  final value = requestKey();
  return '${value.substring(0, 8)}-${value.substring(8, 12)}-4${value.substring(13, 16)}-8${value.substring(17, 20)}-${value.substring(20, 32)}';
}

class VisitReviews extends StatefulWidget {
  const VisitReviews({
    super.key,
    required this.api,
    required this.visit,
    this.pickPhoto = pickMealPhoto,
  });
  final DiaryApi api;
  final Json visit;
  final Future<MealPhoto?> Function() pickPhoto;
  @override
  State<VisitReviews> createState() => _VisitReviewsState();
}

class _VisitReviewsState extends State<VisitReviews> {
  final body = TextEditingController();
  final images = <String, Future<Uint8List>>{};
  List<Json>? menus;
  List<Json> reviews = [];
  String? menuId;
  int stars = 0;
  MealPhoto? photo;
  String photoId = _photoId();
  String key = requestKey();
  bool busy = false;
  String message = '';
  bool reload = false;

  @override
  void initState() {
    super.initState();
    run(load);
  }

  @override
  void dispose() {
    body.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await action();
    } catch (e) {
      message += e is ApiFailure ? e.message : '연결을 확인하고 다시 시도해 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() async {
    reload = true;
    final items = await widget.api.get("/visits/${widget.visit['id']}/reviews");
    reviews = objects(items['items']);
    images.removeWhere((id, _) => !reviews.any((r) => r['foodUploadId'] == id));
    final catalog = await widget.api.get(
      "/stores/${widget.visit['storeId']}/menus",
    );
    menus = objects(catalog['menus']);
    reload = false;
  }

  Future<void> selectPhoto() async {
    final chosen = await widget.pickPhoto();
    if (chosen == null) return;
    photo = chosen;
    photoId = _photoId();
    key = requestKey();
  }

  Future<void> save() async {
    if (menuId == null || stars == 0 || photo == null) {
      message = '대표 메뉴, 별점과 사진 한 장을 선택해 주세요.';
      return;
    }
    final data = {
      'visitId': widget.visit['id'],
      'menuId': menuId,
      'foodUploadId': photoId,
      'stars': stars,
      'body': body.text.trim(),
      'visibility': 'private',
    };
    await widget.api.putFoodPhoto(photoId, photo!);
    if (!mounted) return;
    final result = await widget.api.post('/reviews', data, key);
    if (!mounted) return;
    message = switch (result['xpStatus']) {
      'daily_limit' => '저장했어요. 오늘의 기본 XP 지급 한도에 도달했어요.',
      'already_awarded' => '저장했어요. 이 방문의 XP는 이미 받았어요.',
      _ => "리뷰 저장 완료 · +${result['xpGranted']} XP",
    };
    key = requestKey();
    body.clear();
    photo = null;
    menuId = null;
    stars = 0;
    await load();
  }

  Future<void> change(Json review, String? visibility) async {
    if (visibility == null || visibility == 'public') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(visibility == null ? '리뷰를 삭제할까요?' : '사진과 리뷰를 공개할까요?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('취소'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('확인'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await run(() async {
      await widget.api.changeReview(review['id'] as String, visibility);
      await load();
    });
  }

  Widget saved(Json review) {
    final id = review['foodUploadId'] as String;
    final isPrivate = review['visibility'] == 'private';
    return Card(
      child: Column(
        children: [
          ListTile(
            title: Text("${review['menuName']} · ${review['stars']}점"),
            subtitle: Text(review['body'] as String? ?? ''),
          ),
          FutureBuilder<Uint8List>(
            future: images.putIfAbsent(
              id,
              () => widget.api.photo(
                widget.api.origin.resolve('/v1/food-photos/$id').toString(),
              ),
            ),
            builder: (_, snapshot) {
              if (snapshot.hasError)
                return TextButton(
                  onPressed: () => setState(() => images.remove(id)),
                  child: const Text('사진 다시 불러오기'),
                );
              if (!snapshot.hasData) return const SizedBox(height: 120);
              return Image.memory(
                snapshot.data!,
                height: 160,
                errorBuilder: (_, _, _) => const Text('사진 표시 실패'),
              );
            },
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: busy
                    ? null
                    : () => change(review, isPrivate ? 'public' : 'private'),
                child: Text(isPrivate ? '공개로 변경' : '비공개로 변경'),
              ),
              TextButton(
                onPressed: busy ? null : () => change(review, null),
                child: const Text('삭제'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text("${widget.visit['storeName']} · 메뉴 리뷰")),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text("방문 날짜 · ${widget.visit['recordedDate']}"),
            if (busy) const LinearProgressIndicator(),
            if (message.isNotEmpty) Text(message),
            if (reload && !busy)
              TextButton(
                onPressed: () => run(load),
                child: const Text('다시 불러오기'),
              ),
            if (menus?.isEmpty == true)
              const Text('등록된 메뉴가 없어요. 식당 메뉴에서 제안한 뒤 승인되면 리뷰를 남길 수 있어요.'),
            if (menus?.isNotEmpty == true) ...[
              const Text('대표 메뉴 한 가지'),
              Wrap(
                spacing: 6,
                children: [
                  for (final menu in menus!)
                    ChoiceChip(
                      label: Text(menu['name'] as String),
                      selected: menuId == menu['id'],
                      onSelected: busy
                          ? null
                          : (_) => setState(() {
                              menuId = menu['id'] as String;
                              key = requestKey();
                            }),
                    ),
                ],
              ),
              Wrap(
                children: [
                  for (var n = 1; n <= 5; n++)
                    IconButton(
                      tooltip: '$n점',
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              stars = n;
                              key = requestKey();
                            }),
                      icon: Icon(n <= stars ? Icons.star : Icons.star_border),
                    ),
                ],
              ),
              if (photo != null)
                Image.memory(
                  photo!.bytes,
                  height: 140,
                  errorBuilder: (_, _, _) => const Text('미리보기 실패'),
                ),
              OutlinedButton(
                onPressed: busy ? null : () => run(selectPhoto),
                child: Text(photo == null ? '음식 사진 1장 선택' : '사진 교체'),
              ),
              TextField(
                controller: body,
                enabled: !busy,
                maxLength: 1000,
                onChanged: (_) => key = requestKey(),
                decoration: const InputDecoration(labelText: '한줄평 (선택)'),
              ),
              FilledButton(
                onPressed: busy ? null : () => run(save),
                child: const Text('비공개 리뷰 저장'),
              ),
            ],
            const Divider(),
            Text('이 방문에 남긴 리뷰 ${reviews.length}개'),
            for (final review in reviews)
              KeyedSubtree(key: ValueKey(review['id']), child: saved(review)),
          ],
        ),
      ),
    ),
  );
}
