import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../app_info.dart';
import '../data/download_manager.dart';
import '../data/image_cache.dart';
import '../data/local_store.dart';
import '../data/platform_bridge.dart';
import '../data/source_registry.dart';
import '../data/update_checker.dart';
import 'downloads_page.dart';
import 'history_page.dart';
import 'sources_page.dart';
import 'theme.dart';

class MePage extends StatefulWidget {
  final LocalStore store;

  const MePage({super.key, required this.store});

  @override
  State<MePage> createState() => _MePageState();
}

class _MePageState extends State<MePage> {
  bool _checking = false;
  bool _updating = false;
  double? _downloadProgress;

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(milliseconds: 1500),
        ),
      );
  }

  Future<void> _openRepo() async {
    final ok = await PlatformBridge.openUrl(githubRepoUrl);
    if (!ok) _snack('无法打开浏览器，仓库地址：$githubRepoUrl');
  }

  Future<void> _checkUpdate() async {
    if (_checking || _updating) return;
    setState(() => _checking = true);
    ReleaseInfo? info;
    try {
      info = await UpdateChecker.check();
    } on UpdateException catch (e) {
      if (mounted) {
        setState(() => _checking = false);
        _snack(e.message);
      }
      return;
    } catch (_) {
      if (mounted) {
        setState(() => _checking = false);
        _snack('检查更新失败，请稍后重试');
      }
      return;
    }
    if (!mounted) return;
    setState(() => _checking = false);
    if (info == null) {
      _snack('当前已是最新版本 $appVersion');
      return;
    }
    final update = info;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('发现新版本 ${update.version}'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('当前版本 $appVersion，最新版本 ${update.version}'),
                if (update.notes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    update.notes,
                    style: const TextStyle(fontSize: 13, height: 1.5),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('稍后'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(update.hasApk ? '立即更新' : '前往下载'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    if (update.hasApk) {
      await _downloadAndInstall(update);
    } else {
      final ok = await PlatformBridge.openUrl(update.pageUrl);
      if (!ok) _snack('无法打开浏览器，请手动访问 ${update.pageUrl}');
    }
  }

  Future<void> _downloadAndInstall(ReleaseInfo info) async {
    setState(() {
      _updating = true;
      _downloadProgress = 0;
    });
    final progress = ValueNotifier<double>(0);
    final nav = Navigator.of(context, rootNavigator: true);
    var dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('正在下载更新'),
          content: ValueListenableBuilder<double>(
            valueListenable: progress,
            builder: (_, value, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: value <= 0 ? null : value),
                const SizedBox(height: 12),
                Text(
                  value <= 0
                      ? '正在连接下载服务器…'
                      : '已下载 ${(value * 100).clamp(0, 100).toStringAsFixed(0)}%',
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    try {
      final file = await UpdateChecker.downloadApk(
        info,
        onProgress: (p) {
          progress.value = p;
          if (mounted) setState(() => _downloadProgress = p);
        },
      );
      if (dialogOpen) {
        nav.pop();
        dialogOpen = false;
      }
      await PlatformBridge.installApk(file.path);
      _snack('安装包已下载，请在系统安装界面完成更新');
    } on UpdateException catch (e) {
      if (dialogOpen) {
        nav.pop();
        dialogOpen = false;
      }
      _snack(e.message);
    } on PlatformException catch (e) {
      if (dialogOpen) {
        nav.pop();
        dialogOpen = false;
      }
      _snack(e.message ?? '无法启动安装程序');
    } catch (_) {
      if (dialogOpen) {
        nav.pop();
        dialogOpen = false;
      }
      _snack('更新失败，请稍后重试');
    } finally {
      progress.dispose();
      if (mounted) {
        setState(() {
          _updating = false;
          _downloadProgress = null;
        });
      }
    }
  }

  Future<void> _pickTheme(BuildContext context) async {
    final store = widget.store;
    final scheme = Theme.of(context).colorScheme;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.72,
            ),
            child: AnimatedBuilder(
              animation: store,
              builder: (ctx, _) => ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                    child: Text(
                      '主题配色',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  LayoutBuilder(
                    builder: (ctx, box) {
                      final w = (box.maxWidth - 10) / 2;
                      return Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final t in AppThemeOption.values)
                            SizedBox(
                              width: w,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  store.themeId = t.id;
                                  Navigator.of(ctx).pop();
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: scheme.surfaceContainerHigh,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: store.themeId == t.id
                                          ? scheme.primary
                                          : scheme.outlineVariant,
                                      width: store.themeId == t.id ? 2 : 1,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 34,
                                        height: 34,
                                        decoration: BoxDecoration(
                                          color: t.background,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: t.swatch,
                                            width: 3,
                                          ),
                                        ),
                                        child: Center(
                                          child: Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              color: t.swatch,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          t.label,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                            color: scheme.onSurface,
                                          ),
                                        ),
                                      ),
                                      if (store.themeId == t.id)
                                        Icon(
                                          Icons.check_circle,
                                          size: 18,
                                          color: scheme.primary,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: Listenable.merge([
        store,
        DownloadManager.instance,
        ImageCacheManager.instance,
      ]),
      builder: (context, _) {
        final src = SourceRegistry.instance.active();
        final downloads = DownloadManager.instance;
        final cache = ImageCacheManager.instance;
        final themeOption = AppThemeOption.of(store.themeId);
        final downloadSubtitle = downloads.activeCount > 0
            ? '已下载 ${downloads.doneCount} 话 · 正在下载 ${downloads.activeCount}'
            : (downloads.doneCount > 0
                  ? '已下载 ${downloads.doneCount} 话'
                  : '还没有下载');
        final String updateSubtitle;
        if (_updating) {
          final p = _downloadProgress;
          updateSubtitle = p == null || p <= 0
              ? '正在下载安装包…'
              : '正在下载 ${(p * 100).clamp(0, 100).toStringAsFixed(0)}%';
        } else if (_checking) {
          updateSubtitle = '正在检查更新…';
        } else {
          updateSubtitle = '当前版本 $appVersion';
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Text(
              '我的',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              color: scheme.surfaceContainerHigh,
              child: ListTile(
                leading: Icon(Icons.hub_outlined, color: scheme.primary),
                title: const Text('数据源'),
                subtitle: Text('当前：${src.displayName}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const SourcesPage())),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              color: scheme.surfaceContainerHigh,
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.history_rounded, color: scheme.primary),
                    title: const Text('浏览历史'),
                    subtitle: Text(
                      store.recent.isEmpty
                          ? '还没有浏览记录'
                          : '最近 ${store.recent.length} 部',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => HistoryPage(store: store),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.download_for_offline_outlined,
                      color: scheme.primary,
                    ),
                    title: const Text('下载管理'),
                    subtitle: Text(downloadSubtitle),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DownloadsPage(store: store),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              color: scheme.surfaceContainerHigh,
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.palette_outlined,
                      color: scheme.primary,
                    ),
                    title: const Text('主题配色'),
                    subtitle: Text(themeOption.label),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _pickTheme(context),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.cleaning_services_outlined,
                      color: scheme.onSurfaceVariant,
                    ),
                    title: const Text('图片缓存'),
                    subtitle: Text(
                      '已占用 ${ImageCacheManager.formatBytes(cache.totalBytes)} · ${cache.fileCount} 张',
                    ),
                    trailing: TextButton(
                      onPressed: cache.fileCount == 0
                          ? null
                          : () async {
                              await cache.clear();
                              _snack('已清除图片缓存');
                            },
                      child: const Text('清除'),
                    ),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.collections_bookmark_outlined,
                      color: scheme.onSurfaceVariant,
                    ),
                    title: const Text('书架'),
                    subtitle: Text('${store.shelf.length} 部'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              color: scheme.surfaceContainerHigh,
              child: Column(
                children: [
                  ListTile(
                    key: const ValueKey('me-github-link'),
                    leading: Icon(Icons.code_rounded, color: scheme.primary),
                    title: const Text('GitHub 仓库'),
                    subtitle: const Text('github.com/StarsSeaX/Mangalaxy'),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 20),
                    onTap: _openRepo,
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    key: const ValueKey('me-check-update'),
                    leading: Icon(
                      Icons.system_update_alt_rounded,
                      color: scheme.primary,
                    ),
                    title: const Text('检查新版本'),
                    subtitle: Text(updateSubtitle),
                    trailing: _checking || _updating
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded, size: 20),
                    onTap: _checking || _updating ? null : _checkUpdate,
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: const Text('关于 Mangalaxy'),
                    subtitle: Text('版本 $appVersion'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
