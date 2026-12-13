import 'package:material_ui/material_ui.dart';

import 'diary_style.dart';

enum DiarySection {
  home('홈', Icons.home_outlined, Icons.home),
  calendar('방문 달력', Icons.calendar_today_outlined, Icons.calendar_today),
  favorites('즐겨찾기', Icons.star_border, Icons.star),
  summary('나의 식생활', Icons.bar_chart_outlined, Icons.bar_chart);

  const DiarySection(this.label, this.icon, this.active);
  final String label;
  final IconData icon, active;
}

class DiaryNavigation extends StatelessWidget {
  const DiaryNavigation({
    super.key,
    required this.current,
    required this.onSelect,
    this.record,
  });
  final DiarySection current;
  final ValueChanged<DiarySection>? onSelect;
  final VoidCallback? record;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    elevation: 4,
    child: SafeArea(
      top: false,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Row(
            children: [
              for (final section in DiarySection.values) ...[
                if (section == DiarySection.favorites && record != null)
                  item('기록하기', Icons.add, false, record!, primary: true),
                item(
                  section.label,
                  section == current ? section.active : section.icon,
                  section == current,
                  () => onSelect?.call(section),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  Widget item(
    String label,
    IconData icon,
    bool selected,
    VoidCallback action, {
    bool primary = false,
  }) {
    final color = selected ? forest : muted;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          onTap: onSelect == null ? null : action,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 46,
                  height: 28,
                  decoration: BoxDecoration(
                    color: primary
                        ? forest
                        : selected
                        ? mint
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    icon,
                    size: 22,
                    color: primary ? Colors.white : color,
                  ),
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      color: color,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
