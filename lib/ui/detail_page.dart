import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/comic_source.dart';
import '../data/download_manager.dart';
import '../data/local_store.dart';
import '../data/source_registry.dart';
import '../models.dart';
import 'downloads_page.dart';
import 'reader_page.dart';
import 'search_results_page.dart';
import 'widgets.dart';

class DetailPage extends StatefulWidget {
  final Comic comic;
  final LocalStore store;

  const DetailPage({super.key, required this.comic, required this.store});

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  /// 作品所属数据源；原源被删除时为 null，展示「数据源已删除」页面。
  late final ComicSource? _src;
  late final String _sourceId;
  late final String _sourceName;

  bool get _missingSource => _src == null;

  /// 绑定了来源的漫画对象：写书架 / 进度 / 打开阅读器都用它。
  Comic get _comic {
    if (widget.comic.sourceId == _sourceId &&
        widget.comic.sourceName == _sourceName) {
      return widget.comic;
    }
    return widget.comic.withSource(_sourceId, sourceName: _sourceName);
  }

  ComicSource get _activeSrc => SourceRegistry.instance.active();

  List<Chapter> _chapters = [];
  String _note = '';
  bool _loading = true;
  String _error = '';
  int _reload = 0;

  /// 详情补充信息（状态 / 更新时间 / 简介 / 标签）；加载失败保持 null，回退到列表数据。
  ComicDetail? _detail;

  /// 可选版本分组（全部 / 单行本 / 其它汉化版 …）与当前选中项。
  List<ChapterGroup> _groups = const [];
  String _activeGroup = '';
  bool _switchingGroup = false;

  /// 「全部」分组（来源默认分组）的目录与分组 key：
  /// 书架最新话快照、加入书架基准只认它，查看 / 切换其他分组不影响。
  List<Chapter> _defaultChapters = const [];
  bool _defaultLoaded = false;
  String _defaultGroupKey = '';

  /// 已选中的作者名 / 标签（可多选，点搜索按钮按已选条件查找相关作品）。
  final Set<String> _selectedAuthors = {};
  final Set<String> _selectedTags = {};

  @override
  void initState() {
    super.initState();
    final reg = SourceRegistry.instance;
    final sid = widget.comic.sourceId;
    if (sid.isNotEmpty) {
      final resolved = reg.sourceById(sid);
      _src = resolved;
      _sourceId = sid;
      _sourceName = resolved?.displayName ?? widget.comic.sourceName;
    } else {
      final a = reg.active();
      _src = a;
      _sourceId = a.id;
      _sourceName = a.displayName;
    }
    if (_src == null) {
      _loading = false;
    } else {
      _load();
    }
  }

  Future<void> _load({String? group}) async {
    final src = _src;
    if (src == null) return;
    final seq = ++_reload;
    final switching = group != null;
    setState(() {
      _loading = !switching;
      _switchingGroup = switching;
      _error = '';
    });
    if (!switching && _detail == null) unawaited(_loadDetail(src));
    try {
      final cl = switching
          ? await src.chapters(_comic, group: group)
          : await src.chapters(_comic);
      if (!mounted || seq != _reload) return;
      final isDefault =
          !switching ||
          (_defaultLoaded &&
              _defaultGroupKey.isNotEmpty &&
              group == _defaultGroupKey);
      setState(() {
        _chapters = cl.items;
        _note = cl.note;
        if (cl.groups.isNotEmpty) _groups = cl.groups;
        _activeGroup = cl.activeGroup.isNotEmpty
            ? cl.activeGroup
            : (group ?? _activeGroup);
        if (isDefault) {
          _defaultChapters = cl.items;
          _defaultLoaded = true;
          if (cl.activeGroup.isNotEmpty) {
            _defaultGroupKey = cl.activeGroup;
          } else if (cl.groups.isNotEmpty) {
            _defaultGroupKey = cl.groups.first.key;
          }
          if (_activeGroup.isEmpty) _activeGroup = _defaultGroupKey;
        }
        _loading = false;
        _switchingGroup = false;
      });
      // 已在书架：只有「全部」分组的目录加载才同步最新话快照，
      // 查看 / 切换其他分组不写入书架（避免子分组污染「有新章节」）。
      if (isDefault &&
          _defaultChapters.isNotEmpty &&
          widget.store.inShelf(_comic.pw, sourceId: _sourceId)) {
        widget.store.updateShelfComic(
          _enrichedComic,
          catalog: List<Chapter>.of(_defaultChapters),
        );
      }
    } catch (e) {
      if (!mounted || seq != _reload) return;
      setState(() {
        _error = e is SourceException ? e.message : '$e';
        _loading = false;
        _switchingGroup = false;
      });
    }
  }

