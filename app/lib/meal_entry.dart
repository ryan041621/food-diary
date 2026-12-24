import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'diary_style.dart';
import 'meal_photo.dart';
import 'page_layout.dart';

const starWords = ['', '아쉬워요', '조금 아쉬워요', '무난해요', '맛있어요', '또 먹고 싶어요'];

/// The review half of a record: one photo, one menu and a star rating.
/// It lives only in memory, so a photo is never written to browser storage.
class MealDraft {
  String? storeId, menuId;
  bool typing = false;
  int stars = 0;
  MealPhoto? photo;
  String photoId = photoIdKey();
  // A retry after a lost response must reuse the key, so only edits renew it.
  String key = requestKey();
  final customName = TextEditingController();
  final body = TextEditingController();

  bool get hasMenu => typing ? customName.text.trim().isNotEmpty : menuId != null;
  bool get touched =>
      menuId != null ||
      customName.text.trim().isNotEmpty ||
      stars > 0 ||
      photo != null ||
      body.text.trim().isNotEmpty;
  List<String> get missing => [
    if (photo == null) '사진',
    if (!hasMenu) '메뉴',
    if (stars == 0) '별점',
  ];
  bool get complete => missing.isEmpty;

  void edit([VoidCallback? change]) {
    change?.call();
    key = requestKey();
  }

  void usePhoto(MealPhoto? value) => edit(() {
    photo = value;
    photoId = photoIdKey();
  });

  // Another restaurant keeps the photo and rating but not its menu.
  void openStore(String id) {
    if (storeId == id) return;
    storeId = id;
    edit(() {
      menuId = null;
      typing = false;
      customName.clear();
    });
  }

  Future<Json> send(DiaryApi api, String visitId) async {
    await api.putFoodPhoto(photoId, photo!);
    return api.post('/reviews', {
      'visitId': visitId,
      if (typing) 'menuName': customName.text.trim() else 'menuId': menuId,
      'foodUploadId': photoId,
      'stars': stars,
      'body': body.text.trim(),
      'visibility': 'private',
    }, key);
  }

  void dispose() {
    customName.dispose();
    body.dispose();
  }
}

/// What the member earned, in the words both record screens use.
String reviewReward(Json result) {
  final bonus = result['missionXp'] as int? ?? 0;
  return switch (result['xpStatus']) {
        'daily_limit' => '오늘의 기본 XP 지급 한도에 도달했어요.',
        'already_awarded' => '이 방문의 XP는 이미 받았어요.',
        _ => "+${result['xpGranted'] ?? 0} XP",
      } +
      (bonus > 0 ? ' · 미션 +$bonus XP' : '');
}

class StarPicker extends StatelessWidget {
  const StarPicker({super.key, required this.stars, required this.onPick});
  final int stars;
  final ValueChanged<int>? onPick;
  @override
  Widget build(BuildContext context) => Wrap(
    children: [
      for (var n = 1; n <= 5; n++)
        IconButton(
          tooltip: '$n점',
          color: n <= stars ? const Color(0xffaf6500) : muted,
          iconSize: 34,
          onPressed: onPick == null ? null : () => onPick!(n),
          icon: Icon(n <= stars ? Icons.star_rounded : Icons.star_border_rounded),
        ),
    ],
  );
}

class MealFields extends StatefulWidget {
  const MealFields({
    super.key,
    required this.api,
    required this.storeId,
    required this.draft,
    required this.enabled,
    required this.onChanged,
    this.pickPhoto,
  });
  final DiaryApi api;
  final String storeId;
  final MealDraft draft;
  final bool enabled;
  final VoidCallback onChanged;
  final Future<MealPhoto?> Function()? pickPhoto;
  @override
  State<MealFields> createState() => _MealFieldsState();
}

class _MealFieldsState extends State<MealFields> {
  List<Json>? menus;
  bool failed = false;
  String photoError = '';
  MealDraft get draft => widget.draft;

  @override
  void initState() {
    super.initState();
    draft.openStore(widget.storeId);
    load();
  }

