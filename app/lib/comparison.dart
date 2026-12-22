import 'dart:math' as math;

import 'activity_data.dart';
import 'diary_api.dart';
import 'won.dart';

enum AxisKey {
  month('월별', '방문한 연월'),
  quarter('분기별', '1~3월부터 시작하는 연도별 분기'),
  season('계절별', '봄 3~5월, 여름 6~8월, 가을 9~11월, 겨울 12~2월'),
  week('주별', '월요일로 시작하는 주'),
  weekday('요일별', '월요일부터 일요일'),
  weekend('평일과 주말', '토요일과 일요일은 주말'),
  third('월초·중순·월말', '1~10일, 11~20일, 21일부터 월말'),
  day('매월 같은 날짜', '월과 관계없이 같은 일자끼리 비교'),
  weekOfMonth('월중 주차', '매월 1일부터 7일 단위'),
  closing('월말까지 남은 기간', '마지막 날, 마지막 주, 마지막 2주, 그 이전'),
  store('식당별', '식당 ID로 구분 · 같은 이름은 번호로 구분'),
  favorite('즐겨찾기 여부', '내 활동을 열 때 저장된 식당 기준'),
  loyalty('식당 방문 빈도', '같은 식당에 방문한 전체 횟수'),
  activeMonths('식당 이용 개월 수', '식당별로 기록이 있는 달의 수'),
  tenure('식당 이용 기간', '첫 방문일과 마지막 방문일 사이의 일수'),
  returning('첫 방문일과 재방문일', '해당 식당에 처음 간 날과 그 이후'),
  ordinal('식당 방문 차수', '같은 식당에 간 서로 다른 날짜의 순서'),
  returnGap('재방문 간격', '같은 식당의 직전 방문일과의 차이'),
  sinceFirst('첫 방문 후 경과', '해당 식당에 처음 방문한 날부터 지난 일수'),
  storeHabit('식당 방문 성향', '해당 식당을 평일에만, 주말에만, 모두 방문했는지 구분'),
  daily('하루 방문 수', '같은 날 남긴 방문 건수'),
  variety('하루 식당 수', '같은 날 방문한 서로 다른 식당 수'),
  weekly('주간 기록 빈도', '해당 주에 방문 기록을 남긴 날짜 수'),
  monthly('월간 기록 빈도', '해당 달에 방문 기록을 남긴 날짜 수'),
  gap('직전 기록과의 간격', '식당과 무관하게 직전 방문일로부터 경과한 일수'),
  streak('연속 기록 단계', '하루도 빠지지 않고 기록한 연속 일수'),
  weekIndex('주간 기록 순서', '한 주에 기록한 첫날부터 날짜 순으로 구분'),
  novelty('새 식당을 찾은 날', '그날 처음 간 식당과 재방문 식당의 구성'),
  half('선택 기간 전후반', '홀수 기간은 가운데 하루를 별도 표시'),
  chain('연속 기록 길이', '같은 연속 구간에 속한 전체 일수');

  const AxisKey(this.label, this.hint);
  final String label, hint;
}

