import 'diary_style.dart';
import 'social_stub.dart' if (dart.library.js_interop) 'social_browser.dart';
import 'meal_photo.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'diary_api.dart';
import 'favorite_memory.dart' if (dart.library.js_interop) 'favorite_web.dart';
import 'hosted_visits.dart';

const _fixtureToken = String.fromEnvironment('FOOD_DIARY_FIXTURE_TOKEN');

Future<void> main() async {
  if (!kIsWeb) {
    WidgetsFlutterBinding.ensureInitialized();
    await loadSaved();
  }
  const configured = String.fromEnvironment('FOOD_DIARY_API_ORIGIN');
  final origin = Uri.parse(
    configured.isNotEmpty
        ? configured
        : kIsWeb
        ? Uri.base.origin
        : 'http://localhost:3000',
  );
  if (_fixtureToken.isEmpty) {
    startHostedSession(origin);
  } else {
    runApp(FoodDiaryApp(api: DiaryApi(origin, http.Client())));
  }
}

// A remote sign-out must drop even nested routes and unsaved dialogs. A new
// navigator and API client keep late responses out of the next session.
void startHostedSession(Uri origin, {bool restore = true}) {
  final api = DiaryApi(origin, http.Client(), persist: true);
  runApp(MaterialApp(
        locale: const Locale('ko'),
        supportedLocales: const [Locale('ko')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
    key: ObjectKey(api),
    title: '푸드 다이어리',
    debugShowCheckedModeBanner: false,
    theme: diaryTheme(),
    home: HostedVisits(
      api: api,
      social: browserLogin(),
      restore: restore,
      onRemoteLogout: () {
        api.client.close();
        // Another account may be stored on this device. Do not switch to it.
        startHostedSession(origin, restore: false);
      },
    ),
  ));
}

String errorMessage(Object error) =>
    error is ApiFailure ? error.message : '연결을 확인하고 다시 시도해 주세요.';

class FoodDiaryApp extends StatelessWidget {
  const FoodDiaryApp({
    super.key,
    required this.api,
    this.pickPhoto = pickMealPhoto,
  });
  final DiaryApi api;
  final Future<MealPhoto?> Function() pickPhoto;

  @override
  Widget build(BuildContext context) => MaterialApp(
        locale: const Locale('ko'),
        supportedLocales: const [Locale('ko')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
    title: '푸드 다이어리',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF32624E)),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    ),
    home: DiaryHome(api: api, pickPhoto: pickPhoto),
  );
}

class DiaryHome extends StatefulWidget {
  const DiaryHome({super.key, required this.api, required this.pickPhoto});
  final DiaryApi api;
  final Future<MealPhoto?> Function() pickPhoto;

  @override
  State<DiaryHome> createState() => _DiaryHomeState();
}

class _DiaryHomeState extends State<DiaryHome> {
  Json? _progress;
  Json? _catalog;
  bool _signedIn = false;
  bool _busy = false;
  String? _error;
  String? _nickname;

