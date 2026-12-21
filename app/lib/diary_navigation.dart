import 'package:material_ui/material_ui.dart';

import 'diary_style.dart';
import 'diary_api.dart';
import 'leave_guard.dart';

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
  final DiarySection? current;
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

class VisitAccess {
  const VisitAccess({
    required this.api,
    required this.months,
    required this.saved,
    required this.favorite,
    required this.draft,
    required this.prepare,
    required this.hideCosts,
  });
  final DiaryApi api;
  final List<String> Function() months;
  final bool Function(String) saved;
  final Future<void> Function(String, bool) favorite;
  final String? Function() draft;
  final ValueChanged<Json> prepare;
  final bool Function() hideCosts;

  static VisitAccess? of(BuildContext context, DiaryApi api) {
    final owner = DiaryDestinations.of(context);
    if (owner == null ||
        !owner.available() ||
        !identical(owner.access?.api, api))
      return null;
    return owner.access;
  }
}

// Pushed routes are siblings of the home page. Scope the callbacks to their
// Navigator so a guest or a separate app instance cannot inherit a session.
class DiaryDestinations {
  static final _owners = Expando<DiaryDestinations>();
  final bool Function() available;
  final void Function(DiarySection?) open;
  final _pages = <_DetailNavigationState>{};
  NavigatorState? _navigator;

  final VisitAccess? access;
  DiaryDestinations({required this.available, required this.open, this.access});

  Future<void> leave(
    BuildContext context,
    DiarySection? section, {
    Json? store,
  }) async {
    final route = ModalRoute.of(context);
    if (!available() ||
        route?.isCurrent != true ||
        store != null && access == null)
      return;
    // A child screen can cover another editor. Check every route we will pop.
    final pages = _pages.where((p) => p.route?.isActive == true);
    if (pages.any((p) => p.widget.busy)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('처리가 끝나면 다시 눌러 주세요.')));
      return;
    }
    final replace =
        store != null &&
        access!.draft() != null &&
        access!.draft() != store['id'];
    final abandon = pages.any((p) => p.widget.hasDraft?.call() == true);
    if (replace || abandon) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text('${section?.label ?? "기록하기"} 화면으로 이동할까요?'),
          content: Text(
            [
              if (abandon) '저장하지 않은 내용과 첨부 사진이 사라져요.',
              if (replace) "기존 방문 입력을 비우고 ${store['name']} 방문을 새로 준비해요.",
            ].join('\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('계속 작성'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('작성 취소 후 이동'),
            ),
          ],
        ),
      );
      if (!context.mounted || leave != true || route?.isCurrent != true) return;
    }
    if (!available() || pages.any((p) => p.widget.busy)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).popUntil((r) => r.isFirst);
    if (store == null) {
      open(section);
    } else {
      access!.prepare(store);
    }
  }

  void attach(NavigatorState navigator) {
    if (_navigator == navigator) return;
    detach();
    _navigator = navigator;
    _owners[navigator] = this;
  }

  void detach() {
    final nav = _navigator;
    if (nav != null && _owners[nav] == this) _owners[nav] = null;
    _navigator = null;
  }

  static DiaryDestinations? of(BuildContext context) =>
      _owners[Navigator.of(context)];
}

class DetailNavigation extends StatefulWidget {
  const DetailNavigation({super.key, this.busy = false, this.hasDraft});
  final bool busy;
  final bool Function()? hasDraft;

  @override
  State<DetailNavigation> createState() => _DetailNavigationState();
}

class _DetailNavigationState extends State<DetailNavigation> {
  DiaryDestinations? owner;
  ModalRoute<dynamic>? route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    route = ModalRoute.of(context);
    owner?._pages.remove(this);
    owner = DiaryDestinations.of(context);
    owner?._pages.add(this);
    if (widget.hasDraft != null) {
      LeaveGuard.add(this, () => widget.hasDraft?.call() == true);
    }
  }

  @override
  void dispose() {
    LeaveGuard.remove(this);
    owner?._pages.remove(this);
    super.dispose();
  }

  Future<void> select(DiarySection? section) async {
    await owner?.leave(context, section);
  }

  Future<void> back(bool didPop, Object? result) async {
    if (didPop || widget.busy || route?.isCurrent != true) return;
    if (widget.hasDraft?.call() == true) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: const Text('작성 중인 내용을 지울까요?'),
          content: const Text('뒤로 가면 저장하지 않은 내용과 첨부 사진이 사라져요.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('계속 작성'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('작성 취소 후 뒤로가기'),
            ),
          ],
        ),
      );
      if (!mounted ||
          discard != true ||
          widget.busy ||
          route?.isCurrent != true)
        return;
    }
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final bar = owner?.available() == true
        ? DiaryNavigation(
            current: null,
            record: () => select(null),
            onSelect: widget.busy ? null : select,
          )
        : const SizedBox.shrink();
    // Text controllers can change without rebuilding the bottom bar. Check
    // the current draft at back time, including the platform back gesture.
    if (widget.hasDraft == null || route?.isFirst != false) return bar;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: back,
      child: bar,
    );
  }
}