enum Measure {
  total('총 결제액', '결제액 합계', '원'),
  average('평균 결제액', '입력된 결제액의 평균', '원'),
  medianCost('결제 중앙값', '가운데 값 · 짝수면 두 값의 평균', '원'),
  lowest('최저 유료 결제', '0원을 제외한 최솟값', '원'),
  highest('최고 결제액', '한 방문에서 입력한 최댓값', '원'),
  positiveMean('유료 방문 평균', '0원을 제외한 평균', '원'),
  lower('하위 25% 경계', '오름차순으로 누적 25%에 처음 도달하는 금액', '원'),
  upper('상위 25% 경계', '오름차순으로 누적 75%에 처음 도달하는 금액', '원'),
  high('상위 10% 경계', '오름차순으로 누적 90%에 처음 도달하는 금액', '원'),
  spread('중간 50% 가격 폭', '75% 경계에서 25% 경계를 뺀 값', '원'),
  deviation('결제액 표준편차', '입력한 금액이 평균에서 흩어진 정도 · 모집단 기준', '원'),
  share('지출 비중', '전체 기간의 입력 총액 대비 비율 · 전체 0원은 계산 제외', '%'),
  free('0원 방문', '0원을 명시한 방문 수', '건'),
  missing('결제액 누락', '결제액을 비워 둔 방문 수', '건'),
  entered('금액 입력률', '0원을 포함해 금액을 입력한 방문 비율', '%'),
  reviews('작성 리뷰 수', '저장한 메뉴 리뷰 개수', '개'),
  coverage('리뷰 작성률', '리뷰를 한 개 이상 남긴 방문 비율', '%'),
  ratingMean('리뷰 평균 별점', '모든 리뷰의 별점 평균', '점'),
  five('만점 비율', '전체 리뷰 중 별점 5점 비율', '%'),
  satisfied('호평 비율', '전체 리뷰 중 별점 4~5점 비율', '%'),
  low('저평가 비율', '전체 리뷰 중 별점 1~2점 비율', '%'),
  full('완성 기록률', '결제액과 리뷰를 모두 기록한 방문 비율', '%'),
  noReview('리뷰 미작성', '리뷰가 없는 방문 수', '건'),
  multi('복수 리뷰 방문', '리뷰가 두 개 이상인 방문 수', '건'),
  unique('메뉴 다양성', '앞뒤 공백과 영문 대소문자를 통일한 메뉴 종류', '종'),
  density('방문당 리뷰 수', '전체 리뷰 수를 전체 방문 수로 나눈 값', '개'),
  repeatMenu('반복 메뉴 수', '서로 다른 방문에 두 번 이상 등장한 메뉴 종류', '종'),
  happyCost('호평 방문 평균 지출', '평균 별점이 4점 이상인 방문의 입력 결제액 평균', '원'),
  ratingSpread('별점 편차', '최고 별점과 최저 별점 차이 · 리뷰 2개 이상', '점');

  const Measure(this.label, this.hint, this.unit);
  final String label, hint, unit;
  String format(num? n) {
    if (n == null) return '자료 없음';
    if (unit == '원') return won(n.round());
    return '${n == n.round() ? n.round() : n.toStringAsFixed(2)}$unit';
  }
}

class Comparison {
  const Comparison(this.axis, this.metric);
  final AxisKey axis;
  final Measure metric;
  int get id => 131 + axis.index * Measure.values.length + metric.index;
  String get name =>
      '${axis.label}${axis.label.endsWith('별') ? ' ' : ' · '}${metric.label}';
  static Comparison? fromId(int n) {
    final offset = n - 131;
    final size = Measure.values.length;
    if (offset < 0 || offset >= AxisKey.values.length * size) return null;
    return Comparison(
      AxisKey.values[offset ~/ size],
      Measure.values[offset % size],
    );
  }
}