  Future<void> _load({bool signIn = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (signIn) {
        final profile = await widget.api.signIn(_fixtureToken);
        _nickname = profile['nickname'] as String;
      }
      final results = await Future.wait([
        widget.api.get('/me/progress'),
        widget.api.get('/search?q='),
      ]);
      if (!mounted) return;
      setState(() {
        _signedIn = true;
        _progress = results[0];
        _catalog = results[1];
      });
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _record() async {
    final saved = await Navigator.of(context).push<SaveResult>(
      MaterialPageRoute(
        builder: (_) => MealForm(
          api: widget.api,
          catalog: _catalog!,
          pickPhoto: widget.pickPhoto,
        ),
      ),
    );
    if (!mounted || saved == null) return;
    await _openDiary(saved: saved);
  }

  Future<void> _openDiary({SaveResult? saved}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DiaryPage(
          api: widget.api,
          catalog: _catalog!,
          pickPhoto: widget.pickPhoto,
          saved: saved,
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('푸드 다이어리')),
    body: PageBody(
      children: [
        if (!_signedIn && _fixtureToken.isNotEmpty)
          FilledButton(
            onPressed: _busy ? null : () => _load(signIn: true),
            child: const Text('테스트 계정으로 시작'),
          ),
        if (!_signedIn && _fixtureToken.isEmpty)
          const StatusText('로그인 연동을 준비 중입니다.'),
        if (_signedIn) ...[
          Text(_nickname!, style: Theme.of(context).textTheme.headlineMedium),
          Card(
            child: ListTile(
              title: Text('레벨 ${_progress!['level']} · ${_progress!['xp']} XP'),
              subtitle: Text('오늘 방문 XP ${_progress!['todaySlotsUsed']}/5'),
            ),
          ),
          FilledButton(
            onPressed: _busy ? null : _record,
            child: const Text('한 끼 기록'),
          ),
          OutlinedButton(
            onPressed: _busy ? null : _openDiary,
            child: const Text('나만의 다이어리'),
          ),
        ],
        if (_busy) const LinearProgressIndicator(),
        if (_error case final error?) ...[
          StatusText(error),
          if (_signedIn)
            TextButton(
              onPressed: _busy ? null : _load,
              child: const Text('다시 시도'),
            ),
        ],
      ],
    ),
  );
}

class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            for (final child in children)
              Padding(padding: const EdgeInsets.only(bottom: 12), child: child),
          ],
        ),
      ),
    ),
  );
}

class StatusText extends StatelessWidget {
  const StatusText(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) =>
      Semantics(liveRegion: true, child: Text(message));
}

class SaveResult {
  const SaveResult(this.recordedDate, this.review);
  final String recordedDate;
  final Json review;

  String get message => switch (review['xpStatus']) {
    'awarded' => '기록을 저장했습니다. +${review['grantedXp']} XP',
    'already_awarded' => '기록을 저장했습니다. 이 방문의 XP는 이미 받았습니다.',
    'daily_limit' => '기록을 저장했습니다. 오늘 방문 XP 5회 한도에 도달했습니다.',
    _ => '기록을 저장했습니다.',
  };
}

class MealForm extends StatefulWidget {
  const MealForm({
    super.key,
    required this.api,
    required this.catalog,
    required this.pickPhoto,
    this.visit,
  });
  final DiaryApi api;
  final Json catalog;
  final Future<MealPhoto?> Function() pickPhoto;
  final Json? visit;

  @override
  State<MealForm> createState() => _MealFormState();
}

class _MealFormState extends State<MealForm> {
  final _amount = TextEditingController();
  String? _storeId;
  String? _menuId;
  late String _recordedDate;
  MealPhoto? _photo;
  int _stars = 0;
  bool _busy = false;
  bool _replacePhoto = false;
  String? _error;
  SaveMeal? _job;
  bool get _editing => !_busy && _job == null;

