import 'package:material_ui/material_ui.dart';

import '../data/local_store.dart';
import '../data/source_registry.dart';
import '../models.dart';
import 'detail_page.dart';
import 'reader_page.dart';
import 'widgets.dart';

/// 书签列表：展示书签名字、漫画封面 / 名字 / 作者名，以及对应第几话第几页。
/// 点击整行跳回书签位置继续阅读；点右侧 × 弹出居中确认小窗移除书签。
class BookmarksPage extends StatelessWidget {
  final LocalStore store;

  const BookmarksPage({super.key, required this.store});

  Future<void> _confirmRemove(BuildContext context, Bookmark b) async {
    final scheme = Theme.of(context).colorScheme;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('bookmark-remove-dialog'),
        title: const Text('移除书签'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('确定要移除这个书签吗？'),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.bookmark_rounded, size: 20, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    b.name,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            key: const ValueKey('bookmark-remove-cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('bookmark-remove-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    if (ok == true) store.removeBookmark(b.id);
  }

  void _open(BuildContext context, Bookmark b) {
    // 原数据源已被删除：去详情页走「搜索同名 / 重新关联」
    if (!SourceRegistry.instance.knowsComicSource(b.comic)) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DetailPage(comic: b.comic, store: store),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReaderPage(
          comic: b.comic,
          chapter: b.chapter,
          chapterIndex: 0,
          chapters: const [],
          startPage: b.page,
          store: store,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('书签')),
      body: AnimatedBuilder(
        animation: store,
        builder: (context, _) {
          final list = store.bookmarks;
          if (list.isEmpty) {
            return const Center(child: EmptyBox('还没有书签\n在阅读页点击书签按钮即可添加到当前页'));
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
            itemCount: list.length,
            separatorBuilder: (_, _) => Divider(
              height: 1,
              indent: 4,
              endIndent: 4,
              color: scheme.outlineVariant.withValues(alpha: 0.5),
            ),
            itemBuilder: (ctx, i) => _row(context, list[i], scheme),
          );
        },
      ),
    );
  }

  Widget _row(BuildContext context, Bookmark b, ColorScheme scheme) {
    final c = b.comic;
    final chapter = b.chapter.name.isEmpty ? '未知章节' : b.chapter.name;
    return InkWell(
      key: ValueKey('bookmark-item-${b.id}'),
      borderRadius: BorderRadius.circular(14),
      onTap: () => _open(context, b),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Cover(c.cover, width: 62, height: 86, radius: 10),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.bookmark_rounded,
                        size: 16,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          b.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.25,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    c.author.isEmpty ? '未知作者' : c.author,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '$chapter · 第 ${b.page + 1} 页',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              key: ValueKey('bookmark-remove-${b.id}'),
              tooltip: '移除书签',
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
              onPressed: () => _confirmRemove(context, b),
            ),
          ],
        ),
      ),
    );
  }
}
