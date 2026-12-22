import 'date_label.dart';
import 'entry_tools.dart';
import 'diary_style.dart';
import 'visit_filters.dart';
import 'won.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'visit_reviews.dart';
import 'expense_editor.dart';
import 'food_photo.dart';
import 'meal_album.dart';
import 'visit_csv.dart';

class VisitCalendar extends StatefulWidget {
  const VisitCalendar({
    super.key,
    this.navigation,
    required this.api,
    required this.initialMonth,
    this.startWithMissing = false,
    this.startWithAlbum = false,
    this.startWithUnreviewed = false,
    this.initialDay,
  });
  final Widget? navigation;
  final DiaryApi api;
  final String initialMonth;
  final bool startWithMissing, startWithAlbum, startWithUnreviewed;
  final int? initialDay;

  @override
  State<VisitCalendar> createState() => _VisitCalendarState();
}

class _VisitCalendarState extends State<VisitCalendar> {
  late DateTime month;
  Future<Json>? records;
  int? selectedDay;
  String order = '최근순', weekday = '모든 요일';
  static const labels = [
    '모든 요일',
    '월요일',
    '화요일',
    '수요일',
    '목요일',
    '금요일',
    '토요일',
    '일요일',
  ];
  Future<void> jump() async {
    final today = DateTime.parse(koreanDate(DateTime.now()));
    final date = await showDatePicker(
      context: context,
      initialDate: month.isAfter(today) ? today : month,
      firstDate: DateTime(1900),
      lastDate: today,
      helpText: '방문 날짜로 이동',
    );
    if (mounted && date != null)
      setState(() {
        load(DateTime(date.year, date.month));
        selectedDay = date.day;
        album = false;
        listMode = false;
      });
  }

