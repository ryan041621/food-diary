import 'date_label.dart';

import 'dart:typed_data';

import 'diary_navigation.dart';
import 'photo_preview.dart';
import 'won.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'meal_photo.dart';
import 'page_layout.dart';
import 'menu_ocr.dart';
import 'menu_ocr_stub.dart' if (dart.library.js_interop) 'menu_ocr_web.dart';

class StoreMenus extends StatefulWidget {
  const StoreMenus({
    super.key,
    required this.api,
    required this.store,
    this.pickPhoto,
    this.readMenu,
  });
  final Future<MealPhoto?> Function()? pickPhoto;

  /// 테스트용. 기본값은 브라우저의 메뉴판 글자 인식(지원하지 않으면 버튼을 숨긴다).
  final MenuReader? readMenu;
  final DiaryApi api;
  final Json store;

  @override
  State<StoreMenus> createState() => _StoreMenusState();
}

class _StoreMenusState extends State<StoreMenus> {
  final name = TextEditingController();
  final price = TextEditingController();
  final boards = <String, MealPhoto>{};
  // 글자 인식용 원본. 업로드용 사진은 512–1024px로 줄어 작은 글씨가 뭉개지므로 따로 둔다.
  final sources = <String, Uint8List>{};
  final readBoards = <String>{};
  final recognized = <MenuLine>[];
  final used = <MenuLine>{};
  late final MenuReader? reader = widget.readMenu ?? menuReader;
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
      final limit = widget.api.photoPilot ? 512 : 1024;
      MealPhoto? photo;
      Uint8List? source;
      if (widget.pickPhoto case final pick?) {
        photo = await pick();
        source = photo?.bytes;
      } else {
        source = await pickImageFile();
        if (source != null)
          photo = await prepareMealPhoto(source, limit: limit);
      }
      if (!mounted || photo == null) return;
      final key = photoIdKey();
      boards[key] = photo;
      if (reader != null && source != null) sources[key] = source;
      proposalKey = requestKey();
    } catch (e) {
      message = e is ApiFailure ? e.message : '사진을 읽을 수 없어요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> readText() async {
    final read = reader;
    final pending = [
      for (final key in boards.keys)
        if (!readBoards.contains(key) && sources.containsKey(key)) key,
    ];
    if (read == null || pending.isEmpty || busy) return;
    setState(() {
      busy = true;
      message = '메뉴판 글자를 읽고 있어요. 처음 한 번은 인식 도구(약 33MB)를 내려받아요.';
    });
    var found = 0;
    try {
      for (final key in pending) {
        final lines = await read(sources[key]!);
        if (!mounted) return;
        readBoards.add(key);
        for (final line in lines) {
          if (recognized.any(
            (old) => old.name == line.name && old.priceKrw == line.priceKrw,
          )) {
            continue;
          }
          recognized.add(line);
          found++;
        }
      }
      message = found == 0
          ? '메뉴와 가격을 찾지 못했어요. 메뉴판이 화면을 꽉 채우게 다시 찍거나 직접 입력해 주세요.'
          : '메뉴 $found개를 읽었어요. 틀릴 수 있으니 확인한 뒤 제안해 주세요.';
    } catch (_) {
      if (mounted) message = '글자를 읽지 못했어요. 연결을 확인하거나 직접 입력해 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  final nameField = GlobalKey();

  void useLine(MenuLine line, bool withPrice) {
    // Bring the filled boxes back into view so the member can check them.
    if (nameField.currentContext case final box?)
      Scrollable.ensureVisible(box, alignment: .1);
    setState(() {
      name.text = line.name;
      price.text = withPrice && line.priceKrw != null ? '${line.priceKrw}' : '';
      used.add(line);
      proposalKey = requestKey();
      message = '입력칸에 넣었어요. 메뉴 이름과 가격이 메뉴판과 같은지 확인해 주세요.';
    });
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
        sources.clear();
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
    body: PageWidth(
      // A form: every box must stay built while the page is scrolled.
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: spaced([
            if (busy) const LinearProgressIndicator(),
            if (message.isNotEmpty && catalog == null) Text(message),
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
                if (menu['prices'] case final List prices
                    when prices.isNotEmpty)
                  ExpansionTile(
                    title: menuTitle(menu),
                    subtitle: Text("최근 승인 가격 · ${won(prices.first['krw'])}"),
                    children: [
                      for (final entry in objects(prices))
                        ListTile(
                          title: Text("${won(entry['krw'])}"),
                          subtitle: Text(
                            dayLabel(
                              koreanDate(
                                DateTime.parse(entry['approvedAt'] as String),
                              ),
                            ),
                          ),
                        ),
                    ],
                  )
                else
                  ListTile(title: menuTitle(menu)),
              if (data['toVerify'] case final List pending
                  when pending.isNotEmpty)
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
                key: nameField,
                controller: name,
                maxLength: 120,
                buildCounter: lateCounter,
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
                                      final old = Map.of(boards)
                                        ..remove(board.key);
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
                                    sources.remove(board.key);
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
                if (reader != null &&
                    sources.keys.any((k) => !readBoards.contains(k)))
                  OutlinedButton.icon(
                    onPressed: busy ? null : readText,
                    icon: const Icon(Icons.document_scanner_outlined),
                    label: const Text('메뉴판 글자 읽기'),
                  ),
              ],
              // Near the buttons, so it is seen where the member just tapped.
              if (message.isNotEmpty)
                Semantics(liveRegion: true, child: Text(message)),
              if (recognized.isNotEmpty) ...[
                const Text('메뉴판에서 읽은 메뉴 · 눌러서 입력칸에 넣고 확인해 주세요'),
                for (final line in recognized)
                  ListTile(
                    dense: true,
                    enabled: !busy,
                    leading: Icon(
                      used.contains(line)
                          ? Icons.check_circle
                          : Icons.add_circle_outline,
                    ),
                    title: Text(line.name),
                    subtitle: line.priceKrw == null
                        ? null
                        : Text(won(line.priceKrw!)),
                    onTap: () =>
                        useLine(line, data['priceProposalsEnabled'] == true),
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
          ]),
        ),
      ),
    ),
  );
}
