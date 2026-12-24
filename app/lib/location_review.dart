import 'page_layout.dart';
import 'address_region.dart';
import 'diary_navigation.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'store_position.dart';
import 'store_map_picker.dart';
import 'store_position_stub.dart'
    if (dart.library.js_interop) 'store_position_web.dart';

class StoreLocation extends StatefulWidget {
  const StoreLocation({
    super.key,
    required this.api,
    required this.store,
    this.locate = locateStore,
    this.mapBuilder,
  });
  final PickerMap? mapBuilder;
  final Future<StorePosition?> Function() locate;
  final DiaryApi api;
  final Json store;
  @override
  State<StoreLocation> createState() => _StoreLocationState();
}

class _StoreLocationState extends State<StoreLocation> {
  static const labels = {
    'province': '시도',
    'district': '시군구',
    'town': '읍면동',
    'latitude': '위도',
    'longitude': '경도',
    'reason': '위치 확인 근거',
  };
  final fields = {for (final key in labels.keys) key: TextEditingController()};
  String get path => "/admin/store-locations/${widget.store['id']}";
  String message = '';
  String? validation;
  final initial = <String, String>{};
  bool suggested = false;

  void edited() {
    if (validation != null) setState(() => validation = null);
  }

  Json? current;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    for (final c in fields.values) c.dispose();
    super.dispose();
  }

  void clearIfDenied(Object error) {
    if (!mounted || error is! ApiFailure || !error.accessDenied) return;
    current = null;
    initial.clear();
    locationHint = null;
    validation = null;
    suggested = false;
    for (final field in fields.values) {
      field.clear();
    }
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final data = await widget.api.get(path);
      if (!mounted) return;
      current = data;
      locationHint = null;
      validation = null;
      suggested = false;
      final region = addressRegion(widget.store['address'] as String? ?? '');
      final conflicts = region.entries.any((e) {
        final saved = data[e.key]?.toString().trim() ?? '';
        return saved.isNotEmpty && saved != e.value;
      });
      for (final e in fields.entries) {
        var value = e.key == 'reason' ? '' : data[e.key]?.toString() ?? '';
        if (!conflicts && value.trim().isEmpty && region.containsKey(e.key)) {
          value = region[e.key]!;
          suggested = true;
        }
        initial[e.key] = e.value.text = value;
      }
    } catch (e) {
      clearIfDenied(e);
      message = e is ApiFailure ? e.message : '식당 위치를 불러오지 못했어요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String? locationHint;

  Future<void> fillPosition() async {
    setState(() {
      busy = true;
      locationHint = '현재 위치를 확인하고 있어요.';
    });
    StorePosition? point;
    try {
      point = await widget.locate();
    } catch (_) {
      // An unavailable browser location service must leave manual edits intact.
    }
    if (!mounted) return;
    busy = false;
    if (point == null ||
        !point.accuracy.isFinite ||
        point.accuracy < 0 ||
        !point.latitude.isFinite ||
        point.latitude.abs() > 90 ||
        !point.longitude.isFinite ||
        point.longitude.abs() > 180) {
      locationHint = '위치를 확인하지 못했어요. 권한을 확인하거나 직접 입력해 주세요.';
    } else if (point.accuracy > 50) {
      locationHint = '오차가 50m를 넘어 좌표를 유지했어요. 식당 입구에서 다시 시도해 주세요.';
    } else {
      validation = null;
      fields['latitude']!.text = point.latitude.toStringAsFixed(6);
      fields['longitude']!.text = point.longitude.toStringAsFixed(6);
      locationHint =
          '위치 오차 약 ${point.accuracy.ceil()}m · 아직 저장되지 않았어요. 식당 주소와 좌표를 확인해 주세요.';
    }
    setState(() {});
  }

  Future<void> save() async {
    final data = <String, dynamic>{
      for (final f in fields.entries) f.key: f.value.text.trim(),
    };
    final lat = double.tryParse(data['latitude'] as String),
        lon = double.tryParse(data['longitude'] as String);
    if (data.values.contains('') ||
        lat == null ||
        !lat.isFinite ||
        lat.abs() > 90 ||
        lon == null ||
        !lon.isFinite ||
        lon.abs() > 180) {
      setState(() => validation = '지역과 좌표, 확인 근거를 모두 확인해 주세요.');
      return;
    }
    edited();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('식당 위치를 확정할까요?'),
        content: Text(
          "${widget.store['name']} · ${widget.store['address']}\n${data['province']} ${data['district']} ${data['town']}\n위도 $lat · 경도 $lon\n확인 근거 · ${data['reason']}\n이후 방문의 지역 랭킹과 위치 인증에 사용됩니다.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('확정'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await widget.api.put(path, {
        ...data,
        'latitude': lat,
        'longitude': lon,
        'version': current!['version'],
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("${widget.store['name']} 위치를 저장했어요.")),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      clearIfDenied(e);
      message = e is ApiFailure ? e.message : '저장 결과를 다시 확인해 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: DetailNavigation(
      busy: busy,
      hasDraft: () =>
          fields.entries.any((e) => e.value.text != (initial[e.key] ?? '')),
    ),
    appBar: AppBar(title: const Text('식당 위치 검토')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: spaced([
            Text("${widget.store['name']} · ${widget.store['address']}"),
            const Text(
              '직접 확인했거나 사용 권한이 있는 식당 위치만 입력해 주세요. 지역명은 랭킹에, 식당 좌표는 소수점 넷째 자리까지 주변 검색에 공개됩니다.',
            ),
            if (busy) const LinearProgressIndicator(),
            if (current != null) ...[
              if (widget.api.naverEnabled)
                const Text('지도를 열면 등록된 상호로 네이버 지역 검색을 한 번 실행해요.'),
              StoreMapButton(
                api: widget.api,
                storeName: () => widget.store['name'] as String? ?? '',
                autoSearch: true,
                address: () => widget.store['address'] as String? ?? '',
                mapBuilder: widget.mapBuilder,
                onApply: busy
                    ? null
                    : (point) => setState(() {
                        fields['latitude']!.text = point.lat.toStringAsFixed(6);
                        fields['longitude']!.text = point.lon.toStringAsFixed(
                          6,
                        );
                        validation = null;
                        locationHint = '지도에서 좌표를 채웠어요. 아직 저장되지 않았어요. 지역과 위치 확인 근거를 확인해 주세요.';
                      }),
              ),
              const Text(
                '식당 현장에서만 사용하세요. 현재 위치를 한 번 읽어 위도와 경도에 채웁니다. 확정하면 식당 좌표로 저장됩니다.',
              ),
              OutlinedButton(
                onPressed: busy ? null : fillPosition,
                child: const Text('현재 위치로 좌표 채우기'),
              ),
              if (locationHint != null)
                Semantics(liveRegion: true, child: Text(locationHint!)),
            ],
            // DEV-095: a member's map-confirmed point from direct registration, never applied automatically.
            if (current?['candidate'] case final Json candidate
                when candidate['latitude'] is num &&
                    candidate['longitude'] is num) ...[
              Text(
                "회원이 지도에서 확인한 위치 후보 ${candidate['count'] ?? 1}건 · 최근 "
                "${(candidate['latitude'] as num).toStringAsFixed(6)}, ${(candidate['longitude'] as num).toStringAsFixed(6)}"
                "${candidate['fromPublic'] == true ? ' (공공데이터 위치에서 시작)' : ''}"
                "${(candidate['wrongReports'] as num? ?? 0) > 0 ? '\n‘위치가 달라요’ 알림 ${candidate['wrongReports']}건 · 실제 위치를 확인해 저장해 주세요.' : ''}",
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                        fields['latitude']!.text =
                            (candidate['latitude'] as num).toStringAsFixed(6);
                        fields['longitude']!.text =
                            (candidate['longitude'] as num).toStringAsFixed(6);
                        validation = null;
                        locationHint = '후보 위치를 채웠어요. 아직 저장되지 않았어요. 지도에서 대조하고 확인 근거를 적어 주세요.';
                      }),
                child: const Text('후보 위치로 좌표 채우기'),
              ),
            ],
            if (current?['reason'] case final String previous)
              Text('이전 확인 근거 · $previous'),
            if (suggested) const Text('등록 주소에서 지역을 채웠어요. 빠진 읍면동은 직접 확인해 주세요.'),
            if (current != null)
              for (final field in fields.entries)
                TextField(
                  controller: field.value,
                  onChanged: (_) => edited(),
                  enabled: !busy,
                  maxLength: field.key == 'reason' ? 500 : 80,
                  buildCounter: lateCounter,
                  keyboardType: ['latitude', 'longitude'].contains(field.key)
                      ? const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        )
                      : TextInputType.text,
                  decoration: InputDecoration(labelText: labels[field.key]),
                ),
            if (current != null) ...[
              const Text('실제로 확인한 방법을 고르거나 직접 입력하세요.'),
              Wrap(
                spacing: 8,
                children: [
                  for (final method in [
                    '지도에서 상호와 주소 대조',
                    '현장에서 출입구 확인',
                    '식당 공식 안내 확인',
                  ])
                    ActionChip(
                      label: Text(method),
                      onPressed: busy
                          ? null
                          : () {
                              final reason = fields['reason']!;
                              final previous = reason.text.trim();
                              if (previous.contains(method)) return;
                              final next = previous.isEmpty
                                  ? method
                                  : '$previous · $method';
                              if (next.length > 500) {
                                setState(
                                  () => validation =
                                      '위치 확인 근거는 500자까지 입력할 수 있어요.',
                                );
                                return;
                              }
                              reason.text = next;
                              edited();
                            },
                    ),
                ],
              ),
            ],
            if (validation case final text?)
              Semantics(
                liveRegion: true,
                child: Text(
                  text,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (message.isNotEmpty) ...[
              Text(message),
              TextButton(
                onPressed: busy ? null : load,
                child: const Text('다시 불러오기'),
              ),
            ],
            if (current != null)
              FilledButton(
                onPressed: busy ? null : save,
                child: const Text('위치 검토 완료'),
              ),
          ]),
        ),
      ),
    ),
  );
}