  @override
  void initState() {
    super.initState();
    final visit = widget.visit;
    _storeId = visit?['storeId'] as String?;
    _recordedDate =
        visit?['recordedDate'] as String? ?? koreanDate(DateTime.now());
    _amount.text = visit?['paidKrw']?.toString() ?? '';
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final photo = await widget.pickPhoto();
      if (!mounted || photo == null) return;
      setState(() {
        _photo = photo;
        _job?.replaceUnsubmittedPhoto(photo);
        _replacePhoto = false;
      });
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseDate() async {
    final today = DateTime.parse(koreanDate(DateTime.now()));
    final selected = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_recordedDate),
      firstDate: DateTime(1900),
      lastDate: today,
    );
    if (mounted && selected != null) {
      setState(
        () => _recordedDate = selected.toIso8601String().substring(0, 10),
      );
    }
  }

  Future<void> _save() async {
    if (_job == null) {
      final amount = _amount.text.isEmpty ? null : int.tryParse(_amount.text);
      final store = _storeId;
      final menu = _menuId;
      final photo = _photo;
      final error = switch ((store, menu, photo, _stars)) {
        (null, _, _, _) => '음식점을 선택해 주세요.',
        (_, null, _, _) => '대표 메뉴를 선택해 주세요.',
        (_, _, null, _) => '음식 사진 한 장을 선택해 주세요.',
        (_, _, _, 0) => '별점을 선택해 주세요.',
        _
            when _amount.text.isNotEmpty &&
                (amount == null || amount > 2147483647) =>
          '결제 금액을 확인해 주세요.',
        _ => null,
      };
      if (error != null) {
        setState(() => _error = error);
        return;
      }
      _job = SaveMeal(
        storeId: store!,
        menuId: menu!,
        recordedDate: _recordedDate,
        paidKrw: amount,
        stars: _stars,
        photo: photo!,
        visitId: widget.visit?['id'] as String?,
      );
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _job!.submit(widget.api);
      if (mounted) Navigator.of(context).pop(SaveResult(_recordedDate, result));
    } catch (error) {
      if (mounted)
        setState(() {
          _error = errorMessage(error);
          _replacePhoto =
              error is ApiFailure &&
              (error.status == 422 && error.code == 'VALIDATION_ERROR' ||
                  {'PHOTO_DUPLICATE', 'UPLOAD_NOT_READY'}.contains(error.code));
        });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.visit != null;
    final stores = objects(widget.catalog['stores']);
    final menus = objects(widget.catalog['menus'])
        .where((menu) => menu['storeId'] == _storeId);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(existing ? '같은 방문에 기록 추가' : '한 끼 기록')),
        body: PageBody(
          children: [
            DropdownButtonFormField<String>(
              initialValue: _storeId,
              items: [
                for (final store in stores)
                  DropdownMenuItem(
                    value: store['id'] as String,
                    child: Text(store['name'] as String),
                  ),
              ],
              decoration: const InputDecoration(labelText: '음식점'),
              onChanged: _editing && !existing
                  ? (value) => setState(() {
                      _storeId = value;
                      _menuId = null;
                    })
                  : null,
            ),
            DropdownButtonFormField<String>(
              key: ValueKey(_storeId),
              initialValue: _menuId,
              items: [
                for (final menu in menus)
                  DropdownMenuItem(
                    value: menu['id'] as String,
                    child: Text(menu['name'] as String),
                  ),
              ],
              decoration: const InputDecoration(labelText: '대표 메뉴'),
              onChanged: _editing
                  ? (value) => setState(() => _menuId = value)
                  : null,
            ),
            OutlinedButton.icon(
              onPressed: _editing && !existing ? _chooseDate : null,
              icon: const Icon(Icons.calendar_today),
              label: Text('기록일 $_recordedDate'),
            ),
            OutlinedButton.icon(
              onPressed: _editing || (!_busy && _replacePhoto) ? _pick : null,
              icon: const Icon(Icons.add_a_photo_outlined),
              label: Text(_photo == null ? '음식 사진 1장 선택' : '음식 사진 교체'),
            ),
            if (_photo case final photo?)
              Column(
                children: [
                  Image.memory(
                    photo.bytes,
                    height: 150,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Text('사진 미리보기를 열 수 없습니다.'),
                  ),
                  Text(
                    photo.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            Wrap(
              spacing: 4,
              children: [
                for (var star = 1; star <= 5; star++)
                  Semantics(
                    selected: _stars == star,
                    child: IconButton(
                      tooltip: '별점 ${star}점',
                      onPressed: _editing
                          ? () => setState(() => _stars = star)
                          : null,
                      icon: Icon(
                        star <= _stars ? Icons.star : Icons.star_border,
                      ),
                    ),
                  ),
              ],
            ),
            TextField(
              controller: _amount,
              enabled: _editing && !existing,
              decoration: const InputDecoration(labelText: '방문 결제 금액 (원, 선택)'),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            ),
            const ListTile(
              leading: Icon(Icons.lock_outline),
              title: Text('나만 보기'),
            ),
            if (_error case final error?) StatusText(error),
            if (_busy) const LinearProgressIndicator(),
            FilledButton(
              onPressed: _busy || _replacePhoto ? null : _save,
              child: Text(_job == null ? '기록 저장' : '다시 시도'),
            ),
          ],
        ),
      ),
    );
  }
}

class DiaryPage extends StatefulWidget {
  const DiaryPage({
    super.key,
    required this.api,
    required this.catalog,
    required this.pickPhoto,
    this.saved,
  });
  final DiaryApi api;
  final Json catalog;
  final Future<MealPhoto?> Function() pickPhoto;
  final SaveResult? saved;

