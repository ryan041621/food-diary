import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'food_photo.dart';

class PublicFeed extends StatefulWidget {
  const PublicFeed({super.key, required this.api, this.viewer});
  final DiaryApi api;
  final String? viewer;

  @override
  State<PublicFeed> createState() => _PublicFeedState();
}

class _PublicFeedState extends State<PublicFeed> {
  final query = TextEditingController();
  final scroll = ScrollController();
  List<Json> items = [];
  String? cursor;
  String term = '';
  String? error;
  bool busy = false;
  bool blocked = false;
  int revision = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    scroll.dispose();
    query.dispose();
    super.dispose();
  }

  Future<void> load({bool more = false}) async {
    if (busy) return;
    if (!more && scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      busy = true;
      error = null;
      if (!more) {
        revision++;
        term = query.text.trim();
        cursor = null;
        items = [];
      }
    });
    try {
      final params = Uri(
        queryParameters: {
          'q': term,
          if (more && cursor != null) 'cursor': cursor!,
        },
      ).query;
      final data = await widget.api.get(
        blocked ? '/me/blocks' : '/feed?$params',
      );
      if (!mounted) return;
      items.addAll(objects(data['items']));
      cursor = data['nextCursor'] as String?;
    } catch (e) {
      error = e is ApiFailure ? e.message : '연결을 확인하고 다시 시도해 주세요.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> toggleBlock(Json item) async {
    final enable = !blocked;
    final id = item[enable ? 'memberId' : 'id'] as String;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("${item['nickname']}님을 ${enable ? '차단' : '차단 해제'}할까요?"),
        content: enable
            ? const Text('로그인 상태에서 서로의 공개 리뷰가 보이지 않아요. 비회원에게는 공개 리뷰가 계속 보입니다.')
            : null,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('확인'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.api.blockMember(id, enable);
      if (!mounted) return;
      busy = false;
      await load();
    } catch (e) {
      if (!mounted) return;
      setState(() => busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('차단 설정을 저장하지 못했어요. 다시 시도해 주세요.')),
      );
    }
  }

  Widget card(Json item) {
    final name = item['menuName'] as String;
    return Card(
      key: ValueKey("$revision-${item['id']}"),
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: Text(item['storeName'] as String),
            subtitle: Text(
              "${item['nickname']} · ${koreanDate(DateTime.parse(item['createdAt'] as String))}",
            ),
            trailing: widget.viewer != null && item['memberId'] != widget.viewer
                ? TextButton(
                    onPressed: busy ? null : () => toggleBlock(item),
                    child: const Text('차단'),
                  )
                : null,
          ),
          FoodPhoto(
            api: widget.api,
            id: item['id'] as String,
            menuName: name,
            publicReview: true,
            height: 220,
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "$name · ★ ${item['stars']}점",
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (item['body'] case final String body when body.isNotEmpty)
                  Text(body),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(blocked ? '차단 관리' : '공개 리뷰'),
      actions: [
        IconButton(
          tooltip: '새로고침',
          onPressed: busy ? null : () => load(),
          icon: const Icon(Icons.refresh),
        ),
        if (widget.viewer != null)
          TextButton(
            onPressed: busy
                ? null
                : () {
                    blocked = !blocked;
                    load();
                  },
            child: Text(blocked ? '리뷰 보기' : '차단 관리'),
          ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          children: [
            if (!blocked)
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  controller: query,
                  maxLength: 120,
                  enabled: !busy,
                  onSubmitted: (_) => load(),
                  decoration: InputDecoration(
                    labelText: '지역, 식당, 메뉴 또는 닉네임',
                    counterText: '',
                    suffixIcon: IconButton(
                      tooltip: '리뷰 검색',
                      onPressed: busy ? null : () => load(),
                      icon: const Icon(Icons.search),
                    ),
                  ),
                ),
              ),
            if (busy) const LinearProgressIndicator(),
            Expanded(
              child: ListView.builder(
                controller: scroll,
                padding: const EdgeInsets.all(12),
                itemCount: items.length + 1,
                itemBuilder: (_, i) {
                  if (i == items.length) {
                    if (busy) return const SizedBox.shrink();
                    if (error != null)
                      return Column(
                        children: [
                          Text(error!),
                          TextButton(
                            onPressed: () => load(more: cursor != null),
                            child: const Text('다시 시도'),
                          ),
                        ],
                      );
                    if (items.isEmpty)
                      return Center(
                        child: Text(blocked ? '차단한 회원이 없어요.' : '공개된 리뷰가 없어요.'),
                      );
                    if (cursor != null)
                      return OutlinedButton(
                        onPressed: () => load(more: true),
                        child: const Text('리뷰 더 보기'),
                      );
                    return const SizedBox.shrink();
                  }
                  final item = items[i];
                  if (blocked)
                    return ListTile(
                      title: Text(item['nickname'] as String),
                      trailing: TextButton(
                        onPressed: busy ? null : () => toggleBlock(item),
                        child: const Text('차단 해제'),
                      ),
                    );
                  return card(item);
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
