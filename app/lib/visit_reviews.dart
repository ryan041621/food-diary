import 'date_label.dart';
import 'page_layout.dart';
import 'store_visits.dart';
import 'diary_navigation.dart';
import 'diary_panels.dart';
import 'diary_style.dart';
import 'review_editor.dart';
import 'store_menus.dart';
import 'photo_preview.dart';
import 'capture_stub.dart' if (dart.library.js_interop) 'capture_web.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'meal_entry.dart';
import 'meal_photo.dart';
import 'food_photo.dart';

class VisitReviews extends StatefulWidget {
  const VisitReviews({
    super.key,
    required this.api,
    required this.visit,
    this.capture,
    this.showHome = false,
    this.pickPhoto,
    this.initial,
  });
  // Fields already filled on the record screen but not saved yet.
  final MealDraft? initial;
  final Future<({MealPhoto photo, Json? position})?> Function()? capture;
  final bool showHome;
  final DiaryApi api;
  final Json visit;
  final Future<MealPhoto?> Function()? pickPhoto;
  @override
  State<VisitReviews> createState() => _VisitReviewsState();
}

class _VisitReviewsState extends State<VisitReviews> {
  final body = TextEditingController();
  List<Json>? menus;
  List<Json> reviews = [];
  String? menuId;
  int stars = 0;
  MealPhoto? photo;
  Json? evidence;
  // Keep the original proof and key only in this screen's memory.
  ({Json proof, String key})? pendingVerification;
  List<String> tagOptions = [];
  final tags = <String>{};
  late String status = widget.visit['verification'] as String? ?? 'general';
  String photoId = photoIdKey();
  String key = requestKey();
  bool busy = false;
  String message = '';
  final notice = GlobalKey();
  String? storeNote, gpsStatus;
  bool reload = false;
  final customName = TextEditingController();
  // Older servers do not accept a hand-typed menu name.
  bool customEnabled = false, typing = false, adding = false;
  bool get custom => customEnabled && (typing || menus?.isEmpty == true);
  bool get menuChosen =>
      custom ? customName.text.trim().isNotEmpty : menuId != null;
  bool get canWrite =>
      menus?.isNotEmpty == true || (menus != null && customEnabled);
  bool get formOpen => reviews.isEmpty || adding || hasDraft();
  String phase = '';
  void progress(String value) {
    if (mounted) setState(() => phase = value);
  }

  @override
  void initState() {
    super.initState();
    if (widget.initial case final draft?) {
      menuId = draft.menuId;
      typing = draft.typing;
      customName.text = draft.customName.text;
      stars = draft.stars;
      photo = draft.photo;
      photoId = draft.photoId;
      key = draft.key;
      body.text = draft.body.text;
    }
    run(load);
  }

