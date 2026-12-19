import 'package:material_ui/material_ui.dart';

import '../data/local_store.dart';
import '../data/source_registry.dart';
import '../models.dart';
import 'detail_page.dart';
import 'reader_page.dart';
import 'widgets.dart';

/// 最近浏览：最多 100 本，只在阅读器看过内容才收录，记录到章节与页码，可点击继续阅读。
class HistoryPage extends StatelessWidget {
  final LocalStore store;

  const HistoryPage({super.key, required this.store});

  String _ago(int ms) {
    if (ms <= 0) return '';
    final d = DateTime.now().millisecondsSinceEpoch - ms;
    if (d < 0) return '刚刚';
    if (d < 60 * 1000) return '刚刚';
    if (d < 3600 * 1000) return '${d ~/ 60000} 分钟前';
    if (d < 24 * 3600 * 1000) return '${d ~/ 3600000} 小时前';
    if (d < 30 * 24 * 3600 * 1000) return '${d ~/ 86400000} 天前';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空浏览历史'),
        content: const Text('确定清空全部浏览历史吗？'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('清空')),
        ],
      ),
    );
    if (ok == true) store.clearRecent();
  }

  void _open(BuildContext context, RecentEntry entry) {
    // 原数据源已被删除：去详情页走「搜索同名 / 重新关联 / 移出书架」
    if (!SourceRegistry.instance.knowsComicSource(entry.comic)) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => DetailPage(comic: entry.comic, store: store)),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReaderPage(
          comic: entry.comic,
          chapter: entry.chapter,
          chapterIndex: 0,
          chapters: const [],
          startPage: entry.page,
          store: store,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('浏览历史'),
        actions: [
          AnimatedBuilder(
            animation: store,
            builder: (context, _) => store.recent.isEmpty
                ? const SizedBox.shrink()
                : TextButton(
                    onPressed: () => _confirmClear(context),
                    child: const Text('清空'),
                  ),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: store,
        builder: (context, _) {
          final list = store.recent;
          if (list.isEmpty) {
            return const Center(child: EmptyBox('还没有浏览历史'));
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            itemCount: list.length,
            separatorBuilder: (_, _) => Divider(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.5),
            ),
            itemBuilder: (ctx, i) {
              final e = list[i];
              final chapter = e.chapter.name.isEmpty ? '未命名章节' : e.chapter.name;
              final ago = _ago(e.updatedAt);
              final reg = SourceRegistry.instance;
              final info = reg.sourceOfComic(e.comic);
              final cross = e.comic.sourceId.isNotEmpty && reg.activeId.isNotEmpty && info.id != reg.activeId;
              final missing = e.comic.sourceId.isNotEmpty && reg.sourceById(info.id) == null;
              return InkWell(
                onTap: () => _open(context, e),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Cover(e.comic.cover, width: 54, height: 76, radius: 10),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              e.comic.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '$chapter · 第 ${e.page + 1} 页',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, color: scheme.primary),
                            ),
                            if (ago.isNotEmpty || cross || missing)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Row(
                                  children: [
                                    if (ago.isNotEmpty)
                                      Text(
                                        ago,
                                        style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                                      ),
                                    if (cross || missing) ...[
                                      if (ago.isNotEmpty) const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                        decoration: BoxDecoration(
                                          color: missing ? scheme.errorContainer : scheme.surfaceContainerHighest,
                                          borderRadius: BorderRadius.circular(7),
                                        ),
                                        child: Text(
                                          missing ? '数据源已删除' : info.name,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: missing ? scheme.onErrorContainer : scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '删除记录',
                        icon: Icon(Icons.close, size: 18, color: scheme.onSurfaceVariant),
                        onPressed: () => store.removeRecent(e.comic.pw),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
