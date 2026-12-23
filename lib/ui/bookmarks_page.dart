import 'package:material_ui/material_ui.dart';

import '../data/comic_source.dart';
import '../data/download_manager.dart';
import '../data/local_store.dart';
import '../data/source_registry.dart';
import '../models.dart';
import 'detail_page.dart';
import 'reader_page.dart';
import 'widgets.dart';

/// 书签列表：展示书签名字、漫画封面 / 名字 / 作者名，以及对应第几话第几页。
/// 点击整行跳回书签位置继续阅读；点右侧 × 弹出居中确认小窗移除书签。
/// 章节下架 / 不可用时保留书签并标记失效，打开时依次尝试下载文件、全部目录、
/// 其他分组找回；找回成功自动改绑，确实找不到则提示并标记为失效。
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

  /// 在目录里找书签对应的章节：先按 cid 精确匹配，再按归一化章节名找唯一匹配。
  Chapter? _findChapter(List<Chapter> items, Chapter target) {
    if (items.isEmpty) return null;
    if (target.cid.isNotEmpty) {
      for (final c in items) {
        if (c.cid == target.cid) return c;
      }
    }
    final want = normalizeTagName(target.name);
    if (want.isEmpty) return null;
    final matches = items
        .where((c) => normalizeTagName(c.name) == want)
        .toList(growable: false);
    return matches.length == 1 ? matches.first : null;
  }

  int _clampPage(int page, Chapter chapter) {
    var p = page < 0 ? 0 : page;
    if (chapter.pages > 0 && p >= chapter.pages) p = chapter.pages - 1;
    return p;
  }

  void _pushReader(
    BuildContext context, {
    required Comic comic,
    required Chapter chapter,
    required int chapterIndex,
    required List<Chapter> chapters,
    required int startPage,
    required bool defaultGroup,
    String? bookmarkId,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReaderPage(
          comic: comic,
          chapter: chapter,
          chapterIndex: chapterIndex,
          chapters: chapters,
          startPage: startPage,
          store: store,
          defaultGroup: defaultGroup,
          bookmarkId: bookmarkId,
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context, Bookmark b) async {
    // 原数据源已被删除：去详情页走「搜索同名 / 重新关联」
    if (!SourceRegistry.instance.knowsComicSource(b.comic)) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DetailPage(comic: b.comic, store: store),
        ),
      );
      return;
    }
    final sid = b.comic.sourceId;
    final src = sid.isEmpty
        ? SourceRegistry.instance.active()
        : SourceRegistry.instance.sourceById(sid);
    if (src == null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DetailPage(comic: b.comic, store: store),
        ),
      );
      return;
    }
    final comic = sid.isEmpty
        ? b.comic.withSource(src.id, sourceName: src.displayName)
        : b.comic;

    // 1) 已下载过这一话：直接读本地文件，不受下架影响
    final local = DownloadManager.instance.localPages(comic.pw, b.chapter.cid);
    if (local != null && local.isNotEmpty) {
      store.setBookmarkInvalid(b.id, false);
      _pushReader(
        context,
        comic: comic,
        chapter: b.chapter,
        chapterIndex: 0,
        chapters: const [],
        startPage: b.page,
        defaultGroup: true,
        bookmarkId: b.id,
      );
      return;
    }

    try {
      // 2) 当前来源「全部」目录：先 cid，再归一化章节名唯一匹配
      final cl = await src.chapters(comic);
      if (!context.mounted) return;
      final hit = _findChapter(cl.items, b.chapter);
      if (hit != null) {
        final idx = cl.items.indexOf(hit);
        final page = _clampPage(b.page, hit);
        store.rebindBookmark(b.id, comic: comic, chapter: hit, page: page);
        _pushReader(
          context,
          comic: comic,
          chapter: hit,
          chapterIndex: idx,
          chapters: cl.items,
          startPage: page,
          defaultGroup: true,
          bookmarkId: b.id,
        );
        return;
      }
      // 3) 再在其他分组里按 cid / 名称找一次（章节被挪到单行本等分组）
      final defaultKey = cl.activeGroup;
      for (final g in cl.groups) {
        if (g.key == defaultKey) continue;
        final ChapterList sub;
        try {
          sub = await src.chapters(comic, group: g.key);
        } catch (_) {
          continue;
        }
        if (!context.mounted) return;
        final moved = _findChapter(sub.items, b.chapter);
        if (moved == null) continue;
        final idx = sub.items.indexOf(moved);
        final page = _clampPage(b.page, moved);
        store.rebindBookmark(b.id, comic: comic, chapter: moved, page: page);
        _pushReader(
          context,
          comic: comic,
          chapter: moved,
          chapterIndex: idx,
          chapters: sub.items,
          startPage: page,
          defaultGroup: false,
          bookmarkId: b.id,
        );
        return;
      }
    } catch (e) {
      if (!context.mounted) return;
      final msg = e is SourceException ? e.message : '$e';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('加载目录失败：$msg'),
          duration: const Duration(milliseconds: 1500),
        ),
      );
      return;
    }

    if (!context.mounted) return;
    // 4) 确实找不回：标记失效，弹出居中小窗让用户决定
    store.setBookmarkInvalid(b.id, true);
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('bookmark-invalid-dialog'),
        title: const Text('章节暂不可用'),
        content: const Text('该章节可能已下架或暂不可用'),
        actions: [
          TextButton(
            key: const ValueKey('bookmark-invalid-cancel'),
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: const Text('取消'),
          ),
          TextButton(
            key: const ValueKey('bookmark-invalid-detail'),
            onPressed: () => Navigator.of(ctx).pop('detail'),
            child: const Text('去详情页'),
          ),
          FilledButton(
            key: const ValueKey('bookmark-invalid-remove'),
            onPressed: () => Navigator.of(ctx).pop('remove'),
            child: const Text('移除书签'),
          ),
        ],
      ),
    );
    if (!context.mounted || action == null || action == 'cancel') return;
    if (action == 'remove') {
      store.removeBookmark(b.id);
      return;
    }
    if (action == 'detail') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DetailPage(comic: comic, store: store),
        ),
      );
    }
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
    final dim = b.invalid ? 0.55 : 1.0;
    return InkWell(
      key: ValueKey('bookmark-item-${b.id}'),
      borderRadius: BorderRadius.circular(14),
      onTap: () => _open(context, b),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Opacity(
              opacity: dim,
              child: Cover(c.cover, width: 62, height: 86, radius: 10),
            ),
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
                        color: b.invalid
                            ? scheme.onSurfaceVariant
                            : scheme.primary,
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
                            color: b.invalid
                                ? scheme.onSurfaceVariant
                                : scheme.onSurface,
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
                      color: b.invalid
                          ? scheme.onSurfaceVariant
                          : scheme.onSurface,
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
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '$chapter · 第 ${b.page + 1} 页',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: b.invalid
                                ? scheme.onSurfaceVariant
                                : scheme.primary,
                          ),
                        ),
                      ),
                      if (b.invalid) ...[
                        const SizedBox(width: 6),
                        Container(
                          key: ValueKey('bookmark-invalid-tag-${b.id}'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.errorContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '章节已下架',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ],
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