num? evaluate(Measure metric, List<Json> rows, int total) {
  if (rows.isEmpty) return null;
  final paid = amounts(rows);
  final scores = stars(rows);
  final nonzero = paid.where((n) => n > 0).toList();
  final count = rows.length;
  int quantile(int p) => paid[(paid.length * p - 1) ~/ 100];
  num? averageOf(List<int> ns) => ns.isEmpty ? null : mean(ns);
  num? fraction(bool Function(int) test) =>
      scores.isEmpty ? null : 100 * scores.where(test).length / scores.length;
  bool has(Json r) => reviewsOf(r).isNotEmpty;
  switch (metric) {
    case Measure.total:
      return paid.isEmpty ? null : sum(paid);
    case Measure.average:
      return averageOf(paid);
    case Measure.medianCost:
      return paid.isEmpty ? null : median(paid);
    case Measure.lowest:
      return nonzero.isEmpty ? null : nonzero.reduce(math.min);
    case Measure.highest:
      return paid.isEmpty ? null : paid.reduce(math.max);
    case Measure.positiveMean:
      return averageOf(nonzero);
    case Measure.lower:
    case Measure.upper:
    case Measure.high:
    case Measure.spread:
      if (paid.isEmpty) return null;
      paid.sort();
      return switch (metric) {
        Measure.lower => quantile(25),
        Measure.upper => quantile(75),
        Measure.high => quantile(90),
        _ => quantile(75) - quantile(25),
      };
    case Measure.deviation:
      if (paid.isEmpty) return null;
      final avg = mean(paid);
      return math.sqrt(
        paid.fold<double>(0, (s, v) => s + (v - avg) * (v - avg)) / paid.length,
      );
    case Measure.share:
      return total == 0 || paid.isEmpty ? null : 100 * sum(paid) / total;
    case Measure.free:
      return paid.where((v) => v == 0).length;
    case Measure.missing:
      return count - paid.length;
    case Measure.entered:
      return 100 * paid.length / count;
    case Measure.reviews:
      return scores.length;
    case Measure.coverage:
      return 100 * rows.where(has).length / count;
    case Measure.ratingMean:
      return averageOf(scores);
    case Measure.five:
      return fraction((s) => s == 5);
    case Measure.satisfied:
      return fraction((s) => s >= 4);
    case Measure.low:
      return fraction((s) => s <= 2);
    case Measure.full:
      return 100 *
          rows.where((r) => r['paidKrw'] != null && has(r)).length /
          count;
    case Measure.noReview:
      return count - rows.where(has).length;
    case Measure.multi:
      return rows.where((r) => reviewsOf(r).length > 1).length;
    case Measure.unique:
      return rows.expand(reviewsOf).map(menuKey).toSet().length;
    case Measure.density:
      return scores.length / count;
    case Measure.repeatMenu:
      final seen = <String>{}, repeated = <String>{};
      for (final v in rows) {
        for (final k in reviewsOf(v).map(menuKey).toSet()) {
          if (!seen.add(k)) repeated.add(k);
        }
      }
      return repeated.length;
    case Measure.happyCost:
      return averageOf(
        amounts(rows.where((r) => has(r) && mean(stars([r])) >= 4)),
      );
    case Measure.ratingSpread:
      return scores.length < 2
          ? null
          : scores.reduce(math.max) - scores.reduce(math.min);
  }
}

typedef ComparisonRow = ({String label, List<Json> rows, num? value});

class Breakdown {
  Breakdown(this.data, this.saved);
  final ActivityData data;
  final Set<String> saved;
  late final total = sum(amounts(data.rows));
  late final _days = data.days.keys.toList()..sort();
  late final _byMonth = group(
    data.days.keys.map((d) => data.days[d]!.first),
    (r) => dayOf(r).substring(0, 7),
  );
  late final _byWeek = group(
    data.days.keys.map((d) => data.days[d]!.first),
    (r) => weekKey(dayOf(r)),
  );
  late final _dates = {
    for (final e in data.stores.entries)
      e.key: (e.value.map(dayOf).toSet().toList()..sort()),
  };
  late final _activeMonths = {
    for (final e in _dates.entries)
      e.key: e.value.map((s) => s.substring(0, 7)).toSet().length,
  };
  late final _habits = {
    for (final e in _dates.entries)
      e.key: e.value.map((d) => utcDay(d).weekday > 5).toSet(),
  };
  late final _runs = {
    for (final run in runs(_days))
      for (int i = 0; i < run.length; i++)
        iso(run.start.add(Duration(days: i))): run,
  };
  late final _variety = data.days.map(
    (date, rows) => MapEntry(date, rows.map(storeOf).toSet().length),
  );
  late final _novelty = data.days.map(
    (date, rows) => MapEntry(
      date,
      rows.map((r) => _dates[storeOf(r)]!.first == date).toSet(),
    ),
  );
  late final _weekOrder = {
    for (final week in _byWeek.values)
      for (final (i, row) in week.reversed.indexed) dayOf(row): i + 1,
  };
  late final _storeNames = _distinctNames();
  Map<String, String> _distinctNames() {
    final labels = <String, String>{};
    final used = <String>{};
    for (final id in data.stores.keys.toList()..sort()) {
      final name = storeLabel(data.stores[id]!);
      var label = name, n = 1;
      while (!used.add(label)) {
        label = '$name (${++n})';
      }
      labels[id] = label;
    }
    return labels;
  }