  /// 已加载详情（状态 / 简介 / 标签 / 最新章节）后的漫画快照：写书架 / 历史时
  /// 一起存下，这样书架筛选与「有新章节」不需要再回源。
  Comic get _enrichedComic {
    var c = _comic;
    final d = _detail;
    if (d != null && !d.isEmpty) c = c.withDetail(d);
    // 只用「全部」分组最新话：子分组的最后一话不能写回书架或作为加入基准。
    if (_defaultChapters.isNotEmpty) {
      final latest = _defaultChapters.last;
      c = c.withLatestChapter(
        cid: latest.cid,
        chapterName: latest.name,
        chapterCount: _defaultChapters.length,
      );
    }
    return c;
  }

  /// 当前详情页展示的是否为「全部」分组（只有它打开阅读器会参与书架最新话标记）。
  bool get _isDefaultGroupView {
    if (!_defaultLoaded) return true;
    if (_groups.length <= 1) return true;
    return _activeGroup == _defaultGroupKey;
  }

  /// 详情补充信息与目录并行加载；失败只保留列表数据里的简介 / 标签，不打断目录。
  Future<void> _loadDetail(ComicSource src) async {
    try {
      final d = await src.detail(_comic);
      if (!mounted || src != _src || d == null || d.isEmpty) return;
      setState(() => _detail = d);
      // 已在书架：把详情里的状态 / 简介 / 标签同步回书架记录
      if (widget.store.inShelf(_comic.pw, sourceId: _sourceId)) {
        widget.store.updateShelfComic(
          _enrichedComic,
          catalog: _defaultChapters.isEmpty
              ? null
              : List<Chapter>.of(_defaultChapters),
        );
      }
    } catch (_) {
      // 详情接口限流等情况：静默忽略
    }
  }

  void _retry() {
    setState(() => _error = '');
    if (_groups.length > 1 && _activeGroup.isNotEmpty) {
      _load(group: _activeGroup);
    } else {
      _load();
    }
  }

  void _selectGroup(String key) {
    if (key == _activeGroup || _switchingGroup) return;
    _load(group: key);
  }

