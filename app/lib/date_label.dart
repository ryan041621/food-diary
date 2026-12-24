import 'diary_api.dart';

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// '2026-12-17' → '12월 17일 (목)'. The year appears only when it is not this year.
String dayLabel(String day, {DateTime? now}) {
  final date = DateTime.tryParse(day);
  if (date == null) return day;
  final year = koreanDate(now ?? DateTime.now()).substring(0, 4);
  return '${day.startsWith(year) ? '' : '${date.year}년 '}'
      '${date.month}월 ${date.day}일 (${_weekdays[date.weekday - 1]})';
}

/// 오늘·어제·N일 전 within a week, otherwise the usual date.
String recentLabel(String day, {DateTime? now}) {
  final date = DateTime.tryParse(day);
  if (date == null) return day;
  final today = DateTime.parse(koreanDate(now ?? DateTime.now()));
  return switch ((today.difference(date).inHours / 24).round()) {
    0 => '오늘',
    1 => '어제',
    final n when n > 1 && n < 7 => '$n일 전',
    _ => dayLabel(day, now: now),
  };
}

/// '2026-12' → '2026년 12월'.
String monthLabel(String month) {
  final date = DateTime.tryParse('$month-01');
  return date == null ? month : '${date.year}년 ${date.month}월';
}

/// Rewrites every stored date and month inside a sentence for reading.
String friendlyDates(String text) => text
    .replaceAllMapped(RegExp(r'\d{4}-\d{2}-\d{2}'), (m) => dayLabel(m[0]!))
    .replaceAllMapped(RegExp(r'\b\d{4}-\d{2}\b'), (m) => monthLabel(m[0]!));