  bool album = false;
  bool listMode = false;
  bool missingOnly = false, noReview = false;
  bool unreviewed(Json v) => objects(v['reviews'] ?? []).isEmpty;
  VisitFilters filters = const VisitFilters();
  Future<void> filter() async {
    final next = await showDialog<VisitFilters>(
      context: context,
      builder: (_) => FilterDialog(current: filters, month: month),
    );
    if (!mounted || next == null) return;
    setState(() {
      filters = next;
      if (next.amountSet) missingOnly = false;
    });
  }

  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> edit(Json visit) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) =>
            ExpenseEditor(api: widget.api, visitId: visit['id'] as String),
      ),
    );
    if (mounted && changed == true) setState(() => records = null);
  }

  String total(List<Json> visits) {
    final amounts = visits.map((v) => v['paidKrw']).whereType<int>();
    if (amounts.isEmpty) return '금액 미입력';
    return won(amounts.fold<int>(0, (a, b) => a + b));
  }

  Widget monthlyList(List<Json> items) {
    final term = search.text.trim().toLowerCase();
    final matches = orderedVisits(
      items.where((v) {
        if (weekday != labels.first &&
            labels[DateTime.parse(v['recordedDate']).weekday] != weekday)
          return false;
        if (!filters.includes(v)) return false;
        if (noReview && !unreviewed(v)) return false;
        if (missingOnly && v['paidKrw'] != null) return false;
        return (v['storeName'] as String).toLowerCase().contains(term) ||
            objects(v['reviews'] ?? []).any(
              (r) => (r['menuName'] as String).toLowerCase().contains(term),
            );
      }),
      order,
    );
    final unpaid = items.where((v) => v['paidKrw'] == null).length;
    final unwritten = items.where(unreviewed).length;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: '이 달의 식당·메뉴 검색',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: '검색어 지우기',
                            onPressed: () => setState(search.clear),
                            icon: const Icon(Icons.clear),
                          ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '결과 ${matches.length}건 · ${matches.isEmpty ? "합계 없음" : total(matches)}',
                      ),
                    ),
                    ExportVisits(month: monthText, rows: matches),
                  ],
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilterChip(
                    tooltip: '기간·금액 필터',
                    avatar: filters.active
                        ? null
                        : const Icon(Icons.filter_alt_outlined, size: 18),
                    label: Text(filters.active ? '기간·금액 적용 중' : '기간·금액'),
                    selected: filters.active,
                    onSelected: (_) => filter(),
                  ),
                  VisitOrder(order, (o) => setState(() => order = o)),
                  PopupMenuButton<String>(
                    tooltip: '요일 선택',
                    initialValue: weekday,
                    onSelected: (w) => setState(() => weekday = w),
                    itemBuilder: (_) => [
                      for (final w in labels)
                        PopupMenuItem(value: w, child: Text(w)),
                    ],
                    child: Chip(label: Text(weekday)),
                  ),
                  if (filters.active ||
                      noReview ||
                      missingOnly ||
                      search.text.isNotEmpty ||
                      weekday != labels.first ||
                      order != visitOrders.first)
                    IconButton(
                      tooltip: '목록 조건 초기화',
                      icon: const Icon(Icons.refresh),
                      onPressed: () => setState(() {
                        search.clear();
                        filters = const VisitFilters();
                        missingOnly = false;
                        noReview = false;
                        weekday = labels.first;
                        order = visitOrders.first;
                      }),
                    ),
                  FilterChip(
                    label: const Text('결제액 미입력만'),
                    selected: missingOnly,
                    onSelected: (on) => setState(() {
                      missingOnly = on;
                      if (on && filters.amountSet)
                        filters = VisitFilters(
                          start: filters.start,
                          end: filters.end,
                        );
                    }),
                  ),
                  if (widget.api.reviewsEnabled)
                    FilterChip(
                      label: const Text('리뷰 미작성만'),
                      selected: noReview,
                      onSelected: (on) => setState(() => noReview = on),
                    ),
                ],
              ),
              if (widget.api.reviewsEnabled && (unpaid > 0 || unwritten > 0))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    [
                      '월 전체',
                      if (unpaid > 0) '결제액 미입력 $unpaid건',
                      if (unwritten > 0) '리뷰 미작성 $unwritten건',
                    ].join(' · '),
                  ),
                ),
            ],
          ),
        ),
        if (matches.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text(
                items.isEmpty
                    ? '이 달에 저장한 방문이 없어요.'
                    : noReview &&
                          !missingOnly &&
                          term.isEmpty &&
                          !filters.active &&
                          weekday == labels.first
                    ? '이 달의 모든 방문에 리뷰가 있어요.'
                    : missingOnly &&
                          !noReview &&
                          term.isEmpty &&
                          !filters.active &&
                          weekday == labels.first
                    ? '이 달의 결제액을 모두 입력했어요.'
                    : '조건에 맞는 방문이 없어요.',
              ),
            ),
          )
        else
          SliverList.builder(
            key: ValueKey((
              monthText,
              term,
              missingOnly,
              noReview,
              filters,
              order,
              weekday,
            )),
            itemCount: matches.length,
            itemBuilder: (context, i) {
              final v = matches[i];
              final day = v['recordedDate'] as String;
              final date = DateTime.parse(day);
              final menus = objects(v['reviews'] ?? [])
                  .map((r) => r['menuName'])
                  .join(' · ');
              return ListTile(
                title: Text(
                  "${dayLabel(day)} · ${displayStoreName(v['storeName'])}",
                ),
                subtitle: Text(
                  [
                    if (menus.isNotEmpty) menus,
                    if (widget.api.reviewsEnabled && unreviewed(v)) '리뷰 미작성',
                    paymentLabel(v['paidKrw']),
                  ].join(' · '),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.api.reviewsEnabled && unreviewed(v))
                      IconButton(
                        tooltip: '리뷰 작성',
                        icon: const Icon(Icons.rate_review_outlined),
                        onPressed: () => openReviews(v),
                      ),
                    TextButton(
                      onPressed: () => edit(v),
                      child: const Text('지출 수정'),
                    ),
                  ],
                ),
                onTap: () => setState(() {
                  selectedDay = date.day;
                  listMode = false;
                }),
              );
            },
          ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    missingOnly = widget.startWithMissing;
    noReview = widget.startWithUnreviewed && widget.api.reviewsEnabled;
    listMode = missingOnly || noReview;
    album = !listMode && widget.startWithAlbum && widget.api.reviewsEnabled;
    load(DateTime.parse('${widget.initialMonth}-01'));
    selectedDay = widget.initialDay;
  }

  String get monthText => month.toIso8601String().substring(0, 7);

  void load(DateTime next) {
    filters = const VisitFilters();
    month = next;
    selectedDay = null;
    records = null;
  }

  Future<void> openReviews(Json visit) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => VisitReviews(
          api: widget.api,
          visit: visit,
          showHome: widget.navigation != null,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      records = null;
    });
  }

  Widget reviewTile(Json review) {
    final name = review['menuName'] as String;
    final id = review['foodUploadId'] as String;
    return Padding(
      key: ValueKey(id),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            child: FoodPhoto(
              api: widget.api,
              id: id,
              menuName: name,
              height: 72,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(name)),
          Text("★ ${review['stars']}점"),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = koreanDate(DateTime.now()).substring(0, 7);
    return Scaffold(
      bottomNavigationBar: widget.navigation,
      appBar: AppBar(
        title: Text(
          album
              ? '음식 사진첩'
              : listMode
              ? '월별 방문 목록'
              : '방문 달력',
        ),
        actions: [
          if (!listMode && widget.api.reviewsEnabled)
            TextButton(
              onPressed: () => setState(() => album = !album),
              child: Text(album ? '달력 보기' : '사진첩'),
            ),
          if (!album)
            TextButton(
              onPressed: () => setState(() => listMode = !listMode),
              child: Text(listMode ? '달력 보기' : '목록 검색'),
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: monthText == '1900-01'
                        ? null
                        : () => setState(
                            () => load(DateTime(month.year, month.month - 1)),
                          ),
                    child: const Text('이전 달'),
                  ),
                  Flexible(
                    child: Tooltip(
                      message: '날짜로 이동',
                      child: TextButton(
                        onPressed: jump,
                        child: Text(
                          monthLabel(monthText),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: monthText.compareTo(current) >= 0
                        ? null
                        : () => setState(
                            () => load(DateTime(month.year, month.month + 1)),
                          ),
                    child: const Text('다음 달'),
                  ),
                ],
              ),
              Expanded(
                child: FutureBuilder<Json>(
                  future: records ??= widget.api.get(
                    '/visits?month=$monthText',
                  ),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Center(
                        child: TextButton(
                          onPressed: () => setState(() => load(month)),
                          child: const Text('방문 기록 다시 불러오기'),
                        ),
                      );
                    }
                    final items = objects(snapshot.requireData['items']);
                    if (album)
                      return MealAlbum(
                        key: ValueKey(monthText),
                        api: widget.api,
                        visits: items,
                        openReviews: openReviews,
                      );
                    if (listMode) return monthlyList(items);
                    final byDay = <int, List<Json>>{};
                    for (final visit in items) {
                      final date = DateTime.parse(
                        visit['recordedDate'] as String,
                      );
                      (byDay[date.day] ??= []).add(visit);
                    }
                    final day = selectedDay ?? byDay.keys.firstOrNull;
                    final days = byDay.keys.toList()..sort();
                    final before = days.where((n) => n < (day ?? 0)).lastOrNull;
                    final after = days.where((n) => n > (day ?? 0)).firstOrNull;
                    final visits = byDay[day] ?? <Json>[];
                    final offset = month.weekday % 7;
                    final last = DateTime(month.year, month.month + 1, 0).day;
                    return ListView(
                      key: ValueKey(monthText),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        Row(
                          children: [
                            for (final label in '일월화수목금토'.split(''))
                              Expanded(child: Center(child: Text(label))),
                          ],
                        ),
                        for (int week = 0; week < last + offset; week += 7)
                          Row(
                            children: [
                              for (
                                int d = week - offset + 1;
                                d <= week - offset + 7;
                                d++
                              )
                                Expanded(
                                  child: d < 1 || d > last
                                      ? const SizedBox.shrink()
                                      : TextButton(
                                          style: TextButton.styleFrom(
                                            padding: EdgeInsets.zero,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(13),
                                            ),
                                            foregroundColor: d == day
                                                ? Colors.white
                                                : forest,
                                            disabledForegroundColor: muted,
                                            backgroundColor: d == day
                                                ? forest
                                                : byDay.containsKey(d)
                                                ? mint
                                                : null,
                                          ),
                                          onPressed: byDay.containsKey(d)
                                              ? () => setState(
                                                  () => selectedDay = d,
                                                )
                                              : null,
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                '$d',
                                                semanticsLabel:
                                                    '$d일 방문 ${byDay[d]?.length ?? 0}건',
                                              ),
                                              if (byDay.containsKey(d))
                                                Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  children: [
                                                    for (
                                                      int i = 0;
                                                      i <
                                                          byDay[d]!.length
                                                              .clamp(1, 3);
                                                      i++
                                                    )
                                                      Container(
                                                        width: 4,
                                                        height: 4,
                                                        margin:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 1,
                                                              vertical: 2,
                                                            ),
                                                        decoration:
                                                            BoxDecoration(
                                                              shape: BoxShape
                                                                  .circle,
                                                              color: d == day
                                                                  ? apricot
                                                                  : forest,
                                                            ),
                                                      ),
                                                  ],
                                                ),
                                            ],
                                          ),
                                        ),
                                ),
                            ],
                          ),
                        const Divider(),
                        if (items.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.all(14),
                            margin: const EdgeInsets.only(bottom: 14),
                            decoration: BoxDecoration(
                              color: mint,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              [
                                '월 방문 ${items.length}건',
                                items.any((v) => v['paidKrw'] != null)
                                    ? '합계 ${total(items)}'
                                    : '결제액 미입력',
                                if (items.any((v) => v['paidKrw'] != null) &&
                                    items.any((v) => v['paidKrw'] == null))
                                  "미입력 ${items.where((v) => v['paidKrw'] == null).length}건",
                              ].join(' · '),
                              style: const TextStyle(
                                color: ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        if (day == null)
                          const Text('이 달에 저장한 방문이 없어요.')
                        else
                          Row(
                            children: [
                              IconButton(
                                tooltip: '이전 기록일',
                                icon: const Icon(Icons.chevron_left),
                                onPressed: before == null
                                    ? null
                                    : () =>
                                          setState(() => selectedDay = before),
                              ),
                              Expanded(
                                child: Text(
                                  '${dayLabel(visits.first['recordedDate'] as String)} · 방문 ${visits.length}건',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                              ),
                              IconButton(
                                tooltip: '다음 기록일',
                                icon: const Icon(Icons.chevron_right),
                                onPressed: after == null
                                    ? null
                                    : () => setState(() => selectedDay = after),
                              ),
                            ],
                          ),
                        if (visits.length > 1) Text('일 합계 · ${total(visits)}'),
                        for (final visit in visits) ...[
                          const SizedBox(height: 10),
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: widget.api.reviewsEnabled
                                ? () => openReviews(visit)
                                : () => edit(visit),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      displayStoreName(visit['storeName']),
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    paymentLabel(visit['paidKrw']),
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Wrap(
                            spacing: 4,
                            children: [
                              if (widget.api.reviewsEnabled &&
                                  unreviewed(visit))
                                TextButton.icon(
                                  icon: const Icon(
                                    Icons.rate_review_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('리뷰 쓰기'),
                                  onPressed: () => openReviews(visit),
                                ),
                              TextButton(
                                onPressed: () => edit(visit),
                                child: const Text('내 지출 수정'),
                              ),
                            ],
                          ),
                          if (widget.api.reviewsEnabled)
                            for (final review in objects(
                              visit['reviews'] ?? [],
                            ))
                              reviewTile(review),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
