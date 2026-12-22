import 'diary_api.dart';
import 'won.dart';

String iso(DateTime d) => d.toIso8601String().substring(0, 10);
String ym(DateTime d) => iso(d).substring(0, 7);
DateTime utcDay(String day) => DateTime.parse('${day}T00:00:00Z');
String dayOf(Json r) => r['recordedDate'] as String;
String storeOf(Json r) => r['storeId'] as String;
List<Json> reviewsOf(Json r) => objects(r['reviews'] ?? []);
String menuKey(Json r) => (r['menuName'] as String).trim().toLowerCase();
List<int> amounts(Iterable<Json> rows) =>
    rows.map((r) => r['paidKrw']).whereType<int>().toList();
List<int> stars(Iterable<Json> rows) =>
    rows.expand(reviewsOf).map((r) => r['stars'] as int).toList();
int sum(Iterable<int> xs) => xs.fold(0, (a, b) => a + b);
double mean(List<int> xs) => sum(xs) / xs.length;
double median(List<int> xs) {
  final sorted = xs.toList()..sort();
  return (sorted[(xs.length - 1) ~/ 2] + sorted[xs.length ~/ 2]) / 2;
}

Map<String, List<Json>> group(Iterable<Json> rows, String Function(Json) key) {
  final out = <String, List<Json>>{};
  for (final r in rows) {
    (out[key(r)] ??= []).add(r);
  }
  return out;
}

typedef Run = ({DateTime start, DateTime end, int length});
List<Run> runs(Iterable<String> dates) {
  final sorted = dates.toSet().toList()..sort();
  final result = <Run>[];
  for (final day in sorted) {
    final d = utcDay(day);
    final last = result.lastOrNull;
    if (last != null && d.difference(last.end).inDays == 1) {
      result[result.length - 1] = (
        start: last.start,
        end: d,
        length: last.length + 1,
      );
    } else {
      result.add((start: d, end: d, length: 1));
    }
  }
  return result;
}

class ActivityData {
  ActivityData(this.start, this.end, List<Json> visits)
    : rows =
          visits
              .where(
                (r) =>
                    dayOf(r).compareTo(iso(start)) >= 0 &&
                    dayOf(r).compareTo(iso(end)) <= 0,
              )
              .toList()
            ..sort((a, b) => dayOf(b).compareTo(dayOf(a)));
  final DateTime start, end;
  final List<Json> rows;
  late final days = group(rows, dayOf);
  late final stores = group(rows, storeOf);
  late final dates = List.generate(
    end.difference(start).inDays + 1,
    (i) => start.add(Duration(days: i)),
  );
  late final Map<String, List<Json>> menus = _menus();
  Map<String, List<Json>> _menus() {
    final result = <String, List<Json>>{};
    for (final row in rows) {
      for (final key in reviewsOf(row).map(menuKey).toSet()) {
        (result[key] ??= []).add(row);
      }
    }
    return result;
  }

  List<Run> streaks(int mode) => runs(
    days.keys.where((d) {
      final visits = days[d]!;
      return switch (mode) {
        1 => visits.any((r) => reviewsOf(r).isNotEmpty),
        2 => visits.every((r) => r['paidKrw'] != null),
        3 => visits.every(
          (r) => r['paidKrw'] != null && reviewsOf(r).isNotEmpty,
        ),
        _ => true,
      };
    }),
  );
}

class Finding {
  Finding(this.name, this.value, this.rows, [this.score = 0]);
  final String name, value;
  final List<Json> rows;
  final num score;
}

class Report {
  Report(this.title, this.hint, this.calculate);
  final String title, hint;
  final List<Finding> Function() calculate;
}

const topics = ['지출 분석', '식당 탐색', '메뉴 탐색', '방문 패턴', '기록 점검', '기간 비교'];
const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
String weekKey(String date) {
  final d = utcDay(date);
  return iso(d.subtract(Duration(days: d.weekday - 1)));
}

