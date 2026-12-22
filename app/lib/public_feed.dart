import 'date_label.dart';
import 'page_layout.dart';
import 'diary_navigation.dart';
import 'region_picker.dart';
import 'public_store.dart';

import 'package:material_ui/material_ui.dart';

import 'diary_api.dart';
import 'food_photo.dart';
import 'discussion.dart';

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
  List<Json> region = [];

  Future<void> selectNeighborhood() async {
    FocusScope.of(context).unfocus();
    final path = <Json>[];
    while (path.length < 3) {
      final selected = await chooseRegion(
        context,
        widget.api,
        path,
        emptyMessage: '아직 등록된 동네가 없어요. 창을 닫고 검색창에 주소를 입력해 보세요.',
      );
      if (!mounted || selected == null) return;
      path.add(selected);
    }
    region = path;
    await load();
  }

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
          if (region.isNotEmpty) 'regionId': region.last['id'] as String,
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
            ? const Text(
                '서로의 팔로우와 좋아요가 해제되고 로그인 상태에서 서로의 공개 리뷰가 보이지 않아요. 비회원에게는 공개 리뷰가 계속 보입니다.',
              )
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

  Future<void> react(Json item, bool like) async {
    final enabled = item[like ? 'liked' : 'following'] != true;
    final path = like
        ? "/reviews/${item['id']}/like"
        : "/members/${item['memberId']}/follow";
    setState(() => busy = true);
    try {
      await widget.api.react(path, enabled);
      if (!mounted) return;
      if (like) {
        item['liked'] = enabled;
        item['likeCount'] =
            (item['likeCount'] as int? ?? 0) + (enabled ? 1 : -1);
      } else {
        for (final other in items) {
          if (other['memberId'] == item['memberId'])
            other['following'] = enabled;
        }
      }
    } catch (e) {
      if (!mounted) return;
      if (e is ApiFailure && e.status == 404) items.remove(item);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is ApiFailure ? e.message : '다시 시도해 주세요.')),
      );
    } finally {
      if (mounted) setState(() => busy = false);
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
            onTap: item['storeId'] == null
                ? null
                : () => openPublicStore(
                    context,
                    widget.api,
                    item['storeId'] as String,
                  ),
            title: Row(
              children: [
                Flexible(child: Text(item['storeName'] as String)),
                if (item['storeId'] != null) const Icon(Icons.chevron_right),
              ],
            ),
            subtitle: Text(
              "${item['nickname']} · ${dayLabel(koreanDate(DateTime.parse(item['createdAt'] as String)))}",
            ),
            trailing: widget.viewer != null && item['memberId'] != widget.viewer
                ? PopupMenuButton<String>(
                    tooltip: '더보기',
                    enabled: !busy,
                    onSelected: (choice) => choice == 'block'
                        ? toggleBlock(item)
                        : reportContent(
                            context,
                            widget.api,
                            'review',
                            item['id'] as String,
                          ),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'report', child: Text('신고')),
                      PopupMenuItem(value: 'block', child: Text('차단')),
                    ],
                  )
                : null,
          ),
          FoodPhoto(
            api: widget.api,
            id: item['id'] as String,
            menuName: name,
            publicReview: true,
            height: 260,
            expandable: true,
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
                if (item['tags'] case final List tags when tags.isNotEmpty)
                  Text(tags.join(' · ')),
                if (item['body'] case final String body when body.isNotEmpty)
                  Text(body),
                Wrap(
                  children: [
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => Discussion(
                                  api: widget.api,
                                  viewer: widget.viewer,
                                  reviewId: item['id'] as String,
                                ),
                              ),
                            ),
                      child: Text(switch (item['commentCount']) {
                        final int n when n > 0 => '댓글 $n',
                        _ => '댓글',
                      }),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : widget.viewer == null
                          ? () => ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('로그인하면 좋아요를 남길 수 있어요.'),
                              ),
                            )
                          : () => react(item, true),
                      child: Text(
                        "${item['liked'] == true ? '좋아요 취소' : '좋아요'} ${item['likeCount'] ?? 0}",
                      ),
                    ),
                    if (widget.viewer != null &&
                        widget.viewer != item['memberId']) ...[
                      TextButton(
                        onPressed: busy ? null : () => react(item, false),
                        child: Text(
                          item['following'] == true ? '팔로우 취소' : '팔로우',
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: DetailNavigation(busy: busy),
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
                  buildCounter: lateCounter,
                  enabled: !busy,
                  onSubmitted: (_) => load(),
                  decoration: InputDecoration(
                    labelText: '지역, 식당, 메뉴 또는 닉네임',
                    prefixIcon: IconButton(
                      tooltip: '동네 선택',
                      onPressed: busy ? null : selectNeighborhood,
                      icon: const Icon(Icons.location_on_outlined),
                    ),
                    suffixIcon: IconButton(
                      tooltip: '리뷰 검색',
                      onPressed: busy ? null : () => load(),
                      icon: const Icon(Icons.search),
                    ),
                  ),
                ),
              ),
            if (!blocked && region.isNotEmpty)
              Row(
                children: [
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(region.map((r) => r['name']).join(' › ')),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () {
                            region = [];
                            load();
                          },
                    child: const Text('전국 보기'),
                  ),
                ],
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