  @override
  State<DiaryPage> createState() => _DiaryPageState();
}

class _DiaryPageState extends State<DiaryPage> {
  late String _month;
  late Future<Json> _diary;
  SaveResult? _saved;

  @override
  void initState() {
    super.initState();
    _saved = widget.saved;
    _month = (_saved?.recordedDate ?? koreanDate(DateTime.now())).substring(
      0,
      7,
    );
    _load();
  }

  void _load() => _diary = widget.api.get('/me/diary?month=$_month');

  void _shiftMonth(int offset) {
    final first = DateTime.parse('$_month-01');
    setState(() {
      _month = DateTime(
        first.year,
        first.month + offset,
      ).toIso8601String().substring(0, 7);
      _load();
    });
  }

  Future<void> _add(Json visit) async {
    final saved = await Navigator.of(context).push<SaveResult>(
      MaterialPageRoute(
        builder: (_) => MealForm(
          api: widget.api,
          catalog: widget.catalog,
          pickPhoto: widget.pickPhoto,
          visit: visit,
        ),
      ),
    );
    if (mounted && saved != null)
      setState(() {
        _saved = saved;
        _load();
      });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('나만의 다이어리')),
    body: FutureBuilder<Json>(
      future: _diary,
      builder: (context, snapshot) {
        final data = snapshot.connectionState == ConnectionState.done
            ? snapshot.data
            : null;
        final stores = {
          for (final row in objects(widget.catalog['stores']))
            row['id']: row['name'],
        };
        final menus = {
          for (final row in objects(widget.catalog['menus']))
            row['id']: row['name'],
        };
        return PageBody(
          children: [
            if (_saved case final saved?) StatusText(saved.message),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  tooltip: '이전 달',
                  onPressed: () => _shiftMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text(_month, style: Theme.of(context).textTheme.titleLarge),
                IconButton(
                  tooltip: '다음 달',
                  onPressed: () => _shiftMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            if (snapshot.connectionState != ConnectionState.done)
              const LinearProgressIndicator(),
            if (snapshot.hasError) ...[
              StatusText(errorMessage(snapshot.error!)),
              OutlinedButton(
                onPressed: () => setState(_load),
                child: const Text('다시 불러오기'),
              ),
            ],
            if (data != null) ...[
              Text(
                data['totalPaidKrw'] == null
                    ? '이번 달 결제 미기록'
                    : '이번 달 결제 ${data['totalPaidKrw']}원',
              ),
              if (objects(data['visits']).isEmpty)
                const Text('이번 달 음식 기록이 없습니다.'),
              for (final entry in objects(data['visits']))
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${entry['visit']['recordedDate']} · ${stores[entry['visit']['storeId']] ?? '음식점'}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (entry['visit']['paidKrw'] != null)
                          Text('방문 결제 ${entry['visit']['paidKrw']}원'),
                        for (final review in objects(entry['reviews'])) ...[
                          const Divider(),
                          Text(
                            '${menus[review['menuId']] ?? '메뉴'} · 별점 ${review['stars']}/5',
                          ),
                          DiaryPhoto(
                            key: ValueKey(review['id']),
                            api: widget.api,
                            url: review['photoUrl'] as String,
                          ),
                        ],
                        TextButton(
                          onPressed: () => _add(entry['visit'] as Json),
                          child: const Text('같은 방문에 기록 추가'),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        );
      },
    ),
  );
}

class DiaryPhoto extends StatefulWidget {
  const DiaryPhoto({super.key, required this.api, required this.url});
  final DiaryApi api;
  final String url;

  @override
  State<DiaryPhoto> createState() => _DiaryPhotoState();
}

class _DiaryPhotoState extends State<DiaryPhoto> {
  late final Future<Uint8List> _bytes = widget.api.photo(widget.url);

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Text('사진을 불러올 수 없습니다.');
      if (snapshot.data case final bytes?) {
        return Image.memory(
          bytes,
          height: 120,
          fit: BoxFit.contain,
          semanticLabel: '음식 사진',
        );
      }
      return const SizedBox(height: 120);
    },
  );
}
