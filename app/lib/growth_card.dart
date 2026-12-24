import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';

class GrowthCard extends StatefulWidget {
  const GrowthCard({super.key, required this.api, this.version = 0});
  final int version;
  final DiaryApi api;

  @override
  State<GrowthCard> createState() => _GrowthCardState();
}

class _GrowthCardState extends State<GrowthCard>
    with AutomaticKeepAliveClientMixin {
  Future<Json>? progress;

  @override
  bool get wantKeepAlive => true;

  @override
  void didUpdateWidget(GrowthCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.version != oldWidget.version) progress = null;
  }

  void refresh() => setState(() {
    progress = null;
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    return FutureBuilder<Json>(
      future: progress ??= widget.api.get('/me/progress'),
      builder: (_, snapshot) {
        if (!snapshot.hasData && snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Text('성장 기록 불러오는 중…'),
          );
        }
        if (snapshot.hasError) {
          return TextButton(
            onPressed: refresh,
            child: const Text('성장 기록 다시 불러오기'),
          );
        }
        final data = snapshot.requireData;
        final current = data['xp'] as int;
        final level = data['level'] as int;
        final next = data['nextLevelXp'] as int?;
        final n = level - 1;
        final floor = 50 * n * n + (n * n * n + 1) ~/ 2;
        final specialties = objects(data['specialties'] ?? const <Json>[]);
        final missions = objects(data['missions']);
        final badges =
            (data['badges'] as List?)?.cast<String>() ?? const <String>[];
        return Card(
          margin: const EdgeInsets.only(bottom: 16),
          color: theme.colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Lv. $level', style: theme.textTheme.titleLarge),
                    const SizedBox(width: 12),
                    Expanded(child: Text('누적 $current XP')),
                    IconButton(
                      onPressed: refresh,
                      tooltip: '성장 기록 새로고침',
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                LinearProgressIndicator(
                  value: next == null
                      ? 1
                      : ((current - floor) / (next - floor)).clamp(0.0, 1.0),
                ),
                const SizedBox(height: 8),
                Text(
                  next == null ? '최고 레벨 달성' : '다음 레벨까지 ${next - current} XP',
                ),
                if ((data['contributionXp'] as int? ?? 0) > 0)
                  Text("누적 XP 중 정보 기여 ${data['contributionXp']} XP · 순위 제외"),
                if ((data['heldXp'] as int? ?? 0) > 0)
                  Text("신고 검토 중인 ${data['heldXp']} XP는 누적 경험치와 순위에서 잠시 제외됩니다."),
                Text("오늘 방문 보상 ${data['todaySlotsUsed']}/5회 · 한국 시간 기준"),
                if (data['weeklyRank'] case final Json weekly)
                  Text(
                    "이번 주 ${weekly['name']} · ${weekly['rank'] == null ? '순위 미집계' : "${weekly['rank']}위"}",
                  ),
                if (data['title'] case final String title)
                  Text('칭호 · $title', style: theme.textTheme.titleSmall),
                if (badges.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final label in badges)
                        Chip(
                          avatar: const Icon(
                            Icons.emoji_events_outlined,
                            size: 18,
                          ),
                          label: Text(label),
                        ),
                    ],
                  ),
                if (specialties.isNotEmpty)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('전문 칭호 도전'),
                    children: [
                      const Text('같은 분야에서 방문을 인증한 식당 수예요. 같은 식당은 한 번만 세요.'),
                      for (final field in specialties)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text("${field['name']} 전문가"),
                          subtitle: Text(
                            "인증 식당 ${field['current']}곳 · 목표 ${field['target']}곳",
                          ),
                          trailing:
                              (field['current'] as int) >=
                                  (field['target'] as int)
                              ? const Icon(
                                  Icons.emoji_events_outlined,
                                  semanticLabel: '칭호 획득',
                                )
                              : null,
                        ),
                    ],
                  ),
                if (missions.isNotEmpty)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(
                      '기록 미션 ${missions.where((m) => m['current'] == m['target']).length}/${missions.length}',
                    ),
                    children: [
                      for (final mission in missions)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(mission['name'] as String),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                "${mission['current']}/${mission['target']} · +${mission['rewardXp']} XP",
                              ),
                              if ((mission['target'] as num) > 0)
                                LinearProgressIndicator(
                                  semanticsLabel: mission['name'] as String,
                                  value:
                                      ((mission['current'] as num) /
                                              (mission['target'] as num))
                                          .clamp(0.0, 1.0),
                                ),
                            ],
                          ),
                          trailing: mission['current'] == mission['target']
                              ? const Icon(
                                  Icons.check_circle,
                                  semanticLabel: '완료',
                                )
                              : null,
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Level and XP at a glance; tapping opens or closes the full growth card.
class LevelChip extends StatefulWidget {
  const LevelChip({
    super.key,
    required this.api,
    required this.expanded,
    required this.onTap,
    this.version = 0,
  });
  final DiaryApi api;
  final bool expanded;
  final VoidCallback onTap;
  final int version;
  @override
  State<LevelChip> createState() => _LevelChipState();
}

class _LevelChipState extends State<LevelChip> {
  late Future<Json> progress = widget.api.get('/me/progress');

  @override
  void didUpdateWidget(LevelChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.version != widget.version)
      progress = widget.api.get('/me/progress');
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: progress,
    builder: (_, snapshot) {
      final data = snapshot.hasError ? null : snapshot.data;
      return Tooltip(
        message: 'XP · 배지 · 미션 ${widget.expanded ? '접기' : '펼치기'}',
        child: FilledButton.tonalIcon(
          onPressed: widget.onTap,
          iconAlignment: IconAlignment.end,
          icon: Icon(
            widget.expanded ? Icons.expand_less : Icons.expand_more,
            size: 18,
          ),
          label: Text(
            data?['level'] == null
                ? 'XP · 배지'
                : 'Lv.${data!['level']} · ${data['xp']} XP',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
    },
  );
}
