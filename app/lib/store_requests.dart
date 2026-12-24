import 'page_layout.dart';
import 'date_label.dart';
import 'diary_navigation.dart';
import 'registration_help.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'meal_photo.dart';
import 'menu_queue.dart';
import 'naver_frame_stub.dart'
    if (dart.library.js_interop) 'naver_frame_web.dart';
import 'naver_map.dart';
import 'public_restaurant_search.dart';
import 'store_map_picker.dart';

class StoreRequests extends StatefulWidget {
  const StoreRequests({
    super.key,
    required this.api,
    this.admin = false,
    this.initialName,
    this.reference,
    this.correctionOf,
    this.pick = pickMealPhoto,
    this.mapBuilder,
  });
  final DiaryApi api;
  final bool admin;
  final String? initialName;
  final StoreReference? reference;
  final Json? correctionOf;
  final Future<MealPhoto?> Function() pick;
  final PickerMap? mapBuilder;
  @override
  State<StoreRequests> createState() => _StoreRequestsState();
}

class _StoreRequestsState extends State<StoreRequests> {
  final fields = List.generate(4, (_) => TextEditingController());
  final reason = TextEditingController();
  bool busy = false;
  late bool form =
      (widget.initialName != null || widget.correctionOf != null) &&
      !widget.admin;
  String key = requestKey(), photoId = photoIdKey(), message = '';
  MealPhoto? photo;
  List<Json> items = [];
  // 공공데이터 좌표를 채운 경우 지도에서 한 번 확인해야 제출할 수 있다.
  MapPoint? publicPoint;
  bool mapCheckNeeded = false;
  bool get canCheckMap => hasNaverMap || widget.mapBuilder != null;
  String get path =>
      widget.admin ? '/admin/store-submissions' : '/store-submissions';
  @override
  void initState() {
    super.initState();
    fields.first.text =
        widget.correctionOf?['name'] as String? ?? widget.initialName ?? '';
    fields[1].text = widget.correctionOf?['address'] as String? ?? '';
    if (!form) run(load);
  }

  @override
  void dispose() {
    for (final f in [...fields, reason]) {
      f.dispose();
    }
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
      if (!mounted) return;
      if (e is ApiFailure && e.accessDenied) {
        items = [];
        reason.clear();
      }
      message += e is ApiFailure ? e.message : '연결을 확인하고 다시 시도해 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() async {
    final data = await widget.api.get(path);
    items = objects(data['items']).toList();
  }

  Future<void> choose() async {
    final file = await widget.pick();
    if (file == null) return;
    photo = file;
    photoId = photoIdKey();
    key = requestKey();
  }

  Future<void> submit() async {
    final values = fields.map((f) => f.text.trim()).toList();
    final original = widget.correctionOf;
    if (original != null &&
        values.first == original['name'] &&
        values[1] == original['address']) {
      message = '수정할 식당 이름이나 주소를 입력해 주세요.';
      return;
    }
    final lat = double.tryParse(values[2]), lng = double.tryParse(values[3]);
    if (values.contains('') ||
        lat == null ||
        !lat.isFinite ||
        lat.abs() > 90 ||
        lng == null ||
        !lng.isFinite ||
        lng.abs() > 180 ||
        photo == null) {
      message = '식당 이름, 주소, 좌표와 사진을 확인해 주세요.';
      return;
    }
    if (mapCheckNeeded && canCheckMap) {
      message = '‘지도에서 위치 선택’으로 실제 식당 위치를 한 번 확인해 주세요.';
      return;
    }
    await widget.api.putStoreEvidence(photoId, photo!);
    if (!mounted) return;
    await widget.api.post(path, {
      'name': values.first,
      'address': values[1],
      'lat': lat,
      'lng': lng,
      'evidenceUploadId': photoId,
      if (original != null)
        'correctionOf': {
          for (final field in ['id', 'name', 'address']) field: original[field],
        },
    }, key);
    if (!mounted) return;
    form = false;
    photo = null;
    publicPoint = null;
    mapCheckNeeded = false;
    message = '접수 내역을 확인해 주세요. 승인 후 검색에서 식당을 선택할 수 있어요. ';
    await load();
  }

