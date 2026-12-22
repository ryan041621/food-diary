import 'date_label.dart';
import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'csv_stub.dart' if (dart.library.js_interop) 'csv_web.dart';

String csvCell(String text) {
  // Quoting alone does not prevent spreadsheet formula evaluation.
  final value =
      RegExp(r'^[\s\x00-\x1f\u200b-\u200f\ufeff]*[=+@\-＝＋＠－]').hasMatch(text)
      ? "'$text"
      : text;
  return '"${value.replaceAll('"', '""')}"';
}

String visitCsv(List<Json> visits) {
  final output = StringBuffer('\ufeff방문일,식당명,결제액(원),리뷰 수,메뉴 및 별점\r\n');
  for (final v in visits) {
    final reviews = objects(v['reviews'] ?? []);
    final menus = reviews
        .map((r) => "${r['menuName']} (★${r['stars']})")
        .join(' / ');
    output.write(
      [
        csvCell(v['recordedDate'] as String),
        csvCell(v['storeName'] as String),
        (v['paidKrw'] as int?)?.toString() ?? '',
        reviews.length,
        csvCell(menus),
      ].join(','),
    );
    output.write('\r\n');
  }
  return output.toString();
}

class ExportVisits extends StatelessWidget {
  const ExportVisits({super.key, required this.month, required this.rows});
  final String month;
  final List<Json> rows;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.download_outlined),
    label: const Text('CSV 저장'),
    onPressed: rows.isEmpty
        ? null
        : () => showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              scrollable: true,
              title: Text('${friendlyDates(month)} · 방문 ${rows.length}건'),
              content: const Text(
                '현재 검색 결과의 방문일, 식당명, 결제액, 리뷰 수, 메뉴와 별점을 이 기기에 저장해요. 사진과 메모는 포함하지 않아요. 공용 기기에서는 파일 관리에 주의해 주세요.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('취소'),
                ),
                FilledButton(
                  onPressed: () {
                    try {
                      downloadCsv('food-diary-$month.csv', visitCsv(rows));
                    } catch (_) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('웹 브라우저의 다운로드 설정을 확인해 주세요.'),
                        ),
                      );
                    }
                    Navigator.pop(ctx);
                  },
                  child: const Text('내려받기'),
                ),
              ],
            ),
          ),
  );
}