  Future<void> _toggleShelf() async {
    final comic = _enrichedComic;
    if (widget.store.inShelf(comic.pw, sourceId: comic.sourceId)) {
      // 已在书架：移出前先弹出确认小窗（封面 + 名字 + 作者）
      final ok = await confirmRemoveFromShelf(context, comic);
      if (!ok || !mounted) return;
      widget.store.removeFromShelf(comic.pw, sourceId: comic.sourceId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已移出书架'),
          duration: Duration(milliseconds: 1500),
        ),
      );
      return;
    }
    widget.store.toggleShelf(comic);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已加入书架'),
        duration: Duration(milliseconds: 1500),
      ),
    );
  }

  /// 是否读到这一话：优先对 cid；迁移数据源后 cid 变了则按章节名兜底。
  bool _progressOn(Chapter ch, Progress? p) {
    if (p == null) return false;
    if (p.cid == ch.cid) return true;
    if (p.chapterName.isEmpty || p.chapterName != ch.name) return false;
    return !_chapters.any((c) => c.cid == p.cid);
  }

  Chapter? _progressChapter(Progress? p) {
    if (p == null) return null;
    for (final c in _chapters) {
      if (c.cid == p.cid) return c;
    }
    if (p.chapterName.isNotEmpty) {
      for (final c in _chapters) {
        if (c.name == p.chapterName) return c;
      }
    }
    return null;
  }

  void _continueReading() {
    if (_chapters.isEmpty) return;
    final p = widget.store.progress(widget.comic.pw, sourceId: _sourceId);
    final ch = _progressChapter(p) ?? _chapters.first;
    final page = (p != null && _progressOn(ch, p)) ? p.page : 0;
    _openReader(ch, page);
  }

  void _openReader(Chapter chapter, int page) {
    final idx = _chapters.indexWhere((c) => c.cid == chapter.cid);
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => ReaderPage(
              comic: _enrichedComic,
              chapter: chapter,
              chapterIndex: idx < 0 ? 0 : idx,
              chapters: _chapters,
              startPage: page,
              store: widget.store,
              defaultGroup: _isDefaultGroupView,
            ),
          ),
        )
        .then((_) {
          if (mounted) setState(() {});
        });
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  }

  /// 作者（可多选）、年份。
  Widget _metaLine(ColorScheme scheme, Comic c) {
    final names = splitAuthors(c.author);
    final metaStyle = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final items = <Widget>[];
    if (names.isEmpty) {
      items.add(Text('佚名', style: metaStyle));
    } else {
      for (final name in names) {
        items.add(_authorChip(scheme, name));
      }
    }
    if (c.year > 0) items.add(Text('· ${c.year}', style: metaStyle));
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: items,
    );
  }

  void _toggleAuthor(String name) {
    setState(() {
      if (!_selectedAuthors.remove(name)) _selectedAuthors.add(name);
    });
  }

  void _toggleTag(String tag) {
    setState(() {
      if (!_selectedTags.remove(tag)) _selectedTags.add(tag);
    });
  }

  /// 可点选的作者胶囊：选中高亮，再点取消。
  Widget _authorChip(ColorScheme scheme, String name) {
    final selected = _selectedAuthors.contains(name);
    final fg = selected ? scheme.onPrimaryContainer : scheme.primary;
    return Material(
      key: ValueKey('author-select-$name'),
      color: selected
          ? scheme.primaryContainer
          : scheme.surfaceContainerHighest,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _toggleAuthor(name),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(Icons.check_rounded, size: 12, color: fg),
                const SizedBox(width: 2),
              ],
              Text(
                name,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 可点选的标签胶囊：选中高亮，再点取消。
  Widget _tagChip(ColorScheme scheme, String tag) {
    final selected = _selectedTags.contains(tag);
    final fg = selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;
    return Material(
      key: ValueKey('detail-tag-$tag'),
      color: selected ? scheme.primaryContainer : Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _toggleTag(tag),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(Icons.check_rounded, size: 12, color: scheme.primary),
                const SizedBox(width: 2),
              ],
              Text(
                tag,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 当前展示的标签（最多 10 个）。
  List<String> get _displayTags => _tagList.take(10).toList();

  /// 已选作者（按作品里的作者顺序，带作者标识）。
  List<({String name, String key})> _selectedAuthorPairs() {
    final c = _comic;
    final names = splitAuthors(c.author);
    final keys = c.authorKeys;
    final out = <({String name, String key})>[];
    for (var i = 0; i < names.length; i++) {
      final n = names[i];
      if (!_selectedAuthors.contains(n)) continue;
      out.add((name: n, key: i < keys.length ? keys[i] : ''));
    }
    return out;
  }

  /// 已选标签（按展示顺序）。
  List<String> _selectedTagList() => [
    for (final t in _displayTags)
      if (_selectedTags.contains(t)) t,
  ];

  String _selectionSummary() {
    final authors = _selectedAuthorPairs().map((e) => e.name).toList();
    final tags = _selectedTagList();
    if (authors.isEmpty && tags.isEmpty) return '点击作者或标签可多选，再点右侧搜索相关作品';
    return '已选：${[for (final a in authors) '作者 $a', for (final t in tags) '#$t'].join('、')}';
  }

  /// 按已选作者 / 标签组合搜索相关作品。
  void _searchSelected() {
    final authors = _selectedAuthorPairs();
    final tags = _selectedTagList();
    if (authors.isEmpty && tags.isEmpty) return;
    final criteria = SearchCriteria(
      authors: [for (final a in authors) a.name],
      authorKeys: [for (final a in authors) a.key],
      tags: tags,
    );
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            SearchResultsPage(store: widget.store, criteria: criteria),
      ),
    );
  }

  void _startDownload(Chapter ch) {
    final queued = DownloadManager.instance.enqueue(_comic, ch, source: _src);
    _toast(queued ? '已加入下载队列' : '已在下载或已下载');
  }

  Future<void> _searchInCurrentSource() async {
    final picked = await Navigator.of(context).push<Comic>(
      MaterialPageRoute(
        builder: (_) => SearchResultsPage(
          store: widget.store,
          query: widget.comic.name,
          type: SearchType.title,
          migrateFrom: widget.comic,
          title: '迁移《${widget.comic.name}》',
        ),
      ),
    );
    if (!mounted || picked == null) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => DetailPage(comic: picked, store: widget.store),
      ),
    );
  }

  void _openSameIdInCurrent() {
    final active = _activeSrc;
    final target = widget.comic.withSource(
      active.id,
      sourceName: active.displayName,
    );
    widget.store.migrateComic(widget.comic, target);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => DetailPage(comic: target, store: widget.store),
      ),
    );
  }

  Future<void> _removeFromShelfAndBack() async {
    final ok = await confirmRemoveFromShelf(context, widget.comic);
    if (!ok || !mounted) return;
    widget.store.removeFromShelf(
      widget.comic.pw,
      sourceId: widget.comic.sourceId,
    );
    Navigator.of(context).pop();
  }

  Widget _missingBody(ColorScheme scheme) {
    final name = widget.comic.sourceName.isNotEmpty
        ? widget.comic.sourceName
        : widget.comic.sourceId;
    final inShelf = widget.store.inShelf(
      widget.comic.pw,
      sourceId: widget.comic.sourceId,
    );
    final active = _activeSrc;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
      children: [
        Icon(Icons.source_outlined, size: 56, color: scheme.error),
        const SizedBox(height: 14),
        Text(
          '数据源已删除',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '《${widget.comic.name}》保存在数据源「$name」，该数据源已被删除，暂时无法加载目录或阅读。'
          '可以把它迁移到当前数据源「${active.displayName}」。',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            height: 1.55,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 22),
        FilledButton.icon(
          key: const ValueKey('missing-source-search'),
          onPressed: _searchInCurrentSource,
          icon: const Icon(Icons.search_rounded),
          label: const Text('在当前数据源搜索同名作品'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey('missing-source-same-id'),
          onPressed: _openSameIdInCurrent,
          icon: const Icon(Icons.link_rounded),
          label: Text('用相同作品 ID 在「${active.displayName}」打开'),
        ),
        if (inShelf) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const ValueKey('missing-source-remove'),
            onPressed: _removeFromShelfAndBack,
            icon: const Icon(Icons.bookmark_remove_outlined),
            label: const Text('移出书架'),
          ),
        ],
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('返回'),
        ),
      ],
    );
  }

  Future<void> _onDownloadTap(Chapter ch, DownloadTask? task) async {
    switch (task?.state) {
      case DownloadState.done:
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('删除下载'),
            content: Text('确定删除《${widget.comic.name}》${ch.name} 的离线文件吗？'),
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
        if (ok == true && task != null) {
          await DownloadManager.instance.delete(task.id);
          _toast('已删除下载');
        }
      case DownloadState.downloading:
      case DownloadState.queued:
        _toast('正在下载中');
      case DownloadState.failed:
      case null:
        _startDownload(ch);
    }
  }

  Widget _downloadButton(Chapter ch, DownloadTask? task, ColorScheme scheme) {
    final Widget icon;
    switch (task?.state) {
      case DownloadState.done:
        icon = Icon(Icons.download_done, size: 20, color: scheme.primary);
      case DownloadState.downloading:
        icon = SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            value: task!.progress,
          ),
        );
      case DownloadState.queued:
        icon = Icon(Icons.schedule, size: 19, color: scheme.onSurfaceVariant);
      case DownloadState.failed:
        icon = Icon(Icons.error_outline, size: 19, color: scheme.error);
      case null:
        icon = Icon(
          Icons.download_outlined,
          size: 20,
          color: scheme.onSurfaceVariant,
        );
    }
    return IconButton(
      onPressed: () => _onDownloadTap(ch, task),
      icon: icon,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      visualDensity: VisualDensity.compact,
      iconSize: 20,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: Listenable.merge([widget.store, DownloadManager.instance]),
      builder: (context, _) {
        final inShelf = widget.store.inShelf(_comic.pw, sourceId: _sourceId);
        final progress = widget.store.progress(
          widget.comic.pw,
          sourceId: _sourceId,
        );
        return Scaffold(
          appBar: AppBar(
            title: Text(
              widget.comic.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              IconButton(
                tooltip: '下载管理',
                icon: const Icon(Icons.download_for_offline_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => DownloadsPage(store: widget.store),
                  ),
                ),
              ),
              IconButton(
                tooltip: inShelf ? '移出书架' : '加入书架',
                icon: Icon(inShelf ? Icons.bookmark : Icons.bookmark_border),
                onPressed: _toggleShelf,
              ),
            ],
          ),
          body: _missingSource
              ? _missingBody(scheme)
              : CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: _header(scheme, progress, inShelf),
                    ),
                    if (_loading)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 40),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                      )
                    else if (_error.isNotEmpty)
                      SliverToBoxAdapter(
                        child: EmptyBox(
                          '目录加载失败：$_error',
                          actionLabel: '重试',
                          onAction: _retry,
                        ),
                      )
                    else ...[
                      if (_groups.length > 1)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                            child: _groupChips(scheme),
                          ),
                        ),
                      if (_switchingGroup)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
                            child: LinearProgressIndicator(minHeight: 2),
                          ),
                        ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                          child: Row(
                            children: [
                              Text(
                                '目录',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${_chapters.length} 话',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                _src!.displayName,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_note.isNotEmpty)
                        SliverToBoxAdapter(
                          child: HintText(
                            _note,
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                          ),
                        ),
                      SliverList.builder(
                        itemCount: _chapters.length,
                        itemBuilder: (ctx, i) {
                          final ch = _chapters[i];
                          final here = _progressOn(ch, progress);
                          final lang = ch.lang.isNotEmpty && ch.lang != 'zh'
                              ? ' · ${langName(ch.lang)}'
                              : '';
                          final task = DownloadManager.instance.taskFor(
                            widget.comic.pw,
                            ch.cid,
                          );
                          return ListTile(
                            dense: true,
                            visualDensity: const VisualDensity(vertical: -2),
                            leading: SizedBox(
                              width: 30,
                              child: Text(
                                '${i + 1}',
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            title: Text(
                              ch.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                color: here ? scheme.primary : scheme.onSurface,
                              ),
                            ),
                            subtitle: here || lang.isNotEmpty
                                ? Text(
                                    '${here ? '上次读到第 ${(progress!.page + 1)} 页' : ''}${here && lang.isNotEmpty ? ' · ' : ''}${lang.isEmpty ? '' : lang.replaceFirst(' · ', '')}'
                                        .replaceFirst(RegExp(r'^ · '), ''),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  )
                                : null,
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (here)
                                  Icon(
                                    Icons.bookmark,
                                    size: 16,
                                    color: scheme.primary,
                                  ),
                                const SizedBox(width: 4),
                                _downloadButton(ch, task, scheme),
                              ],
                            ),
                            onTap: () =>
                                _openReader(ch, here ? progress!.page : 0),
                          );
                        },
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 28)),
                    ],
                  ],
                ),
        );
      },
    );
  }

  /// 最新章节（固定取「全部」分组，目录按从早到晚排列，最后一话即最新话）。
  Chapter? get _latestChapter =>
      _defaultChapters.isEmpty ? null : _defaultChapters.last;

  /// 合并详情接口与列表数据的展示字段（详情加载失败时退化为列表里已有的简介 / 标签）。
  String get _statusText {
    final fromDetail = normalizeStatusText(_detail?.status);
    if (fromDetail.isNotEmpty) return fromDetail;
    return normalizeStatusText(widget.comic.status);
  }

  String get _updatedText => _detail?.updatedAt ?? '';

  String get _briefText {
    final fromDetail = _detail?.brief ?? '';
    if (fromDetail.trim().isNotEmpty) return fromDetail.trim();
    return widget.comic.brief;
  }

  List<String> get _tagList {
    final fromDetail = _detail?.tags ?? const <String>[];
    if (fromDetail.isNotEmpty) return fromDetail;
    return widget.comic.tags;
  }

  /// 可选版本分组（全部 / 单行本 / 其它汉化版 …）。
  Widget _groupChips(ColorScheme scheme) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final g in _groups)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _groupChip(scheme, g),
            ),
        ],
      ),
    );
  }

  Widget _groupChip(ColorScheme scheme, ChapterGroup g) {
    final selected = g.key == _activeGroup;
    final fg = selected ? scheme.onPrimary : scheme.onSurfaceVariant;
    return Material(
      key: ValueKey('chapter-group-${g.key}'),
      color: selected ? scheme.primary : scheme.surfaceContainerHighest,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _switchingGroup ? null : () => _selectGroup(g.key),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Text(
            g.name,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(ColorScheme scheme, Progress? progress, bool inShelf) {
    final c = widget.comic;
    final pChapter = _progressChapter(progress);
    final canContinue = _chapters.isNotEmpty;
    final status = _statusText;
    final updated = _updatedText;
    final statusLine = [
      if (status.isNotEmpty) status,
      if (updated.isNotEmpty) '更新 $updated',
    ].join(' · ');
    final brief = _briefText;
    final tags = _displayTags;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Cover(c.cover, width: 112, height: 160, radius: 14),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.name,
                      style: TextStyle(
                        fontSize: 20,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    if (statusLine.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          statusLine,
                          key: const ValueKey('detail-status'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: _metaLine(scheme, c),
                    ),
                    if (_latestChapter != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '最新章节：${_latestChapter!.name}',
                          key: const ValueKey('detail-latest-chapter'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (brief.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                brief,
                key: const ValueKey('detail-brief'),
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.55,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          if (tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final tag in tags) _tagChip(scheme, tag)],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _selectionSummary(),
                    key: const ValueKey('detail-selection-summary'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  key: const ValueKey('detail-search-selected'),
                  onPressed: (_selectedAuthors.isEmpty && _selectedTags.isEmpty)
                      ? null
                      : _searchSelected,
                  icon: const Icon(Icons.search_rounded, size: 17),
                  label: const Text('搜索'),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: canContinue ? _continueReading : null,
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: Text(
                    progress == null || pChapter == null
                        ? '开始阅读'
                        : '继续阅读 · ${pChapter.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: _toggleShelf,
                icon: Icon(
                  inShelf ? Icons.bookmark : Icons.bookmark_border,
                  size: 18,
                ),
                label: Text(inShelf ? '已在书架' : '加入书架'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
