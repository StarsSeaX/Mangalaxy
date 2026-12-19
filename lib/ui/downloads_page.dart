import 'package:material_ui/material_ui.dart';

import '../data/download_manager.dart';
import '../data/local_store.dart';
import 'reader_page.dart';
import 'widgets.dart';

class DownloadsPage extends StatelessWidget {
  final LocalStore store;

  const DownloadsPage({super.key, required this.store});

  void _toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  }

  Future<void> _openTask(BuildContext context, DownloadTask task) async {
    if (task.state == DownloadState.failed) {
      final ok = DownloadManager.instance.enqueue(task.comic, task.chapter);
      _toast(context, ok ? '已重新加入下载队列' : '已在下载中');
      return;
    }
    if (task.state != DownloadState.done) return;
    if (DownloadManager.instance.localPagesOf(task) == null) {
      _toast(context, '离线文件不完整，请删除后重新下载');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReaderPage(
          comic: task.comic,
          chapter: task.chapter,
          chapterIndex: 0,
          chapters: [task.chapter],
          startPage: 0,
          store: store,
        ),
      ),
    );
  }

  Future<void> _deleteAll(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除全部下载'),
        content: const Text('确定删除所有已下载与正在下载的章节吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await DownloadManager.instance.deleteAll();
      if (context.mounted) _toast(context, '已删除全部下载');
    }
  }

  String _statusText(DownloadTask task) {
    switch (task.state) {
      case DownloadState.queued:
        return '等待下载';
      case DownloadState.downloading:
        return task.totalPages > 0
            ? '下载中 ${task.donePages}/${task.totalPages}'
            : '正在获取页图…';
      case DownloadState.done:
        return '已下载 · ${task.totalPages} 页';
      case DownloadState.failed:
        return task.error.isEmpty ? '下载失败' : '下载失败：${task.error}';
    }
  }

  Widget _tile(BuildContext context, DownloadTask task) {
    final scheme = Theme.of(context).colorScheme;
    final active =
        task.state == DownloadState.downloading ||
        task.state == DownloadState.queued;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerHigh,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openTask(context, task),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Cover(task.comic.cover, width: 48, height: 66, radius: 8),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.comic.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      task.chapter.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      _statusText(task),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: task.state == DownloadState.failed
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    if (active) ...[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          minHeight: 4,
                          value: task.progress,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: '删除',
                icon: Icon(
                  active ? Icons.close : Icons.delete_outline,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                onPressed: () async {
                  await DownloadManager.instance.delete(task.id);
                  if (context.mounted) _toast(context, '已删除下载');
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: DownloadManager.instance,
      builder: (context, _) {
        final tasks = DownloadManager.instance.tasks;
        return Scaffold(
          appBar: AppBar(
            title: const Text('下载管理'),
            actions: [
              if (tasks.isNotEmpty)
                IconButton(
                  tooltip: '删除全部',
                  icon: const Icon(Icons.delete_sweep_outlined),
                  onPressed: () => _deleteAll(context),
                ),
            ],
          ),
          body: tasks.isEmpty
              ? const Center(child: EmptyBox('还没有下载内容'))
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: tasks.length,
                  itemBuilder: (ctx, i) => _tile(ctx, tasks[i]),
                ),
        );
      },
    );
  }
}
