import 'package:material_ui/material_ui.dart';

import 'diary_style.dart';
import 'diary_api.dart';
import 'won.dart';

class JournalHeader extends StatelessWidget {
  const JournalHeader(this.title, this.caption, {super.key});
  final String title, caption;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: const LinearGradient(colors: [forest, Color(0xff23745a)]),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                caption,
                style: const TextStyle(
                  color: Color(0xffd6f5da),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                title,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(color: Colors.white),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        const MealArt(74),
      ],
    ),
  );
}

class Checklist extends StatelessWidget {
  const Checklist(this.items, {super.key});
  final Map<String, bool> items;
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 12, top: 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final (i, item) in items.entries.indexed)
            DecoratedBox(
              decoration: BoxDecoration(
                color: item.value ? mint : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: line),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (item.value)
                      const Icon(
                        Icons.check_circle,
                        size: 17,
                        color: forest,
                        semanticLabel: '완료',
                      )
                    else
                      Text(
                        '${i + 1}',
                        style: const TextStyle(
                          color: muted,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        item.key,
                        style: const TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class StoreResult extends StatelessWidget {
  const StoreResult(
    this.store, {
    super.key,
    required this.onTap,
    this.trailing,
  });
  final Json store;
  final VoidCallback? onTap;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      contentPadding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
      leading: const CircleAvatar(
        radius: 18,
        backgroundColor: mint,
        foregroundColor: forest,
        child: Icon(Icons.storefront_outlined, size: 20),
      ),
      title: Text(
        store['name'],
        style: Theme.of(context).textTheme.titleMedium,
      ),
      subtitle: Text(
        [
          store['address'],
          store['menu'],
          if (store['price'] != null) won(store['price']),
        ].whereType<String>().join(' · '),
      ),
      trailing: trailing ?? const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}
