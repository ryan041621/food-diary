import 'date_label.dart';

String won(int amount) {
  final digits = amount.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );
  return '${digits}원';
}

String displayStoreName(String? name) {
  final text = name?.trim().replaceAll(RegExp(r'\s+'), ' ') ?? '';
  return text.isEmpty ? '식당' : text;
}

String paymentLabel(int? amount) => amount == null ? '결제액 미입력' : won(amount);

String visitLabel(String? name, String date) =>
    '${displayStoreName(name)} · ${dayLabel(date)}';