  @override
  void dispose() {
    body.dispose();
    customName.dispose();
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
      if (mounted)
        setState(() {
          busy = false;
          phase = '';
        });
      // A new photo pushes the result text below the screen, so bring it back.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = notice.currentContext;
        if (mounted && target != null)
          Scrollable.ensureVisible(
            target,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          );
      });
    }
  }

  Future<void> load() async {
    reload = true;
    final items = await widget.api.get("/visits/${widget.visit['id']}/reviews");
    if (!mounted) return;
    reviews = objects(items['items']);
    customEnabled = items['customMenu'] == true;
    tagOptions = List<String>.from(items['tagOptions'] ?? []);
    if (tags.difference(tagOptions.toSet()).isNotEmpty) {
      tags.retainAll(tagOptions);
      key = requestKey();
      message += ' 평가 태그 목록이 변경됐어요. 선택을 확인해 주세요.';
    }
    gpsStatus = items['gpsStatus'] as String?;
    status = items['verification'] as String? ?? status;
    if (pendingVerification != null &&
        (status != 'general' || gpsStatus == 'closed')) {
      pendingVerification = null;
      message = switch (status) {
        'verified' => '리뷰 저장 및 방문 인증 완료',
        'pending' => '리뷰 저장 완료 · 재방문 검토 대기',
        _ => '리뷰는 저장됐어요. 이 방문은 더 이상 인증할 수 없어요.',
      };
    }
    final catalog = await widget.api.get(
      "/stores/${widget.visit['storeId']}/menus",
    );
    menus = objects(catalog['menus']);
    if (menuId != null && !menus!.any((m) => m['id'] == menuId)) {
      menuId = null;
      key = requestKey();
    }
    final state = const {
      'closed': '폐업',
      'merged': '병합',
      'moved': '이전',
    }[catalog['state']];
    storeNote = state == null ? null : "${catalog['address']} · $state 전 방문 기록";
    reload = false;
  }

  Future<void> proposeMenu() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => StoreMenus(
          api: widget.api,
          store: {
            'id': widget.visit['storeId'],
            'name': widget.visit['storeName'],
          },
        ),
      ),
    );
    if (mounted) await run(load);
  }

  Future<void> selectPhoto() async {
    final chosen =
        await (widget.pickPhoto?.call() ??
            pickMealPhoto(limit: widget.api.photoPilot ? 512 : 1024));
    if (chosen == null) return;
    evidence = null;
    photo = chosen;
    photoId = photoIdKey();
    key = requestKey();
  }

  Future<void> takePhoto() async {
    Json ticket;
    try {
      ticket = await widget.api.post(
        "/visits/${widget.visit['id']}/capture-token",
        {},
        requestKey(),
      );
    } catch (_) {
      message = '인증을 시작할 수 없어요. 오늘 방문과 식당 위치 등록 여부를 확인해 주세요. 일반 사진은 선택할 수 있어요.';
      return;
    }
    if (!mounted) return;
    try {
      final shot =
          await (widget.capture?.call() ??
              captureMeal(limit: widget.api.photoPilot ? 512 : 1024));
      if (shot == null || !mounted) return;
      photo = shot.photo;
      photoId = photoIdKey();
      key = requestKey();
      final position = shot.position;
      evidence = position == null || position.containsKey('locationError')
          ? null
          : {...position, 'captureToken': ticket['token'], 'uploadId': photoId};
      if (evidence != null && (evidence!['accuracyM'] as num) > 50) {
        evidence = null;
        message = '위치 오차가 50m를 넘어 사진만 첨부했어요. 다시 촬영하거나 일반 리뷰로 저장해 주세요.';
      } else if (evidence == null) {
        message = switch (position?['locationError']) {
          1 => '위치 권한이 꺼져 있어 사진만 첨부했어요. ${kIsWeb ? '브라우저의 사이트 설정' : '휴대폰의 앱 권한 설정'}에서 위치를 허용하고 다시 촬영할 수 있어요.',
          3 => '위치 확인 시간이 지나 사진만 첨부했어요. 신호가 좋은 곳에서 다시 촬영해 주세요.',
          _ => '위치를 확인하지 못해 사진만 첨부했어요. 기기의 위치 설정을 확인해 주세요.',
        };
      }
    } catch (_) {
      message = '촬영할 수 없어요. 음식 사진을 직접 선택해 주세요.';
    }
  }

  Future<void> save() async {
    if (!menuChosen || stars == 0 || photo == null) {
      message = '대표 메뉴, 별점과 사진 한 장을 선택해 주세요.';
      return;
    }
    final data = {
      'visitId': widget.visit['id'],
      if (custom) 'menuName': customName.text.trim() else 'menuId': menuId,
      'foodUploadId': photoId,
      'stars': stars,
      'body': body.text.trim(),
      if (tags.isNotEmpty) 'tags': tagOptions.where(tags.contains).toList(),
      'visibility': 'private',
    };
    progress('사진 업로드 중…');
    await widget.api.putFoodPhoto(photoId, photo!);
    if (!mounted) return;
    progress('리뷰 저장 중…');
    final result = await widget.api.post('/reviews', data, key);
    if (!mounted) return;
    message = switch (result['xpStatus']) {
      'daily_limit' => '저장했어요. 오늘의 기본 XP 지급 한도에 도달했어요.',
      'already_awarded' => '저장했어요. 이 방문의 XP는 이미 받았어요.',
      _ => "리뷰 저장 완료 · +${result['xpGranted']} XP",
    };
    final bonus = result['missionXp'] as int? ?? 0;
    if (bonus > 0) message += ' · 미션 +$bonus XP';
    final proof = evidence;
    evidence = null;
    key = requestKey();
    body.clear();
    photo = null;
    menuId = null;
    customName.clear();
    typing = adding = false;
    stars = 0;
    tags.clear();
    if (proof != null) {
      pendingVerification = (proof: proof, key: requestKey());
      await verifySavedReview();
    }
    if (!mounted) return;
    await load();
  }

  Future<void> verifySavedReview() async {
    final retry = pendingVerification;
    if (retry == null) return;
    progress('방문 인증 중…');
    try {
      final result = await widget.api.verifyVisit(
        widget.visit['id'] as String,
        retry.proof,
        retry.key,
      );
      if (!mounted) return;
      status = result['verification'] as String;
      pendingVerification = null;
      message += switch (status) {
        'verified' => ' · 방문 인증 완료',
        'pending' => ' · 재방문 검토 대기',
        _ => ' · 인증 조건 미충족으로 일반 기록 유지',
      };
    } catch (error) {
      if (error is ApiFailure &&
          [400, 401, 403, 404, 409, 410, 422, 423].contains(error.status)) {
        pendingVerification = null;
        message += ' · 리뷰는 저장됐어요. 인증할 수 없어요. ${error.message}';
      } else {
        message += ' · 인증 결과를 확인하지 못했어요. 리뷰는 저장됐어요.';
      }
    }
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
      if (visibility == null &&
          pendingVerification?.proof['uploadId'] == review['foodUploadId']) {
        pendingVerification = null;
      }
      await load();
    });
  }

  Future<void> edit(Json review) async {
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          ReviewEditor(api: widget.api, review: review, options: tagOptions),
    );
    if (mounted && changed == true) await run(load);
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
            leading: Tooltip(
              message: isPrivate ? '비공개' : '공개',
              child: Icon(isPrivate ? Icons.lock_outline : Icons.public),
            ),
          ),
          if (review['tags'] case final List values when values.isNotEmpty)
            Text(values.join(' · ')),
          FoodPhoto(
            api: widget.api,
            id: id,
            menuName: review['menuName'] as String,
          ),
          if (review['menuPending'] == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Text(
                '직접 적은 메뉴라 나만 볼 수 있어요. 식당 메뉴로 승인되면 공개할 수 있어요.',
                style: const TextStyle(color: muted),
              ),
            ),
          Wrap(
            children: [
              if (review['menuPending'] != true)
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
              TextButton(
                onPressed: busy ? null : () => edit(review),
                child: const Text('리뷰 수정'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  bool hasDraft() =>
      tags.isNotEmpty ||
      menuId != null ||
      customName.text.trim().isNotEmpty ||
      stars != 0 ||
      photo != null ||
      body.text.trim().isNotEmpty;

  Future<void> goHome() async {
    if (busy) return;
    if (hasDraft()) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: const Text('홈으로 이동할까요?'),
          content: const Text('저장하지 않은 리뷰 내용과 첨부 사진이 사라져요.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('계속 작성'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('작성 취소 후 홈으로'),
            ),
          ],
        ),
      );
      if (!mounted || leave != true) return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: DetailNavigation(busy: busy, hasDraft: hasDraft),
    appBar: AppBar(
      actions: [
        if (widget.showHome)
          IconButton(
            tooltip: '홈으로',
            icon: const Icon(Icons.home_outlined),
            onPressed: busy ? null : goHome,
          ),
      ],
      title: Text("${widget.visit['storeName']} · 메뉴 리뷰"),
      bottom: status == 'verified' || status == 'pending'
          ? PreferredSize(
              preferredSize: const Size.fromHeight(36),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 6),
                color: mint,
                child: Text(
                  status == 'verified' ? '인증된 방문' : '재방문 검토 중',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: forest,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            )
          : null,
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: ListView(
          // Keeps the result text built while it is off the screen.
          scrollCacheExtent: const ScrollCacheExtent.pixels(1500),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(16),
          children: spaced([
            Text("방문 날짜 · ${dayLabel(widget.visit['recordedDate'] as String)}"),
            if (storeNote != null) Text(storeNote!),
            if (busy) const LinearProgressIndicator(),
            if (reload && !busy)
              TextButton(
                onPressed: () => run(load),
                child: const Text('다시 불러오기'),
              ),
            if (reviews.isNotEmpty) ...[
              SectionTitle(
                Icons.rate_review_outlined,
                '이 방문에 남긴 리뷰 ${reviews.length}개',
              ),
              for (final review in reviews)
                KeyedSubtree(key: ValueKey(review['id']), child: saved(review)),
              if (!formOpen && menus != null) ...[
                const SizedBox(height: 8),
                if (canWrite)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('다른 메뉴 리뷰 추가'),
                    onPressed: busy
                        ? null
                        : () => setState(() => adding = true),
                  ),
              ] else
                const Divider(height: 32),
            ],
            if (menus?.isEmpty == true && !customEnabled) ...[
              const Text('등록된 메뉴가 없어요. 식당 메뉴에서 제안한 뒤 승인되면 리뷰를 남길 수 있어요.'),
              const SizedBox(height: 10),
              if (storeNote == null)
                OutlinedButton(
                  onPressed: busy ? null : proposeMenu,
                  child: const Text('식당 메뉴 제안하기'),
                ),
            ],
            if (canWrite && formOpen) ...[
              if (widget.api.photoPilot) ...[
                const Text('사진은 긴 변을 최대 512px로 줄여 저장해요.'),
                const SizedBox(height: 8),
              ],
              if (menus!.isNotEmpty)
                if (VisitAccess.of(context, widget.api) case final member?)
                  PastMenus(
                    access: member,
                    visit: widget.visit,
                    menus: menus!,
                    onPick: busy
                        ? null
                        : (id) => setState(() {
                            menuId = id;
                            key = requestKey();
                          }),
                  ),
              Checklist({
                '메뉴': menuChosen,
                '별점': stars > 0,
                '사진': photo != null,
              }),
              Text(
                '대표 메뉴 한 가지',
                style: Theme.of(context).textTheme.titleMedium,
              ),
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
                              typing = false;
                              key = requestKey();
                            }),
                    ),
                  if (menus!.isNotEmpty && storeNote == null)
                    ActionChip(
                      avatar: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('찾는 메뉴가 없어요'),
                      onPressed: busy
                          ? null
                          : customEnabled
                          ? () => setState(() {
                              typing = true;
                              menuId = null;
                              key = requestKey();
                            })
                          : proposeMenu,
                    ),
                ],
              ),
              if (custom) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: customName,
                  enabled: !busy,
                  maxLength: 120,
                  buildCounter: lateCounter,
                  onChanged: (_) => setState(() => key = requestKey()),
                  decoration: const InputDecoration(
                    labelText: '먹은 메뉴 이름',
                    hintText: '예) 고기국수',
                  ),
                ),
                const SizedBox(height: 6),
                const Text('나만 보는 리뷰로 바로 저장돼요. 공개하려면 식당 메뉴에 제안해 승인받아 주세요.'),
                if (storeNote == null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: busy ? null : proposeMenu,
                      child: const Text('식당 메뉴 제안하기'),
                    ),
                  ),
              ],
              const SizedBox(height: 8),
              Text(
                stars == 0
                    ? '별점을 눌러 주세요'
                    : '$stars점 · ${starWords[stars]}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Wrap(
                children: [
                  for (var n = 1; n <= 5; n++)
                    IconButton(
                      tooltip: '$n점',
                      color: n <= stars ? const Color(0xffaf6500) : muted,
                      iconSize: 28,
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
              const SizedBox(height: 8),
              if (tagOptions.isNotEmpty)
                ReviewTags(
                  options: tagOptions,
                  selected: tags,
                  onChange: busy
                      ? null
                      : (tag) => setState(() {
                          if (!tags.add(tag)) tags.remove(tag);
                          key = requestKey();
                        }),
                ),
              if (photo != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: PhotoPreview(photo!.bytes, '음식 사진'),
                ),
                Text(
                  '첨부 완료 · ${(photo!.bytes.length / 1024).ceil()} KB · 저장 전',
                  textAlign: TextAlign.center,
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          photo = null;
                          evidence = null;
                          message = '';
                          key = requestKey();
                        }),
                  child: const Text('첨부 취소'),
                ),
              ],
              OutlinedButton.icon(
                icon: const Icon(Icons.add_photo_alternate_outlined),
                onPressed: busy ? null : () => run(selectPhoto),
                label: Text(photo == null ? '음식 사진 1장 선택' : '사진 교체'),
              ),
              if (photo == null)
                const Text(
                  'JPEG · PNG · WebP / 최대 10 MB',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              const SizedBox(height: 12),
              if (gpsStatus == 'no_location')
                const Text('식당 위치가 등록되면 방문 인증을 할 수 있어요. 지금은 일반 리뷰로 저장할 수 있어요.'),
              if (gpsStatus == 'not_today')
                const Text('방문일과 등록일이 모두 오늘이어야 인증할 수 있어요. 일반 리뷰는 저장할 수 있어요.'),
              if (pendingVerification == null &&
                  (gpsStatus == 'ready' ||
                      (gpsStatus == null &&
                          !widget.api.photoPilot &&
                          widget.visit['recordedDate'] ==
                              koreanDate(DateTime.now()))) &&
                  storeNote == null &&
                  status == 'general') ...[
                OutlinedButton.icon(
                  icon: const Icon(Icons.photo_camera_outlined),
                  onPressed: busy ? null : () => run(takePhoto),
                  label: const Text('위치 사용에 동의하고 촬영'),
                ),
                const Text(
                  '선택 사항 · 식당에서 찍으면 방문을 인증할 수 있어요.',
                  textAlign: TextAlign.center,
                ),
                const FoldedNote([
                  '식당에서 100m 이내, 위치 오차 50m 이내일 때 인증돼요.',
                  '촬영을 시작한 뒤 5분 안에 저장해 주세요.',
                  '위치는 저장할 때 거리 판정에만 한 번 사용해요. 권한을 거부해도 사진으로 기록할 수 있어요.',
                ]),
                if (evidence != null)
                  const Text('위치 확인 완료 · 리뷰를 저장하면 인증 결과를 알려드려요.'),
                const SizedBox(height: 4),
              ],
              if (evidence != null)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() => evidence = null),
                  child: const Text('위치 빼고 사진만 사용'),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: body,
                minLines: 1,
                maxLines: 4,
                enabled: !busy,
                maxLength: 1000,
                buildCounter: lateCounter,
                onChanged: (_) => key = requestKey(),
                decoration: const InputDecoration(labelText: '한줄평 (선택)'),
              ),
              const SizedBox(height: 10),
              Text(
                custom
                    ? '나만 볼 수 있게 저장해요.'
                    : '나만 볼 수 있게 저장해요. 저장 후 공개로 바꿀 수 있어요.',
                style: const TextStyle(color: muted),
              ),
              const SizedBox(height: 8),
              if (phase.isNotEmpty)
                Semantics(liveRegion: true, child: Text(phase)),
              FilledButton(
                onPressed: busy || pendingVerification != null
                    ? null
                    : () => run(save),
                child: const Text('비공개 리뷰 저장'),
              ),
            ],
            if (message.isNotEmpty)
              Semantics(
                key: notice,
                liveRegion: true,
                child: Text(message),
              ),
            if (pendingVerification != null && !busy) ...[
              const Text(
                '저장한 리뷰의 인증만 다시 시도할 수 있어요. 화면을 나가거나 재시도를 취소하면 임시 위치 정보가 사라져요.',
              ),
              OutlinedButton(
                onPressed: () => run(() async {
                  await verifySavedReview();
                  if (mounted) await load();
                }),
                child: const Text('방문 인증만 다시 시도'),
              ),
              TextButton(
                onPressed: () => setState(() {
                  pendingVerification = null;
                  message = '인증 재시도를 취소했어요. 저장한 리뷰는 유지돼요.';
                }),
                child: const Text('인증 재시도 취소'),
              ),
            ],
          ], 8),
        ),
      ),
    ),
  );
}
