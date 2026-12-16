import 'diary_navigation.dart';
import 'photo_preview.dart';
import 'won.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'meal_photo.dart';

class StoreMenus extends StatefulWidget {
  const StoreMenus({
    super.key,
    required this.api,
    required this.store,
    this.pickPhoto,
  });
  final Future<MealPhoto?> Function()? pickPhoto;
  final DiaryApi api;
  final Json store;

  @override
  State<StoreMenus> createState() => _StoreMenusState();
}

class _StoreMenusState extends State<StoreMenus> {
  final name = TextEditingController();
  final price = TextEditingController();
  final boards = <String, MealPhoto>{};
  String proposalKey = requestKey();
  Json? catalog;
  bool busy = false;
  String message = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    name.dispose();
    price.dispose();
    super.dispose();
  }

  Future<void> attach() async {
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final photo =
          await (widget.pickPhoto?.call() ??
              pickMealPhoto(limit: widget.api.photoPilot ? 512 : 1024));
      if (!mounted || photo == null) return;
      boards[photoIdKey()] = photo;
      proposalKey = requestKey();
    } catch (e) {
      message = e is ApiFailure ? e.message : '사진을 읽을 수 없어요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load({bool submit = false, Json? vote}) async {
    if (busy) return;
    final input = name.text.trim();
    if (submit && input.isEmpty) {
      setState(() => message = '메뉴 이름을 입력해 주세요.');
      return;
    }
    final priceText = price.text.trim();
    final krw = int.tryParse(priceText);
    if (submit &&
        priceText.isNotEmpty &&
        (krw == null || krw < 0 || krw > 2147483647)) {
      setState(() => message = '가격을 0원 이상의 정수로 입력해 주세요.');
      return;
    }
    setState(() {
      busy = true;
      message = '';
    });
    final path = "/stores/${widget.store['id']}/menus";
    try {
      final withBoards = submit && boards.isNotEmpty;
      if (withBoards) {
        for (final board in boards.entries) {
          await widget.api.putBoard(board.key, board.value);
          if (!mounted) return;
        }
        await widget.api.post('/menu-submissions', {
          'storeId': widget.store['id'],
          'candidate': {'name': input, 'priceKrw': krw},
          'menuBoardUploadIds': boards.keys.toList(),
        }, proposalKey);
        if (!mounted) return;
        boards.clear();
        name.clear();
        price.clear();
        proposalKey = requestKey();
        message = '메뉴판과 제안을 접수했어요.';
      }
      final result = vote != null
          ? await widget.api.post('$path/votes', vote, requestKey())
          : submit && !withBoards
          ? await widget.api.post(path, {
              'name': input,
              if (krw != null) 'priceKrw': krw,
            }, proposalKey)
          : await widget.api.get(path);
      if (!mounted) return;
      catalog = result;
      if (vote != null) message = '확인 의견을 저장했어요.';
      if (submit && !withBoards) {
        name.clear();
        price.clear();
        proposalKey = requestKey();
      }
    } on ApiFailure catch (error) {
      if (mounted) message += error.message;
    } catch (_) {
      if (mounted) message += '연결을 확인하고 다시 시도해 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget menuTitle(Json menu) => Wrap(
    spacing: 10,
    children: [
      Text(menu['name'] as String),
      if (menu['average'] case final num rating)
        Text('메뉴 평균 ★ ${rating.toStringAsFixed(1)}'),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: DetailNavigation(
      busy: busy,
      hasDraft: () =>
          name.text.isNotEmpty || price.text.isNotEmpty || boards.isNotEmpty,
    ),
    appBar: AppBar(title: Text("${widget.store['name']} 메뉴")),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        if (busy) const LinearProgressIndicator(),
        if (message.isNotEmpty) Text(message),
        if (catalog == null && !busy)
          OutlinedButton(onPressed: load, child: const Text('다시 불러오기')),
        if (catalog case final data?) ...[
          if (data['address'] case final String address) Text(address),
          if (data['storeAverage'] case final num rating)
            Text(
              '식당 평균 ★ ${rating.toStringAsFixed(1)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          const Text('등록된 메뉴'),
          if (objects(data['menus']).isEmpty) const Text('아직 등록된 메뉴가 없어요.'),
          for (final menu in objects(data['menus']))
            if (menu['prices'] case final List prices when prices.isNotEmpty)
              ExpansionTile(
                title: menuTitle(menu),
                subtitle: Text("최근 승인 가격 · ${won(prices.first['krw'])}"),
                children: [
                  for (final entry in objects(prices))
                    ListTile(
                      title: Text("${won(entry['krw'])}"),
                      subtitle: Text(
                        koreanDate(
                          DateTime.parse(entry['approvedAt'] as String),
                        ),
                      ),
                    ),
                ],
              )
            else
              ListTile(title: menuTitle(menu)),
          if (data['toVerify'] case final List pending when pending.isNotEmpty)
            ExpansionTile(
              title: const Text('다른 회원의 메뉴 제안 확인'),
              children: [
                for (final item in objects(pending))
                  ListTile(
                    title: Text(
                      [
                        item['name'],
                        if (item['priceKrw'] != null)
                          "${won(item['priceKrw'])}",
                      ].join(' · '),
                    ),
                    subtitle: Wrap(
                      children: [
                        for (final agrees in [true, false])
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => load(
                                    vote: {
                                      'candidateId': item['id'],
                                      'agrees': agrees,
                                    },
                                  ),
                            child: Text(agrees ? '맞아요' : '달라요'),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          const Divider(),
          TextField(
            controller: name,
            maxLength: 120,
            enabled: !busy,
            onChanged: (_) => proposalKey = requestKey(),
            decoration: const InputDecoration(labelText: '제안할 메뉴 이름'),
          ),
          if (data['priceProposalsEnabled'] == true)
            TextField(
              controller: price,
              enabled: !busy,
              keyboardType: TextInputType.number,
              onChanged: (_) => proposalKey = requestKey(),
              decoration: const InputDecoration(labelText: '메뉴 가격 (원, 선택)'),
            ),
          if (widget.api.reviewsEnabled) ...[
            const Text('메뉴판은 선택 사항이에요. 검토 담당자가 확인할 수 있으니 개인정보는 가려 주세요.'),
            Wrap(
              spacing: 6,
              children: [
                for (final board in boards.entries)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PhotoPreview(
                        board.value.bytes,
                        '메뉴판 ${boards.keys.toList().indexOf(board.key) + 1}',
                        width: 96,
                        height: 96,
                      ),
                      if (board.key != boards.keys.first)
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  final old = Map.of(boards)..remove(board.key);
                                  boards
                                    ..clear()
                                    ..[board.key] = board.value
                                    ..addAll(old);
                                  proposalKey = requestKey();
                                }),
                          child: const Text('맨 앞으로'),
                        ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                boards.remove(board.key);
                                proposalKey = requestKey();
                              }),
                        child: const Text('빼기'),
                      ),
                    ],
                  ),
              ],
            ),
            OutlinedButton(
              onPressed: busy || boards.length >= 6 ? null : attach,
              child: Text('메뉴판 사진 추가 (${boards.length}/6)'),
            ),
          ],
          FilledButton(
            onPressed: busy ? null : () => load(submit: true),
            child: const Text('메뉴 제안'),
          ),
          if (objects(data['submitted']).isNotEmpty)
            const Text('내가 제안한 메뉴 · 검토 대기'),
          for (final menu in objects(data['submitted']))
            ListTile(
              title: menuTitle(menu),
              subtitle: menu['priceKrw'] == null
                  ? null
                  : Text("${won(menu['priceKrw'])}"),
            ),
          if (data['reviewed'] case final List reviewed
              when reviewed.isNotEmpty) ...[
            const Text('내 메뉴 제안 검토 결과'),
            for (final menu in objects(reviewed))
              ListTile(
                title: menuTitle(menu),
                subtitle: Text(menu['approved'] == true ? '승인됨' : '반려됨'),
              ),
          ],
        ],
      ],
    ),
  );
}