List<Finding> order(Iterable<Finding> items, {bool ascending = false}) {
  return items.toList()..sort((a, b) {
    final n = ascending
        ? a.score.compareTo(b.score)
        : b.score.compareTo(a.score);
    return n != 0 ? n : a.name.compareTo(b.name);
  });
}

String rating(num x) => '★ ${x.toStringAsFixed(1)}';
String pct(int n, int total) => '${(100 * n / total).toStringAsFixed(1)}%';
String spend(List<Json> rows) =>
    amounts(rows).isEmpty ? '금액 없음' : won(sum(amounts(rows)));
String storeLabel(List<Json> rows) => rows.first['storeName'] as String;
String summary(List<Json> rows) => '${rows.length}건 · ${spend(rows)}';
int span(List<Json> rows) =>
    utcDay(dayOf(rows.first)).difference(utcDay(dayOf(rows.last))).inDays;
String visitTitle(Json r) => '${dayOf(r)} · ${r["storeName"]}';
List<Finding> individual(Iterable<Json> rows) => [
  for (final r in rows)
    Finding(visitTitle(r), spend([r]), [r], r['paidKrw'] as int? ?? 0),
];

List<Report> reports(ActivityData data, Set<String> saved) {
  final rows = data.rows,
      stores = data.stores,
      days = data.days,
      menus = data.menus;
  final paid = rows.where((r) => r['paidKrw'] != null).toList();
  final total = sum(amounts(paid));
  final byWeek = group(rows, (r) => weekKey(dayOf(r)));
  int weekday(Json r) => utcDay(dayOf(r)).weekday;
  final byWeekday = group(rows, (r) => weekdays[weekday(r) - 1]);
  String label(String key) =>
      reviewsOf(menus[key]!.first)
              .firstWhere((r) => menuKey(r) == key)['menuName']
          as String;
  List<int> scores(String key, List<Json> rs) => rs
      .expand(reviewsOf)
      .where((r) => menuKey(r) == key)
      .map((r) => r['stars'] as int)
      .toList();
  List<Finding> perStore(
    bool Function(List<Json>) include,
    String Function(List<Json>) format,
    num Function(List<Json>) value,
  ) => order([
    for (final rs in stores.values)
      if (include(rs)) Finding(storeLabel(rs), format(rs), rs, value(rs)),
  ]);
  List<Finding> perMenu(
    bool Function(List<Json>, List<int>) include,
    String Function(List<Json>, List<int>) format,
    num Function(List<Json>, List<int>) value,
  ) {
    final out = <Finding>[];
    menus.forEach((k, rs) {
      final s = scores(k, rs);
      if (include(rs, s))
        out.add(Finding(label(k), format(rs, s), rs, value(rs, s)));
    });
    return order(out);
  }

  Set<String> dishes(List<Json> rs) =>
      rs.expand(reviewsOf).map(menuKey).toSet();
  bool rated(Json r) => reviewsOf(r).isNotEmpty;
  int gap(List<Json> rs) => data.end.difference(utcDay(dayOf(rs.first))).inDays;
  List<Finding> grouped(
    Map<String, List<Json>> groups,
    bool Function(List<Json>) include,
    num Function(List<Json>) value,
    String Function(List<Json>) format,
  ) => order([
    for (final e in groups.entries)
      if (include(e.value))
        Finding(e.key, format(e.value), e.value, value(e.value)),
  ]);
  final half = data.dates.length ~/ 2;
  final left = rows
      .where((r) => utcDay(dayOf(r)).difference(data.start).inDays < half)
      .toList();
  final right = rows
      .where((r) => data.end.difference(utcDay(dayOf(r))).inDays < half)
      .toList();
  Report compare(
    String title,
    num? Function(List<Json>) calc,
    String Function(num) format,
  ) => Report(title, '앞뒤 각 $half일 비교 · 홀수 기간은 가운데 하루 제외', () {
    if (half == 0) return [];
    final a = calc(left), b = calc(right);
    final change = a == null || b == null
        ? '비교 불가'
        : a == b
        ? '동일'
        : '${format((b - a).abs())}${title.endsWith("률 변화") ? "p" : ""} ${b > a ? "증가" : "감소"}';
    return [
      Finding(
        '앞 $half일 · ${iso(data.start)}부터',
        a == null ? '자료 없음' : format(a),
        left,
      ),
      Finding(
        '뒤 $half일 · ${iso(data.end)}까지',
        b == null ? '자료 없음' : '${format(b)} · $change',
        right,
      ),
    ];
  });
  String money(num n) => won(n.round());
  String count(num n) => n.toString();
  return [
    Report(
      '지출이 큰 날',
      '입력한 결제액의 날짜별 합계',
      () => grouped(
        days,
        (rs) => amounts(rs).isNotEmpty,
        (rs) => sum(amounts(rs)),
        summary,
      ),
    ),
    Report('한 끼 결제 순위', '결제액이 큰 방문부터', () => order(individual(paid))),
    Report(
      '가벼운 한 끼',
      '0원을 제외한 저렴한 방문부터',
      () => order(
        individual(paid.where((r) => r['paidKrw'] > 0)),
        ascending: true,
      ),
    ),
    Report(
      '가격대별 분포',
      '1만원 미만부터 5만원 이상까지',
      () => grouped(
        group(paid, (r) {
          final p = r['paidKrw'] as int;
          return p == 0
              ? '0원'
              : p < 10000
              ? '1~9,999원'
              : p < 20000
              ? '1만원대'
              : p < 30000
              ? '2만원대'
              : p < 50000
              ? '3~5만원 미만'
              : '5만원 이상';
        }),
        (rs) => true,
        (rs) => rs.length,
        summary,
      ),
    ),
    Report('평소보다 큰 결제', '입력 금액 중앙값의 두 배를 넘는 방문', () {
      if (paid.isEmpty) return [];
      final mid = median(amounts(paid));
      return [
        Finding('기준 중앙값', money(mid), paid),
        ...order(individual(paid.where((r) => r['paidKrw'] > mid * 2))),
      ];
    }),
    Report(
      '식당별 지출 비중',
      '입력한 총액에서 차지하는 비율',
      () => total == 0
          ? []
          : perStore(
              (rs) => amounts(rs).isNotEmpty,
              (rs) => '${spend(rs)} · ${pct(sum(amounts(rs)), total)}',
              (rs) => sum(amounts(rs)),
            ),
    ),
    Report(
      '요일별 평균 결제',
      '금액이 입력된 방문 기준',
      () => grouped(
        byWeekday,
        (rs) => amounts(rs).isNotEmpty,
        (rs) => mean(amounts(rs)),
        (rs) => money(mean(amounts(rs))),
      ),
    ),
    Report(
      '주간 지출 장부',
      '월요일 시작 · 선택한 기간만 합산',
      () => grouped(byWeek, (rs) => true, (rs) => sum(amounts(rs)), summary),
    ),
    Report(
      '재방문 지출',
      '기간 내 각 식당의 첫 방문일 이후 지출',
      () =>
          perStore(
                (rs) => span(rs) > 0,
                (rs) => summary(
                  rs.where((r) => dayOf(r) != dayOf(rs.last)).toList(),
                ),
                (rs) =>
                    sum(amounts(rs.where((r) => dayOf(r) != dayOf(rs.last)))),
              )
              .map(
                (f) => Finding(
                  f.name,
                  f.value,
                  f.rows.where((r) => dayOf(r) != dayOf(f.rows.last)).toList(),
                  f.score,
                ),
              )
              .toList(),
    ),
    Report(
      '별점대별 지출',
      '방문별 평균 별점의 정수 구간 · 결제액은 한 번만',
      () => grouped(
        group(paid.where(rated), (r) => '★ ${mean(stars([r])).floor()}점대'),
        (rs) => true,
        (rs) => mean(amounts(rs)),
        (rs) => '평균 ${money(mean(amounts(rs)))} · ${rs.length}건',
      ),
    ),
    Report(
      '단골 주기',
      '서로 다른 방문일 사이의 평균 간격',
      () => perStore(
        (rs) => span(rs) > 0,
        (rs) =>
            '${(span(rs) / (group(rs, dayOf).length - 1)).toStringAsFixed(1)}일 간격',
        (rs) => -(span(rs) / (group(rs, dayOf).length - 1)),
      ),
    ),
    Report(
      '오랜만에 갈 곳',
      '두 번 이상 간 식당의 마지막 방문부터 기간 끝까지',
      () => perStore((rs) => rs.length > 1, (rs) => '${gap(rs)}일 경과', gap),
    ),
    Report(
      '한 번 간 맛집',
      '한 번 방문하고 평균 4점 이상 준 곳',
      () => perStore(
        (rs) => rs.length == 1 && stars(rs).isNotEmpty && mean(stars(rs)) >= 4,
        (rs) => rating(mean(stars(rs))),
        (rs) => mean(stars(rs)),
      ),
    ),
    Report(
      '메뉴를 다양하게 먹은 곳',
      '서로 다른 메뉴를 두 종류 이상 평가한 식당',
      () => perStore(
        (rs) => dishes(rs).length >= 2,
        (rs) => '${dishes(rs).length}종',
        (rs) => dishes(rs).length,
      ),
    ),
    Report(
      '식당별 평균 결제',
      '금액 미입력을 제외한 식당별 객단가',
      () => perStore(
        (rs) => amounts(rs).isNotEmpty,
        (rs) => money(mean(amounts(rs))),
        (rs) => mean(amounts(rs)),
      ),
    ),
    Report(
      '꾸준히 만족한 식당',
      '서로 다른 방문에서 두 번 이상 평가하고 모두 4점 이상',
      () => perStore(
        (rs) => rs.where(rated).length >= 2 && stars(rs).every((s) => s >= 4),
        (rs) => rating(mean(stars(rs))),
        (rs) => rs.where(rated).length,
      ),
    ),
    Report(
      '즐겨찾기 후보',
      '별점 5점을 주고 아직 별표를 누르지 않은 식당',
      () => perStore(
        (rs) => !saved.contains(storeOf(rs.first)) && stars(rs).contains(5),
        summary,
        (rs) => rs.length,
      ),
    ),
    Report(
      '즐겨찾기 이용 내역',
      '별표한 식당에서 기록한 방문과 지출',
      () => perStore(
        (rs) => saved.contains(storeOf(rs.first)),
        summary,
        (rs) => sum(amounts(rs)),
      ),
    ),
    Report(
      '주말 단골',
      '토·일요일에만 두 번 이상 방문한 곳',
      () => perStore(
        (rs) => rs.length >= 2 && rs.every((r) => weekday(r) > 5),
        summary,
        (rs) => rs.length,
      ),
    ),
    Report('식당별 평가 변화', '첫 평가일과 마지막 평가일의 평균 별점 비교', () {
      final out = <Finding>[];
      for (final rs in stores.values) {
        final dates = group(rs.where(rated), dayOf);
        if (dates.length < 2) continue;
        final a = mean(stars(dates.values.last)),
            b = mean(stars(dates.values.first));
        out.add(
          Finding(storeLabel(rs), '${rating(a)} → ${rating(b)}', rs, b - a),
        );
      }
      return order(out);
    }),
    Report('같은 메뉴 맛집 비교', '여러 식당에서 먹은 같은 메뉴의 식당별 평균', () {
      final out = <Finding>[];
      for (final k in menus.keys) {
        final places = group(menus[k]!, storeOf);
        if (places.length < 2) continue;
        for (final rs in places.values) {
          final s = scores(k, rs);
          out.add(
            Finding(
              '${label(k)} · ${storeLabel(rs)}',
              rating(mean(s)),
              rs,
              mean(s),
            ),
          );
        }
      }
      return out;
    }),
    Report('함께 먹은 메뉴', '한 방문에서 함께 평가한 메뉴 조합', () {
      final pairs = <String, List<Json>>{};
      for (final r in rows) {
        final keys = dishes([r]).toList()..sort();
        for (int i = 0; i < keys.length; i++) {
          for (final k in keys.skip(i + 1)) {
            (pairs['${label(keys[i])} + ${label(k)}'] ??= []).add(r);
          }
        }
      }
      return grouped(
        pairs,
        (rs) => true,
        (rs) => rs.length,
        (rs) => '${rs.length}회',
      );
    }),
    Report(
      '다시 먹고 싶은 한 접시',
      '한 방문에서만 평가하고 5점을 준 메뉴',
      () => perMenu(
        (rs, s) => rs.length == 1 && mean(s) == 5,
        (rs, s) => storeLabel(rs),
        (rs, s) => -gap(rs),
      ),
    ),
    Report(
      '꾸준히 찾은 메뉴',
      '둘 이상의 주에 걸쳐 먹은 메뉴',
      () => perMenu(
        (rs, s) => group(rs, (r) => weekKey(dayOf(r))).length > 1,
        (rs, s) => '${group(rs, (r) => weekKey(dayOf(r))).length}주',
        (rs, s) => rs.length,
      ),
    ),
    Report('별점 편차가 큰 메뉴', '최고점과 최저점이 2점 이상 차이 나는 메뉴', () {
      int diff(List<int> s) =>
          s.reduce((a, b) => a > b ? a : b) - s.reduce((a, b) => a < b ? a : b);
      return perMenu(
        (rs, s) => diff(s) >= 2,
        (rs, s) => '${diff(s)}점 차이',
        (rs, s) => diff(s),
      );
    }),
    Report(
      '오래 쉬었던 메뉴',
      '마지막 기록이 기간 끝에서 14일 이상 지난 메뉴',
      () => perMenu(
        (rs, s) => gap(rs) >= 14,
        (rs, s) => '${gap(rs)}일 경과',
        (rs, s) => gap(rs),
      ),
    ),
    Report(
      '평일에만 먹은 메뉴',
      '평일 방문에만 등장한 메뉴',
      () => perMenu(
        (rs, s) => rs.every((r) => weekday(r) <= 5),
        (rs, s) => '${rs.length}회',
        (rs, s) => rs.length,
      ),
    ),
    Report(
      '주말에만 먹은 메뉴',
      '토·일 방문에만 등장한 메뉴',
      () => perMenu(
        (rs, s) => rs.every((r) => weekday(r) > 5),
        (rs, s) => '${rs.length}회',
        (rs, s) => rs.length,
      ),
    ),
    Report('메뉴별 평가 변화', '가장 오래된 평가일과 최근 평가일 비교', () {
      final out = <Finding>[];
      for (final k in menus.keys) {
        final rs = menus[k]!, dates = group(rs, dayOf);
        if (dates.length < 2) continue;
        final a = mean(scores(k, dates.values.last)),
            b = mean(scores(k, dates.values.first));
        out.add(Finding(label(k), '${rating(a)} → ${rating(b)}', rs, b - a));
      }
      return order(out);
    }),
    Report('메뉴별 방문 비용', '이 메뉴만 리뷰한 방문의 평균 결제액 · 메뉴 가격과 다를 수 있어요', () {
      final out = <Finding>[];
      for (final k in menus.keys) {
        final rs = menus[k]!
            .where((r) => dishes([r]).length == 1 && r['paidKrw'] != null)
            .toList();
        if (rs.isNotEmpty)
          out.add(
            Finding(label(k), money(mean(amounts(rs))), rs, mean(amounts(rs))),
          );
      }
      return order(out);
    }),
    Report(
      '식당을 여러 곳 간 날',
      '하루에 방문한 서로 다른 식당 수',
      () => grouped(
        days,
        (rs) => group(rs, storeOf).length > 1,
        (rs) => group(rs, storeOf).length,
        (rs) => '${group(rs, storeOf).length}곳',
      ),
    ),
    Report(
      '주별 기록 밀도',
      '주마다 기록한 날짜 수와 방문 수',
      () => grouped(
        byWeek,
        (rs) => true,
        (rs) => group(rs, dayOf).length,
        (rs) => '${group(rs, dayOf).length}일 · ${rs.length}회',
      ),
    ),
    Report(
      '요일별 메뉴 다양성',
      '요일별로 경험한 서로 다른 메뉴 수',
      () => grouped(
        byWeekday,
        (rs) => dishes(rs).isNotEmpty,
        (rs) => dishes(rs).length,
        (rs) => '${dishes(rs).length}종',
      ),
    ),
    Report(
      '신규 식당 탐방일',
      '기간 내 각 식당이 처음 등장한 날',
      () => grouped(
        group(stores.values.map((rs) => rs.last), dayOf),
        (rs) => true,
        (rs) => rs.length,
        (rs) => '${rs.length}곳',
      ),
    ),
    Report('다음 날 재방문', '이틀 연속 방문한 식당의 두 번째 날 기록', () {
      final hits = <Json>[];
      for (final rs in stores.values) {
        final dates = group(rs, dayOf);
        hits.addAll(
          rs.where(
            (r) => dates.containsKey(
              iso(utcDay(dayOf(r)).subtract(const Duration(days: 1))),
            ),
          ),
        );
      }
      return individual(hits);
    }),
    Report(
      '평일과 주말 비교',
      '방문한 날짜당 평균 방문 횟수',
      () => grouped(
        group(rows, (r) => weekday(r) > 5 ? '주말' : '평일'),
        (rs) => true,
        (rs) => rs.length / group(rs, dayOf).length,
        (rs) =>
            '하루 ${(rs.length / group(rs, dayOf).length).toStringAsFixed(1)}회',
      ),
    ),
    Report(
      '월초·중순·월말',
      '1~10일, 11~20일, 21일 이후 방문과 지출',
      () => grouped(
        group(
          rows,
          (r) => utcDay(dayOf(r)).day <= 10
              ? '월초'
              : utcDay(dayOf(r)).day <= 20
              ? '중순'
              : '월말',
        ),
        (rs) => true,
        (rs) => rs.length,
        summary,
      ),
    ),
    Report(
      '요일별 만족도',
      '요일별 리뷰 평균 별점',
      () => grouped(
        byWeekday,
        (rs) => stars(rs).isNotEmpty,
        (rs) => mean(stars(rs)),
        (rs) => rating(mean(stars(rs))),
      ),
    ),
    Report('기록 공백 후 첫 방문', '이전 기록과 7일 이상 떨어진 다음 방문', () {
      final dates = days.keys.toList()..sort();
      return [
        for (int i = 1; i < dates.length; i++)
          if (utcDay(dates[i]).difference(utcDay(dates[i - 1])).inDays >= 7)
            Finding(
              dates[i],
              '${utcDay(dates[i]).difference(utcDay(dates[i - 1])).inDays}일 만에 기록',
              days[dates[i]]!,
            ),
      ];
    }),
    Report(
      '여러 메뉴를 맛본 날',
      '서로 다른 메뉴 3개 이상을 평가한 날짜',
      () => grouped(
        days,
        (rs) => dishes(rs).length >= 3,
        (rs) => dishes(rs).length,
        (rs) => '${dishes(rs).length}종',
      ),
    ),
    Report(
      '중복 의심 방문',
      '식당·방문일·입력 금액이 같은 기록 · 자동 삭제 없음',
      () => grouped(
        group(paid, (r) => '${dayOf(r)} ${storeOf(r)} ${r["paidKrw"]}'),
        (rs) => rs.length > 1,
        (rs) => rs.length,
        summary,
      ).map((f) => Finding(visitTitle(f.rows.first), f.value, f.rows)).toList(),
    ),
    Report(
      '같은 날 같은 식당 재방문',
      '금액과 관계없이 같은 날 여러 차례 간 식당',
      () => grouped(
        group(rows, (r) => '${dayOf(r)} ${storeOf(r)}'),
        (rs) => rs.length > 1,
        (rs) => rs.length,
        summary,
      ).map((f) => Finding(visitTitle(f.rows.first), f.value, f.rows)).toList(),
    ),
    Report(
      '0원 기록 점검',
      '미입력과 구분한 0원 방문',
      () => individual(paid.where((r) => r['paidKrw'] == 0)),
    ),
    Report(
      '사진은 있지만 금액이 없는 방문',
      '리뷰를 남기고 지출을 입력하지 않은 기록',
      () => individual(rows.where((r) => rated(r) && r['paidKrw'] == null)),
    ),
    Report(
      '결제 후 리뷰 대기',
      '결제액을 입력한 방문 중 리뷰가 없는 기록',
      () => order(individual(paid.where((r) => !rated(r)))),
    ),
    Report(
      '반복해서 빠진 결제액',
      '같은 식당에서 두 번 이상 금액을 빠뜨린 경우',
      () => grouped(
        group(rows.where((r) => r['paidKrw'] == null), storeOf),
        (rs) => rs.length > 1,
        (rs) => rs.length,
        (rs) => '${rs.length}건',
      ).map((f) => Finding(storeLabel(f.rows), f.value, f.rows)).toList(),
    ),
    Report(
      '별점 재확인',
      '1~2점 리뷰가 있는 방문',
      () => individual(rows.where((r) => stars([r]).any((s) => s <= 2))),
    ),
    Report(
      '같은 메뉴 반복 평가',
      '한 방문에서 같은 이름의 메뉴를 여러 번 평가한 기록',
      () => individual(
        rows.where((r) => reviewsOf(r).length > dishes([r]).length),
      ),
    ),
    Report(
      '동명 식당 구분',
      '식당명은 같고 등록된 식당이 다른 방문 묶음',
      () => grouped(
        group(rows, (r) => r['storeName'] as String),
        (rs) => group(rs, storeOf).length > 1,
        (rs) => group(rs, storeOf).length,
        (rs) => '${group(rs, storeOf).length}곳',
      ),
    ),
    Report('하루 기록 완성도', '지출과 리뷰가 모두 있는 방문 비율이 낮은 날부터', () {
      int complete(List<Json> rs) =>
          rs.where((r) => rated(r) && r['paidKrw'] != null).length;
      return grouped(
        days,
        (rs) => true,
        (rs) => -complete(rs) / rs.length,
        (rs) => pct(complete(rs), rs.length),
      );
    }),
    compare('방문 빈도 변화', (rs) => rs.length, count),
    compare('기록일 변화', (rs) => group(rs, dayOf).length, count),
    compare('식당 다양성 변화', (rs) => group(rs, storeOf).length, count),
    compare('메뉴 다양성 변화', (rs) => dishes(rs).length, count),
    compare(
      '총 지출 변화',
      (rs) => amounts(rs).isEmpty ? null : sum(amounts(rs)),
      money,
    ),
    compare(
      '결제 중앙값 변화',
      (rs) => amounts(rs).isEmpty ? null : median(amounts(rs)),
      money,
    ),
    compare(
      '리뷰 만족도 변화',
      (rs) => stars(rs).isEmpty ? null : mean(stars(rs)),
      (n) => '${n.toStringAsFixed(2)}점',
    ),
    compare(
      '리뷰 작성률 변화',
      (rs) => rs.isEmpty ? null : 100 * rs.where(rated).length / rs.length,
      (n) => '${n.toStringAsFixed(1)}%',
    ),
    compare(
      '결제 입력률 변화',
      (rs) => rs.isEmpty ? null : 100 * amounts(rs).length / rs.length,
      (n) => '${n.toStringAsFixed(1)}%',
    ),
    compare(
      '기간 내 재방문 식당 변화',
      (rs) => group(rs, storeOf).values.where((v) => v.length >= 2).length,
      count,
    ),
  ];
}
