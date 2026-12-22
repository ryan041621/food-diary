import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'won.dart';

class StoreSuggestions extends StatefulWidget {
  const StoreSuggestions({
    super.key,
    required this.api,
    required this.query,
    required this.onPick,
    required this.recent,
    required this.clear,
  });
  final DiaryApi api;
  final String query;
  final ValueChanged<Json> onPick;
  final List<Json> recent;
  final VoidCallback clear;
  @override
  State<StoreSuggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends State<StoreSuggestions> {
  Timer? timer;
  List<Json> matches = [];
  int generation = 0;
  @override
  void initState() {
    super.initState();
    schedule();
  }

  @override
  void didUpdateWidget(StoreSuggestions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) schedule();
  }

  void schedule() {
    timer?.cancel();
    matches = [];
    final version = ++generation;
    final term = widget.query;
    if (term.runes.length < 2) return;
    timer = Timer(const Duration(milliseconds: 350), () async {
      try {
        final data = await widget.api.get(
          '/search?q=${Uri.encodeQueryComponent(term)}',
        );
        if (mounted && version == generation) {
          setState(() => matches = objects(data['stores']).take(4).toList());
        }
      } catch (_) {
        // Keep the explicit search button available on failure.
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final history = widget.query.isEmpty;
    final rows = history ? widget.recent : matches;
    if (rows.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Column(
        children: [
          if (history)
            Row(
              children: [
                const SizedBox(width: 16),
                const Expanded(child: Text('최근 검색한 식당')),
                TextButton(
                  onPressed: widget.clear,
                  child: const Text('전체 지우기'),
                ),
              ],
            ),
          for (final store in rows)
            ListTile(
              leading: Icon(history ? Icons.history : Icons.search),
              title: Text(displayStoreName(store['name'] as String?)),
              subtitle: store['address'] == null
                  ? null
                  : Text(store['address'] as String),
              onTap: () => widget.onPick(store),
            ),
        ],
      ),
    );
  }
}