  Future<void> decide(Json row, bool approve) async {
    reason.clear();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("${row['name']} · ${approve ? '승인' : '반려'}"),
        content: TextField(
          controller: reason,
          maxLength: 500,
          buildCounter: lateCounter,
          decoration: const InputDecoration(labelText: '신청자에게 보일 검토 사유'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: reason,
            builder: (_, v, _) => FilledButton(
              onPressed: v.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('결정 저장'),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await run(() async {
      await widget.api.put("$path/${row['id']}", {
        'approve': approve,
        'reason': reason.text.trim(),
      });
      items.remove(row);
      message = '검토 결과를 저장했어요. ';
      await load();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: DetailNavigation(
      busy: busy,
      hasDraft: () =>
          form &&
          (photo != null ||
              fields.first.text !=
                  (widget.correctionOf?['name'] ?? widget.initialName ?? '') ||
              fields[1].text != (widget.correctionOf?['address'] ?? '') ||
              fields.skip(2).any((c) => c.text.isNotEmpty)),
    ),
    appBar: AppBar(
      title: Text(
        form
            ? widget.correctionOf == null
                  ? '새 식당 등록'
                  : '식당 정보 수정 제안'
            : widget.admin
            ? '식당 등록·수정 검토'
            : '내 식당 신청',
      ),
      actions: [
        if (!form)
          IconButton(
            onPressed: busy ? null : () => run(load),
            tooltip: '새로고침',
            icon: const Icon(Icons.refresh),
          ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (busy) const LinearProgressIndicator(),
            if (form) ...[
              if (widget.correctionOf case final Json original) ...[
                Text("기존 정보 · ${original['name']} · ${original['address']}"),
                const Text('같은 장소의 상호나 주소 오기만 수정해 주세요. 실제 이전·폐업은 별도 관리 대상입니다.'),
              ],
              if (widget.correctionOf == null &&
                  widget.api.publicRestaurantsEnabled)
                PublicRestaurantSearch(
                  api: widget.api,
                  name: () => fields.first.text,
                  enabled: !busy,
                  autoSearch: widget.initialName?.trim().isNotEmpty == true,
                  onPick: (row) => setState(() {
                    fields[0].text = row.name;
                    fields[1].text = row.address;
                    fields[2].text = row.point?.lat.toStringAsFixed(6) ?? '';
                    fields[3].text = row.point?.lon.toStringAsFixed(6) ?? '';
                    publicPoint = row.point;
                    // UI-072: 공공데이터 좌표가 있으면 핀 확인 없이 신청한다(운영자가 검토).
                    mapCheckNeeded = row.point == null;
                    key = requestKey();
                    message = row.point == null
                        ? '공공데이터에 위치가 없어요. 지도에서 위치를 지정해 주세요.'
                        : '';
                  }),
                ),
              if (widget.correctionOf == null)
                RegistrationHelp(
                  reference: widget.reference,
                  name: fields[0],
                  address: fields[1],
                  enabled: !busy,
                  onChanged: () => key = requestKey(),
                ),
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('네이버 검색 결과를 복사하지 말고 식당의 실제 위치를 지정해 주세요.'),
              ),
              for (int i = 0; i < 4; i++) ...[
                if (i == 2)
                  StoreMapButton(
                    api: widget.api,
                    storeName: () => fields.first.text,
                    address: () => fields[1].text,
                    mapBuilder: widget.mapBuilder,
                    initial: () => publicPoint,
                    onApply: busy
                        ? null
                        : (point) => setState(() {
                            fields[2].text = point.lat.toStringAsFixed(6);
                            fields[3].text = point.lon.toStringAsFixed(6);
                            mapCheckNeeded = false;
                            key = requestKey();
                            message = '';
                          }),
                  ),
                TextField(
                  controller: fields[i],
                  enabled: !busy,
                  maxLength: [120, 240, 24, 24][i],
                  buildCounter: lateCounter,
                  keyboardType: i < 2
                      ? TextInputType.text
                      : const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                  onChanged: (_) {
                    key = requestKey();
                    // 좌표를 직접 고치면 사용자가 제공한 값으로 본다.
                    if (i >= 2) mapCheckNeeded = false;
                  },
                  decoration: InputDecoration(
                    labelText: ['식당 이름', '식당 주소', '식당 위도', '식당 경도'][i],
                  ),
                ),
              ],
              const Text(
                '직접 찍은 간판 사진을 첨부하세요. 얼굴, 차량 번호, 영수증이 보이지 않게 해 주세요. 검토 중 담당자에게만 공유됩니다.',
              ),
              if (photo != null) Image.memory(photo!.bytes, height: 130),
              OutlinedButton(
                onPressed: busy ? null : () => run(choose),
                child: Text(photo == null ? '간판 사진 선택' : '사진 변경'),
              ),
              FilledButton(
                onPressed: busy ? null : () => run(submit),
                child: Text(
                  widget.correctionOf == null ? '등록 검토 요청' : '수정 검토 요청',
                ),
              ),
            ],
            if (message.isNotEmpty) Text(message),
            if (!form && !busy && items.isEmpty && message.isEmpty)
              const Text('신청 내역이 없어요.'),
            for (final row in items)
              ExpansionTile(
                key: ValueKey(row['id']),
                title: Text(
                  "${row['name']} · ${const {'accepted': '승인', 'pending': '검토 중', 'rejected': '반려'}[row['status']]}",
                ),
                subtitle: Text(
                  row['correctionOf'] != null
                      ? "수정 제안 · ${row['address']}"
                      : row['address'] as String,
                ),
                children: [
                  if (row['correctionOf'] case final Json original) ...[
                    Text("수정 전 · ${original['name']} · ${original['address']}"),
                    Text("수정 후 · ${row['name']} · ${row['address']}"),
                    if (widget.admin && row['status'] == 'pending')
                      const Text('실제 이전이나 다른 식당으로의 변경은 반려해 주세요.'),
                  ],
                  if (row['reason'] != null) Text("검토 사유 · ${row['reason']}"),
                  if (row['decidedAt'] != null)
                    Text(
                      "처리일 · ${dayLabel(koreanDate(DateTime.parse(row['decidedAt'] as String)))}",
                    ),
                  if (row['evidenceUploadId'] case final String id
                      when widget.admin) ...[
                    Text("신청 좌표 · ${row['lat']}, ${row['lng']}"),
                    BoardPreview(api: widget.api, id: id, storeEvidence: true),
                    Wrap(
                      children: [
                        for (final approve in [false, true])
                          TextButton(
                            onPressed: busy ? null : () => decide(row, approve),
                            child: Text(approve ? '승인' : '반려'),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    ),
  );
}