class RevisitQueue extends StatefulWidget {
  const RevisitQueue({super.key, required this.api});
  final DiaryApi api;
  @override
  State<RevisitQueue> createState() => _RevisitQueueState();
}

class _RevisitQueueState extends State<RevisitQueue> {
  final reason = TextEditingController();
  bool busy = false;
  String message = '';
  List<Json> items = [];
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> load({String? id, bool? approve}) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      if (id != null) {
        await widget.api.put('/admin/revisits/$id', {
          'approve': approve,
          'reason': reason.text.trim(),
        });
        if (!mounted) return;
        items.removeWhere((r) => r['visitId'] == id);
        message = '심사 결과를 저장했어요. ';
      }
      final response = await widget.api.get('/admin/revisits');
      items = objects(response['items']).toList();
    } catch (e) {
      if (!mounted) return;
      if (e is ApiFailure && e.accessDenied) {
        items = [];
        reason.clear();
      }
      message += e is ApiFailure ? e.message : '목록을 다시 불러와 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> decide(Json row, bool approve) async {
    reason.clear();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("${row['storeName']} · ${approve ? '재방문 인정' : '일반 기록 유지'}"),
        content: TextField(
          controller: reason,
          maxLength: 500,
          buildCounter: lateCounter,
          decoration: const InputDecoration(labelText: '심사 사유 (필수)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: reason,
            builder: (_, value, _) => FilledButton(
              onPressed: value.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('심사 확정'),
            ),
          ),
        ],
      ),
    );
    if (mounted && ok == true)
      await load(id: row['visitId'] as String, approve: approve);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: DetailNavigation(busy: busy),
    appBar: AppBar(
      title: const Text('재방문 심사'),
      actions: [
        IconButton(
          onPressed: busy ? null : load,
          tooltip: '목록 새로고침',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: PageWidth(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: spaced([
          const Text(
            '같은 식당에서 2시간 안에 다시 인증을 요청한 방문입니다. 별도 방문임을 확인한 경우에만 인정해 주세요.',
          ),
          if (busy) const LinearProgressIndicator(),
          if (message.isNotEmpty) Text(message),
          if (!busy && items.isEmpty && message.isEmpty)
            const Text('대기 중인 재방문이 없어요.'),
          for (final item in items)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("${item['storeName']} · ${item['address']}"),
                    if (item['minutesApart'] != null)
                      Text("같은 식당 인증과의 간격 · ${item['minutesApart']}분"),
                    Text(
                      item['eligible'] == true
                          ? '새 사진 등록 · 위치 조건 충족'
                          : '인증 근거가 유효하지 않거나 XP 회수 중입니다.',
                    ),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: busy ? null : () => decide(item, false),
                          child: const Text('일반 기록 유지'),
                        ),
                        if (item['eligible'] == true)
                          TextButton(
                            onPressed: busy ? null : () => decide(item, true),
                            child: const Text('재방문 인정'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ]),
      ),
    ),
  );
}