  @override
  void didUpdateWidget(MealFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storeId == widget.storeId && oldWidget.draft == draft) return;
    draft.openStore(widget.storeId);
    menus = null;
    load();
  }

  Future<void> load() async {
    final id = widget.storeId;
    failed = false;
    List<Json>? found;
    try {
      found = objects((await widget.api.get('/stores/$id/menus'))['menus']);
    } catch (_) {}
    if (!mounted || id != widget.storeId) return;
    setState(() {
      menus = found;
      failed = found == null;
      if (found != null &&
          draft.menuId != null &&
          !found.any((m) => m['id'] == draft.menuId))
        draft.edit(() => draft.menuId = null);
      if (found?.isEmpty == true) draft.typing = true;
    });
    widget.onChanged();
  }

  void change(VoidCallback action) {
    draft.edit(action);
    widget.onChanged();
  }

  Future<void> choosePhoto() async {
    final target = draft;
    setState(() => photoError = '');
    try {
      final chosen =
          await (widget.pickPhoto?.call() ??
              pickMealPhoto(limit: widget.api.photoPilot ? 512 : 1024));
      if (chosen == null || !mounted || target != draft || !widget.enabled)
        return;
      target.usePhoto(chosen);
      widget.onChanged();
    } catch (e) {
      if (mounted)
        setState(
          () => photoError = e is ApiFailure
              ? e.message
              : '사진을 열 수 없어요. 다른 사진을 선택해 주세요.',
        );
    }
  }

  Widget photoArea() {
    final photo = draft.photo;
    if (photo == null)
      return Material(
        color: mint,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.enabled ? choosePhoto : null,
          child: const SizedBox(
            height: 150,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_a_photo_outlined, size: 34, color: forest),
                SizedBox(height: 8),
                Text(
                  '음식 사진 넣기',
                  style: TextStyle(
                    color: forest,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: 230,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.memory(
              photo.bytes,
              fit: BoxFit.cover,
              semanticLabel: '고른 음식 사진',
              errorBuilder: (_, _, _) => const ColoredBox(
                color: mint,
                child: Center(child: Text('미리보기 실패')),
              ),
            ),
            Positioned(
              right: 10,
              bottom: 10,
              child: Row(
                children: [
                  IconButton.filled(
                    tooltip: '사진 빼기',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: ink,
                    ),
                    onPressed: widget.enabled
                        ? () {
                            draft.usePhoto(null);
                            widget.onChanged();
                          }
                        : null,
                    icon: const Icon(Icons.close),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: ink,
                    ),
                    onPressed: widget.enabled ? choosePhoto : null,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('사진 바꾸기'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final heading = Theme.of(context).textTheme.titleMedium;
    final found = menus;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: double.infinity, child: photoArea()),
        if (photoError.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(liveRegion: true, child: Text(photoError)),
          ),
        const SizedBox(height: 18),
        Text('뭘 드셨어요?', style: heading),
        const SizedBox(height: 6),
        if (failed)
          TextButton(
            onPressed: () {
              load();
              setState(() {});
            },
            child: const Text('메뉴 다시 불러오기'),
          )
        else if (found == null)
          const Text('메뉴 불러오는 중…')
        else if (found.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final menu in found)
                ChoiceChip(
                  label: Text(menu['name'] as String),
                  selected: !draft.typing && draft.menuId == menu['id'],
                  onSelected: widget.enabled
                      ? (_) => change(() {
                          draft.menuId = menu['id'] as String;
                          draft.typing = false;
                        })
                      : null,
                ),
              ActionChip(
                avatar: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('직접 입력'),
                onPressed: widget.enabled
                    ? () => change(() {
                        draft.typing = true;
                        draft.menuId = null;
                      })
                    : null,
              ),
            ],
          ),
        if (draft.typing) ...[
          const SizedBox(height: 8),
          TextField(
            controller: draft.customName,
            enabled: widget.enabled,
            maxLength: 120,
            buildCounter: lateCounter,
            onChanged: (_) => change(() {}),
            decoration: const InputDecoration(
              labelText: '먹은 메뉴 이름',
              hintText: '예) 고기국수',
            ),
          ),
        ],
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('맛은요?', style: heading),
            if (draft.stars > 0)
              Text(
                '${draft.stars}점 · ${starWords[draft.stars]}',
                style: const TextStyle(
                  color: Color(0xff8a5200),
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
        StarPicker(
          stars: draft.stars,
          onPick: widget.enabled
              ? (n) => change(() => draft.stars = n)
              : null,
        ),
        const SizedBox(height: 10),
        TextField(
          controller: draft.body,
          enabled: widget.enabled,
          minLines: 1,
          maxLines: 4,
          maxLength: 1000,
          buildCounter: lateCounter,
          onChanged: (_) => change(() {}),
          decoration: const InputDecoration(labelText: '한줄평 (선택)'),
        ),
      ],
    );
  }
}