  String interval(int n) => n == 0
      ? '당일'
      : n == 1
      ? '1일'
      : n <= 3
      ? '2~3일'
      : n <= 7
      ? '4~7일'
      : n <= 14
      ? '8~14일'
      : n <= 30
      ? '15~30일'
      : '31일 이상';
  String bucket(AxisKey key, Json row) {
    final id = storeOf(row), date = dayOf(row);
    final d = utcDay(date), m = d.month;
    final ds = _dates[id]!;
    final first = ds.first;
    String times(int n, String unit) => n < 5 ? '$n$unit' : '5$unit 이상';
    switch (key) {
      case AxisKey.month:
        return ym(d);
      case AxisKey.quarter:
        return '${d.year}년 ${(m - 1) ~/ 3 + 1}분기';
      case AxisKey.season:
        return ['겨울', '봄', '여름', '가을'][m % 12 ~/ 3];
      case AxisKey.week:
        return '${weekKey(date)} 주';
      case AxisKey.weekday:
        return '${weekdays[d.weekday - 1]}요일';
      case AxisKey.weekend:
        return d.weekday > 5 ? '주말' : '평일';
      case AxisKey.third:
        return d.day <= 10
            ? '월초'
            : d.day <= 20
            ? '중순'
            : '월말';
      case AxisKey.day:
        return '${d.day}일';
      case AxisKey.weekOfMonth:
        return '${(d.day - 1) ~/ 7 + 1}주차';
      case AxisKey.closing:
        final n = DateTime.utc(d.year, m + 1, 0).day - d.day;
        return n == 0
            ? '마지막 날'
            : n < 7
            ? '마지막 주 중 6일'
            : n < 14
            ? '마지막 주 직전 7일'
            : '그 이전';
      case AxisKey.store:
        return _storeNames[id]!;
      case AxisKey.favorite:
        return saved.contains(id) ? '즐겨찾기' : '그 외 식당';
      case AxisKey.loyalty:
        return times(data.stores[id]!.length, '회');
      case AxisKey.activeMonths:
        return times(_activeMonths[id]!, '개월');
      case AxisKey.tenure:
        return interval(utcDay(ds.last).difference(utcDay(first)).inDays);
      case AxisKey.returning:
        return first == date ? '첫 방문일' : '재방문일';
      case AxisKey.ordinal:
        return times(ds.indexOf(date) + 1, '번째');
      case AxisKey.returnGap:
        final i = ds.indexOf(date);
        return i == 0
            ? '첫 방문일'
            : interval(d.difference(utcDay(ds[i - 1])).inDays);
      case AxisKey.sinceFirst:
        return interval(d.difference(utcDay(first)).inDays);
      case AxisKey.storeHabit:
        final habit = _habits[id]!;
        return habit.length > 1
            ? '평일과 주말 모두'
            : habit.first
            ? '주말만'
            : '평일만';
      case AxisKey.daily:
        return times(data.days[date]!.length, '회');
      case AxisKey.variety:
        return times(_variety[date]!, '곳');
      case AxisKey.weekly:
        return '${_byWeek[weekKey(date)]!.length}일';
      case AxisKey.monthly:
        return '${_byMonth[ym(d)]!.length}일';
      case AxisKey.gap:
        final i = _days.indexOf(date);
        return i == 0
            ? '첫 기록일'
            : interval(d.difference(utcDay(_days[i - 1])).inDays);
      case AxisKey.streak:
        return interval(d.difference(_runs[date]!.start).inDays + 1);
      case AxisKey.weekIndex:
        return '${_weekOrder[date]}번째';
      case AxisKey.novelty:
        final types = _novelty[date]!;
        return types.length > 1
            ? '첫 방문과 재방문 모두'
            : types.first
            ? '첫 방문만'
            : '재방문만';
      case AxisKey.half:
        final n = d.difference(data.start).inDays * 2 + 1;
        return n == data.dates.length
            ? '가운데 날'
            : n < data.dates.length
            ? '전반'
            : '후반';
      case AxisKey.chain:
        return interval(_runs[date]!.length);
    }
  }

  List<ComparisonRow> calculate(Comparison c) {
    final groups = group(data.rows, (r) => bucket(c.axis, r));
    return [
      for (final e in groups.entries)
        (
          label: e.key,
          rows: e.value,
          value: evaluate(c.metric, e.value, total),
        ),
    ];
  }
}
