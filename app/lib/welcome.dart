import 'package:material_ui/material_ui.dart';

import 'diary_style.dart';

class Welcome extends StatelessWidget {
  const Welcome({super.key, required this.fields});
  final List<Widget> fields;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 760;
      final intro = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: wide
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          Text(
            wide ? '오늘은 어디서 드셨나요?' : '오늘은 어디서\n드셨나요?',
            textAlign: wide ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              color: Colors.white,
              fontSize: wide ? 26 : 21,
              fontWeight: FontWeight.w800,
              letterSpacing: -.8,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '방문 기록 · 식비 관리 · 내 맛집 지도',
            textAlign: wide ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              color: const Color(0xffd1ecdc),
              fontSize: wide ? 15 : 13,
              height: 1.5,
            ),
          ),
        ],
      );
      final hero = Container(
        decoration: BoxDecoration(
          color: forest,
          borderRadius: BorderRadius.circular(26),
        ),
        padding: EdgeInsets.all(wide ? 28 : 18),
        child: wide
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const MealArt(220),
                  const SizedBox(height: 20),
                  intro,
                  const SizedBox(height: 8),
                ],
              )
            : Row(
                children: [
                  Expanded(child: intro),
                  MealArt(box.maxWidth < 360 ? 80 : 104),
                ],
              ),
      );
      final form = Material(
        color: Colors.transparent,
        child: Padding(
          padding: EdgeInsets.all(wide ? 32 : 16),
          child: AutofillGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!wide) const SizedBox(height: 4),
                if (wide) ...[
                  Text(
                    '나의 다이어리 열기',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 24),
                ],
                ...fields,
              ],
            ),
          ),
        ),
      );
      return SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (box.maxHeight - 32).clamp(0, double.infinity),
          ),
          child: Center(
            child: Container(
              constraints: BoxConstraints(maxWidth: wide ? 900 : 460),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: line),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0d153e30),
                    blurRadius: 30,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(6),
              child: wide
                  ? IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: hero),
                          Expanded(child: Center(child: form)),
                        ],
                      ),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [hero, form],
                    ),
            ),
          ),
        ),
      );
    },
  );
}
