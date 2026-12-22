import 'package:material_ui/material_ui.dart';

/// Keeps a page as narrow as the home screen in a wide window.
class PageWidth extends StatelessWidget {
  const PageWidth({super.key, required this.child, this.width = 520});
  final Widget child;
  final double width;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: child,
    ),
  );
}

/// Puts [gap] between neighbours that bring no space of their own.
List<Widget> spaced(List<Widget> children, [double gap = 10]) => [
  for (final (i, child) in children.indexed) ...[
    if (i > 0 &&
        child is! SizedBox &&
        child is! Divider &&
        children[i - 1] is! SizedBox &&
        children[i - 1] is! Divider)
      SizedBox(height: gap),
    child,
  ],
];

/// Shows the character count only once 90% of the limit is used.
Widget? lateCounter(
  BuildContext context, {
  required int currentLength,
  required bool isFocused,
  required int? maxLength,
}) => maxLength == null || currentLength < maxLength * .9
    ? null
    : Text(
        '$currentLength / $maxLength',
        semanticsLabel: '$maxLength자 중 $currentLength자 입력',
      );

/// Rules most people do not need at once, behind one tap.
class FoldedNote extends StatelessWidget {
  const FoldedNote(this.lines, {super.key, this.label = '자세히'});
  final List<String> lines;
  final String label;
  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
    child: Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
        dense: true,
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: Text(label),
        children: [for (final line in lines) Text('· $line')],
      ),
    ),
  );
}
