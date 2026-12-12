import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';

class Rankings extends StatefulWidget {
  const Rankings({super.key, required this.api, this.viewer});
  final DiaryApi api;
  final String? viewer;
  @override
  State<Rankings> createState() => _RankingsState();
}

class _RankingsState extends State<Rankings> {
  String period = 'week';
  DateTime? historic;
  final path = <Json>[];
  late Future<Json> scores;
  late Timer timer;
  static const labels = {'week': '주간', 'month': '월간', 'all': '전체'};
  static const stages = {
    'open': '집계 중',
    'provisional': '잠정 순위',
    'final': '정산 완료',
  };
  DateTime get today =>
      DateTime.parse('${koreanDate(DateTime.now())}T00:00:00Z');
  DateTime get start {
    final day = historic ?? today;
    return period == 'week'
        ? day.subtract(Duration(days: day.weekday - 1))
        : DateTime.utc(day.year, day.month);
  }

  DateTime move(int n) => period == 'week'
      ? start.add(Duration(days: n * 7))
      : DateTime.utc(start.year, start.month + n);
  String date(DateTime day) => day.toIso8601String().substring(0, 10);

  @override
  void initState() {
    super.initState();
    scores = fetch();
    timer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (ModalRoute.of(context)?.isCurrent == true) refresh();
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  Future<Json> fetch() => widget.api.get(
    Uri(
      path: '/rankings',
      queryParameters: {
        'period': period,
        if (historic != null) 'asOf': date(start),
        if (path.isNotEmpty) 'regionId': path.last['id'] as String,
      },
    ).toString(),
  );
  void refresh() => setState(() {
    scores = fetch();
  });
  void shift(int n) {
    final target = move(n);
    historic =
        target == today ||
            target.isAfter(today) ||
            (n > 0 && move(n + 1).isAfter(today))
        ? null
        : target;
    refresh();
  }

  Future<void> choose() async {
    final choices = widget.api.get(
      path.isEmpty
          ? '/ranking-regions'
          : "/ranking-regions?parentId=${path.last['id']}",
    );
    final selected = await showDialog<Json>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(['시도 선택', '시군구 선택', '읍면동 선택'][path.length]),
        content: SizedBox(
          width: 360,
          child: FutureBuilder<Json>(
            future: choices,
            builder: (_, state) {
              if (state.hasError)
                return const Text('지역을 불러오지 못했어요. 다시 선택해 주세요.');
              if (!state.hasData) return const LinearProgressIndicator();
              final items = objects(state.requireData['items']);
              if (items.isEmpty) return const Text('등록된 지역이 없어요.');
              return ListView.builder(
                shrinkWrap: true,
                itemCount: items.length,
                itemBuilder: (_, i) => ListTile(
                  title: Text(items[i]['name'] as String),
                  onTap: () => Navigator.pop(ctx, items[i]),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('닫기'),
          ),
        ],
      ),
    );
    if (!mounted || selected == null) return;
    path.add(selected);
    refresh();
  }

  @override
  Widget build(BuildContext context) {
    final end = move(1).subtract(const Duration(days: 1));
    return Scaffold(
      appBar: AppBar(
        title: const Text('방문 랭킹'),
        actions: [
          IconButton(
            onPressed: refresh,
            tooltip: '랭킹 새로고침',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('공개 리뷰가 있는 인증 방문의 XP만 집계해요. 동점은 공동 순위예요.'),
              Wrap(
                spacing: 6,
                children: [
                  for (final item in labels.entries)
                    ChoiceChip(
                      label: Text(item.value),
                      selected: period == item.key,
                      onSelected: (_) {
                        period = item.key;
                        historic = null;
                        refresh();
                      },
                    ),
                ],
              ),
              if (period != 'all')
                Row(
                  children: [
                    IconButton(
                      tooltip: '이전 기간',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => shift(-1),
                    ),
                    Expanded(
                      child: Text(
                        period == 'week'
                            ? '${date(start)} ~ ${date(end)}'
                            : date(start).substring(0, 7),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    IconButton(
                      tooltip: '다음 기간',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: historic == null ? null : () => shift(1),
                    ),
                  ],
                ),
              Wrap(
                spacing: 4,
                children: [
                  for (int i = 0; i <= path.length; i++)
                    ActionChip(
                      label: Text(
                        i == 0 ? '전국' : path[i - 1]['name'] as String,
                      ),
                      onPressed: () {
                        path.removeRange(i, path.length);
                        refresh();
                      },
                    ),
                  if (path.length < 3)
                    TextButton(
                      onPressed: choose,
                      child: Text(['시도 선택', '시군구 선택', '읍면동 선택'][path.length]),
                    ),
                ],
              ),
              const Divider(),
              FutureBuilder<Json>(
                future: scores,
                builder: (_, state) {
                  if (state.connectionState != ConnectionState.done)
                    return const LinearProgressIndicator();
                  if (state.hasError)
                    return TextButton(
                      onPressed: refresh,
                      child: const Text('랭킹 다시 불러오기'),
                    );
                  final data = state.requireData;
                  final rows = objects(data['entries']);
                  final mine = rows
                      .where((r) => r['memberId'] == widget.viewer)
                      .firstOrNull;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("${stages[data['settlement']]} · 한국 시간 기준"),
                      if (widget.viewer != null)
                        Text(
                          mine == null
                              ? '내 순위 미집계'
                              : "내 순위 ${mine['rank']}위 · ${mine['xp']} XP",
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      if (rows.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text('아직 집계된 방문이 없어요.'),
                        ),
                      for (final row in rows)
                        ListTile(
                          selected: row == mine,
                          leading: Text("${row['rank']}위"),
                          title: Text(row['nickname'] as String),
                          trailing: Text("${row['xp']} XP"),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
