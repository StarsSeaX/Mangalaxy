import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/bounded_pool.dart';
import '../data/comic_source.dart';
import '../data/local_store.dart';
import '../data/source_registry.dart';
import '../models.dart';
import 'detail_page.dart';
import 'reader_page.dart';
import 'shelf_3d.dart';
import 'shelf_3d_geometry.dart';
import 'widgets.dart';

/// 书架里的一条记录（作品 + 原始书架序号 + 阅读进度 + 所属数据源）。
class _ShelfEntry {
  final Comic comic;
  final int order;
  final Progress? progress;

  /// 解析后的来源（旧数据无来源标记时跟随当前源）。
  final String sourceId;
  final String sourceName;
  final ComicSource? source;

  /// 记录的来源数据源已被删除。
  final bool sourceMissing;

  /// 来源与当前激活数据源不同（需要展示来源角标）。
  final bool isCrossSource;

  const _ShelfEntry({
    required this.comic,
    required this.order,
    this.progress,
    this.sourceId = '',
    this.sourceName = '',
    this.source,
    this.sourceMissing = false,
    this.isCrossSource = false,
  });
}

class ShelfPage extends StatefulWidget {
  final LocalStore store;

  const ShelfPage({super.key, required this.store});

  @override
  State<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends State<ShelfPage>
    with SingleTickerProviderStateMixin {
  static const double _stageNominalHeight = 500;

  late final AnimationController _anim;
  double _animStart = 0;
  double _animTarget = 0;

  /// 3D 书架连续 focus（整数时正对某本书，小数表示动画/拖拽中间态）。
  double _focus = 0;
  bool _scrubbing = false;

  String _filter = 'all';
  String _sort = 'recent';
  String? _continuingPw;

  /// 书架内搜索：只在已收藏作品中查找（不访问网络）。
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  SearchType _searchType = SearchType.title;

  static final RegExp _searchSeparator = RegExp(r'[,，、;；\s]+');

  /// 旧书架记录没有连载状态：进入书架时逐条补拉详情并回写，失败过一段时间再重试。
  static const int _statusSyncRetryMs = 10 * 60 * 1000;
  final Map<String, int> _statusSyncTriedAt = {};
  bool _syncingStatus = false;
  bool _statusSyncScheduled = false;

  /// 最新话快照同步：进入书架时逐条刷新并写回书架，用于「有新章节」筛选。
  /// 同一作品在 TTL 内不重复请求，失败也等 TTL 后再试，避免频繁打扰源站。
  static const int _chapterSyncTtlMs = 30 * 60 * 1000;

  /// 后台同步的并发请求数上限：比串行快数倍，又不会一次压垮源站。
  static const int _statusSyncConcurrency = 2;
  static const int _chapterSyncConcurrency = 4;
  final Map<String, int> _chapterSyncAt = {};
  bool _syncingChapters = false;
  bool _chapterSyncScheduled = false;

  /// 当前展示的条目（每次 build 计算，供手势回调使用）。
  List<_ShelfEntry> _entries = const [];

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(_onAnimTick);
    SourceRegistry.instance.addListener(_onRegistryChanged);
  }

  void _onRegistryChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    SourceRegistry.instance.removeListener(_onRegistryChanged);
    _anim.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onAnimTick() {
    if (!mounted) return;
    final v = Curves.easeOutCubic.transform(_anim.value);
    setState(() {
      _focus = _animStart + (_animTarget - _animStart) * v;
      if (_anim.status == AnimationStatus.completed) {
        _focus = _animTarget.roundToDouble();
      }
    });
  }

  void _resetFocus() {
    _anim.stop();
    _focus = 0;
    _scrubbing = false;
  }

  void _animateTo(double target) {
    final count = _entries.length;
    if (count == 0) return;
    final maxFocus = (count - 1).toDouble();
    final t = target.round().clamp(0, count - 1).toDouble();
    _anim.stop();
    _scrubbing = false;
    _animStart = _focus.clamp(0.0, maxFocus);
    _animTarget = t.clamp(0.0, maxFocus);
    if ((_animStart - _animTarget).abs() < 0.001) {
      setState(() => _focus = _animTarget);
      return;
    }
    final delta = (_animTarget - _animStart).abs();
    _anim.duration = Duration(
      milliseconds: (140 + 90 * delta).clamp(160, 420).round(),
    );
    _anim.forward(from: 0);
  }

  void _onDragFocusDelta(double delta) {
    final count = _entries.length;
    if (count <= 1) return;
    _anim.stop();
    setState(() {
      _scrubbing = false;
      _focus = (_focus + delta).clamp(0.0, (count - 1).toDouble());
    });
  }

  void _onScrubTo(double fraction) {
    final count = _entries.length;
    if (count == 0) return;
    _anim.stop();
    setState(() {
      _scrubbing = true;
      _focus = Shelf3dSnapPhysics.fractionToFocus(fraction, count);
    });
  }

  void _onScrubEnd() {
    _animateTo(_focus);
  }

  // ---------------------------------------------------------------- 数据

  List<_ShelfEntry> _allEntries(LocalStore store) {
    final reg = SourceRegistry.instance;
    final activeId = reg.activeId;
    final shelf = store.shelf;
    final out = <_ShelfEntry>[];
    for (var i = 0; i < shelf.length; i++) {
      final c = shelf[i];
      final info = reg.sourceOfComic(c);
      final src = reg.sourceById(info.id);
      // 只有在明确记录了来源、且该来源已不在注册表里时才算「源已删除」；
      // 旧数据没有来源标记时跟随当前源。
      final missing = c.sourceId.isNotEmpty && src == null;
      final cross =
          c.sourceId.isNotEmpty && activeId.isNotEmpty && info.id != activeId;
      out.add(
        _ShelfEntry(
          comic: c,
          order: i + 1,
          progress: store.progress(c.pw, sourceId: info.id),
          sourceId: info.id,
          sourceName: info.name,
          source: src,
          sourceMissing: missing,
          isCrossSource: cross,
        ),
      );
    }
    return out;
  }

  String _entryKey(_ShelfEntry e) => '${e.sourceId}|${e.comic.pw}';

  bool _needsStatus(_ShelfEntry e, int now) =>
      e.comic.status.isEmpty &&
      e.source != null &&
      e.comic.pw.isNotEmpty &&
      now - (_statusSyncTriedAt[_entryKey(e)] ?? 0) > _statusSyncRetryMs;

  /// 排一次后台状态补全（在帧后执行，不阻塞界面）。
  void _scheduleStatusSync(List<_ShelfEntry> all) {
    if (_syncingStatus || _statusSyncScheduled) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final pending = all.where((e) => _needsStatus(e, now)).toList();
    if (pending.isEmpty) return;
    _statusSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _statusSyncScheduled = false;
      if (!mounted || _syncingStatus) return;
      unawaited(_syncMissingStatuses(pending));
    });
  }

  /// 取当前书架里对应条目的最新快照（并发同步时避免用旧快照覆盖别的同步结果）。
  Comic _currentShelfComic(_ShelfEntry e) {
    for (final c in widget.store.shelf) {
      if (c.pw == e.comic.pw &&
          (e.sourceId.isEmpty ||
              c.sourceId.isEmpty ||
              c.sourceId == e.sourceId)) {
        return c;
      }
    }
    return e.comic;
  }

  /// 调用各源详情补连载状态：有界并发，单条失败不打断其它作品。
  Future<void> _syncMissingStatuses(List<_ShelfEntry> pending) async {
    if (_syncingStatus) return;
    _syncingStatus = true;
    if (mounted) setState(() {});
    try {
      await runBoundedPool(
        pending,
        (e) async {
          final src = e.source;
          if (src == null) return;
          _statusSyncTriedAt[_entryKey(e)] =
              DateTime.now().millisecondsSinceEpoch;
          if (!widget.store.inShelf(e.comic.pw, sourceId: e.sourceId)) return;
          try {
            final d = await src.detail(_currentShelfComic(e));
            if (d == null || d.isEmpty) return;
            widget.store.updateShelfComic(_currentShelfComic(e).withDetail(d));
          } catch (_) {
            // 单条失败（限流 / 网络）不打断其它作品，下次进入书架或点重试再补
          }
        },
        concurrency: _statusSyncConcurrency,
        shouldContinue: () => mounted,
      );
    } finally {
      _syncingStatus = false;
      if (mounted) setState(() {});
    }
  }

  void _retryStatusSync() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final all = _allEntries(widget.store);
    for (final e in all) {
      if (e.comic.status.isEmpty) _statusSyncTriedAt.remove(_entryKey(e));
    }
    final pending = all.where((e) => _needsStatus(e, now)).toList();
    if (pending.isEmpty || _syncingStatus) return;
    unawaited(_syncMissingStatuses(pending));
  }

  bool _needsChapterSync(_ShelfEntry e, int now) =>
      e.source != null &&
      e.comic.pw.isNotEmpty &&
      now - (_chapterSyncAt[_entryKey(e)] ?? 0) > _chapterSyncTtlMs;

  /// 排一次后台最新章节刷新（不阻塞界面）。
  void _scheduleChapterSync(List<_ShelfEntry> all) {
    if (_syncingChapters || _chapterSyncScheduled) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final pending = all.where((e) => _needsChapterSync(e, now)).toList();
    if (pending.isEmpty) return;
    _chapterSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _chapterSyncScheduled = false;
      if (!mounted || _syncingChapters) return;
      unawaited(_syncLatestChapters(pending));
    });
  }

  /// 拉目录取最新话（按源内顺序取最后一话）并写回书架快照：有界并发。
  /// 最新话与阅读进度决定是否「有新章节」：读过最新话后自动消失。
  Future<void> _syncLatestChapters(List<_ShelfEntry> pending) async {
    if (_syncingChapters) return;
    _syncingChapters = true;
    if (mounted) setState(() {});
    try {
      await runBoundedPool(
        pending,
        (e) async {
          final src = e.source;
          if (src == null) return;
          _chapterSyncAt[_entryKey(e)] = DateTime.now().millisecondsSinceEpoch;
          if (!widget.store.inShelf(e.comic.pw, sourceId: e.sourceId)) return;
          try {
            // 只拉「全部」分组目录：其他分组的更新不参与「有新章节」。
            final cl = await src.chapters(_currentShelfComic(e));
            if (cl.items.isEmpty) return;
            final latest = cl.items.last;
            widget.store.updateShelfComic(
              _currentShelfComic(e).withLatestChapter(
                cid: latest.cid,
                chapterName: latest.name,
                chapterCount: cl.items.length,
              ),
              catalog: List<Chapter>.of(cl.items),
            );
          } catch (_) {
            // 单条失败（限流 / 网络）不打断其它作品；TTL 后再次进入书架会重试
          }
        },
        concurrency: _chapterSyncConcurrency,
        shouldContinue: () => mounted,
      );
    } finally {
      _syncingChapters = false;
      if (mounted) setState(() {});
    }
  }

  void _retryChapterSync() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final all = _allEntries(widget.store);
    for (final e in all) {
      if (!e.comic.hasLatestChapter) _chapterSyncAt.remove(_entryKey(e));
    }
    final pending = all.where((e) => _needsChapterSync(e, now)).toList();
    if (pending.isEmpty || _syncingChapters) return;
    unawaited(_syncLatestChapters(pending));
  }

  /// 搜索关键词：按空格 / 逗号 / 顿号 / 分号分隔，多个词取交集；
  /// 统一去掉首尾空白并折叠繁简、大小写。
  List<String> _searchTokens() {
    final out = <String>[];
    for (final raw in _searchQuery.split(_searchSeparator)) {
      var part = raw.trim();
      if (_searchType == SearchType.tag) {
        part = part.replaceFirst(RegExp(r'^#+'), '').trim();
      }
      final token = normalizeTagName(part);
      if (token.isNotEmpty) out.add(token);
    }
    return out;
  }

  /// 书架内搜索命中：按当前搜索类型匹配，多个关键词全部命中才保留。
  /// - 作品名：每个词都出现在作品名中（子串匹配）
  /// - 作者名：每个词都与作品中某一位作者名一致（多作者取交集）
  /// - 标签：每个词都与作品某个标签一致（多标签取交集）
  bool _matchesSearch(_ShelfEntry e) {
    final tokens = _searchTokens();
    if (tokens.isEmpty) return true;
    switch (_searchType) {
      case SearchType.title:
        final name = normalizeTagName(e.comic.name);
        return tokens.every(name.contains);
      case SearchType.author:
        final authors = splitAuthors(e.comic.author)
            .map(normalizeTagName)
            .toSet();
        return tokens.every(authors.contains);
      case SearchType.tag:
        final tags = e.comic.tags.map(normalizeTagName).toSet();
        return tokens.every(tags.contains);
    }
  }

  void _setSearchType(SearchType type) {
    if (_searchType == type) return;
    setState(() {
      _searchType = type;
      _resetFocus();
    });
  }

  void _onSearchChanged(String value) {
    setState(() {
      _searchQuery = value;
      _resetFocus();
    });
  }

  void _clearSearch() {
    _searchCtrl.clear();
    setState(() {
      _searchQuery = '';
      _resetFocus();
    });
  }

  bool _matchesFilter(_ShelfEntry e) {
    final status = normalizeStatusText(e.comic.status);
    switch (_filter) {
      case 'reading':
        return e.progress != null;
      case 'new':
        return e.comic.hasNewChapters;
      case 'ongoing':
        return status.contains('连载');
      case 'completed':
        return status.contains('完');
      default:
        return true;
    }
  }

  List<_ShelfEntry> _visibleEntries(List<_ShelfEntry> all) {
    final filtered = all
        .where((e) => _matchesFilter(e) && _matchesSearch(e))
        .toList();
    switch (_sort) {
      case 'added':
        return filtered;
      case 'name':
        filtered.sort((a, b) {
          final r = a.comic.name.toLowerCase().compareTo(
            b.comic.name.toLowerCase(),
          );
          return r != 0 ? r : a.order.compareTo(b.order);
        });
        return filtered;
      case 'recent':
      default:
        final reading = filtered.where((e) => e.progress != null).toList()
          ..sort((a, b) {
            final r = b.progress!.updatedAt.compareTo(a.progress!.updatedAt);
            return r != 0 ? r : a.order.compareTo(b.order);
          });
        final rest = filtered.where((e) => e.progress == null).toList();
        return [...reading, ...rest];
    }
  }

  /// 3D 书架「最近在读」名单：全书架里读过（有进度）的作品按最近阅读时间倒序，
  /// 最多取 [shelfContinueReadingLimit]（8）本 —— 与 Wenku8 的 `continueReadingItems` 一致。
  /// 只看全书架（不受当前筛选影响），避免筛掉最近读的书后把许久未读的误标成绿色。
  List<String> _continueReadingIds(List<_ShelfEntry> all) {
    final reading = all.where((e) => e.progress != null).toList()
      ..sort((a, b) {
        final r = b.progress!.updatedAt.compareTo(a.progress!.updatedAt);
        return r != 0 ? r : a.order.compareTo(b.order);
      });
    return [
      for (final e in reading.take(shelfContinueReadingLimit)) e.comic.pw,
    ];
  }

  int _countFor(List<_ShelfEntry> all, String filter) {
    return switch (filter) {
      'reading' => all.where((e) => e.progress != null).length,
      'new' => all.where((e) => e.comic.hasNewChapters).length,
      'ongoing' =>
        all
            .where((e) => normalizeStatusText(e.comic.status).contains('连载'))
            .length,
      'completed' =>
        all
            .where((e) => normalizeStatusText(e.comic.status).contains('完'))
            .length,
      _ => all.length,
    };
  }

  String _filterLabel(String filter) {
    return switch (filter) {
      'reading' => '在读',
      'new' => '有新章节',
      'ongoing' => '连载中',
      'completed' => '已完结',
      _ => '全部',
    };
  }

  String _sortLabel(String sort) {
    return switch (sort) {
      'added' => '书架顺序',
      'name' => '按书名',
      _ => '最近阅读',
    };
  }

  double _progressFraction(Progress p) {
    // 目录总页数未知，用页码做一个保守的视觉进度条。
    return ((p.page + 1) / 24).clamp(0.15, 1.0);
  }

  // ---------------------------------------------------------------- 行为

  void _openDetail(Comic c) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DetailPage(comic: c, store: widget.store),
      ),
    );
  }

  Future<void> _continueComic(_ShelfEntry entry) async {
    final c = entry.comic;
    if (_continuingPw != null) return;
    setState(() => _continuingPw = c.pw);
    final src = entry.source;
    if (src == null) {
      // 原数据源已被删除：去详情页走「搜索同名 / 重新关联 / 移出书架」
      setState(() => _continuingPw = null);
      _openDetail(c);
      return;
    }
    final comic = c.sourceId.isEmpty || c.sourceName.isEmpty
        ? c.withSource(src.id, sourceName: src.displayName)
        : c;
    final progress =
        entry.progress ?? widget.store.progress(c.pw, sourceId: src.id);
    try {
      final cl = await src.chapters(comic);
      if (!mounted) return;
      if (cl.items.isEmpty) {
        setState(() => _continuingPw = null);
        _openDetail(c);
        return;
      }
      var ch = cl.items.first;
      var matched = false;
      if (progress != null) {
        final hit = cl.items.where((x) => x.cid == progress.cid);
        if (hit.isNotEmpty) {
          ch = hit.first;
          matched = true;
        } else if (progress.chapterName.isNotEmpty) {
          // 跨源迁移后 cid 变化，按章节名找回同一话
          final byName = cl.items.where((x) => x.name == progress.chapterName);
          if (byName.isNotEmpty) {
            ch = byName.first;
            matched = true;
          }
        }
      }
      final idx = cl.items.indexWhere((x) => x.cid == ch.cid);
      final page = (progress != null && matched) ? progress.page : 0;
      setState(() => _continuingPw = null);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReaderPage(
            comic: comic,
            chapter: ch,
            chapterIndex: idx < 0 ? 0 : idx,
            chapters: cl.items,
            startPage: page,
            store: widget.store,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _continuingPw = null);
      final msg = e is SourceException ? e.message : '$e';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('加载目录失败：$msg'),
          duration: const Duration(milliseconds: 1500),
        ),
      );
      _openDetail(c);
    }
  }

  void _continueRecent(List<_ShelfEntry> all) {
    if (all.isEmpty) return;
    _ShelfEntry? recent;
    for (final e in all) {
      if (e.progress == null) continue;
      if (recent == null ||
          e.progress!.updatedAt > recent.progress!.updatedAt) {
        recent = e;
      }
    }
    final target = recent ?? all.first;
    _continueComic(target);
  }

  void _onTapBook(int idx) {
    if (idx < 0 || idx >= _entries.length) return;
    final entry = _entries[idx];
    _anim.stop();
    setState(() {
      _focus = idx.toDouble();
      _scrubbing = false;
    });
    _openDetail(entry.comic);
  }

  void _removeEntry(_ShelfEntry entry) {
    widget.store.removeFromShelf(
      entry.comic.pw,
      sourceId: entry.comic.sourceId,
    );
    if (!mounted) return;
    setState(() {
      _anim.stop();
      _focus = _focus.roundToDouble();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已把《${entry.comic.name}》移出书架'),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  }

  /// 移出书架前先在屏幕中心弹出确认小窗（封面 + 名字 + 作者 + 取消/确认）。
  Future<void> _confirmRemoveEntry(_ShelfEntry entry) async {
    final ok = await confirmRemoveFromShelf(context, entry.comic);
    if (!ok || !mounted) return;
    _removeEntry(entry);
  }

  void _showItemActions(_ShelfEntry entry) {
    final scheme = Theme.of(context).colorScheme;
    final hasProgress = entry.progress != null;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.comic.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '#${entry.order.toString().padLeft(3, '0')} · ${hasProgress ? '读到 ${entry.progress!.chapterName.isEmpty ? '上次章节' : entry.progress!.chapterName}' : '尚未开始阅读'}',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (entry.isCrossSource || entry.sourceMissing)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        entry.sourceMissing
                            ? '来源：${entry.sourceName}（已删除）'
                            : '来源：${entry.sourceName}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: entry.sourceMissing
                              ? scheme.error
                              : scheme.primary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.play_arrow_rounded),
              title: Text(hasProgress ? '继续阅读' : '开始阅读'),
              onTap: () {
                Navigator.pop(ctx);
                _continueComic(entry);
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('查看详情'),
              onTap: () {
                Navigator.pop(ctx);
                _openDetail(entry.comic);
              },
            ),
            ListTile(
              key: const ValueKey('shelf-item-remove'),
              leading: Icon(Icons.delete_outline_rounded, color: scheme.error),
              title: Text('移出书架', style: TextStyle(color: scheme.error)),
              onTap: () {
                Navigator.pop(ctx);
                _confirmRemoveEntry(entry);
              },
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  void _showSortSheet() {
    final scheme = Theme.of(context).colorScheme;
    const options = [('recent', '最近阅读'), ('added', '加入书架顺序'), ('name', '按书名')];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '排序方式',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
            for (final opt in options)
              ListTile(
                leading: Icon(
                  _sort == opt.$1
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: _sort == opt.$1
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                ),
                title: Text(opt.$2),
                onTap: () {
                  Navigator.pop(ctx);
                  if (_sort == opt.$1) return;
                  setState(() {
                    _sort = opt.$1;
                    _resetFocus();
                  });
                },
              ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- 界面

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final palette = ShelfPalette.of(isDark);

    return AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final all = _allEntries(store);
        _scheduleStatusSync(all);
        _scheduleChapterSync(all);
        // 搜索只作用于书架内：筛选计数与列表都基于搜索命中的条目。
        final searched = all.where(_matchesSearch).toList();
        final entries = _visibleEntries(all);
        // 3D 书架按参考实现把「最近在读」的书提到最前并标绿（网格/列表仍用原排序）。
        final shelfSlots = buildShelf3dShelfEntries<_ShelfEntry>(
          sortedItems: entries,
          continueReadingIds: _continueReadingIds(all),
          idOf: (e) => e.comic.pw,
        );
        _entries = [for (final slot in shelfSlots) slot.item];
        final count = _entries.length;
        final maxFocus = count <= 1 ? 0.0 : (count - 1).toDouble();
        final focus = _focus.clamp(0.0, maxFocus);
        if (count > 0) _focus = focus;
        final focused = count == 0
            ? 0
            : focus.round().clamp(0, count - 1).toInt();
        final view = store.shelfView;

        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _headerRow(all, palette, scheme),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        _ModeToggle(
                          value: view,
                          palette: palette,
                          scheme: scheme,
                          onChanged: (v) => store.shelfView = v,
                        ),
                        const Spacer(),
                        _sortButton(palette),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _searchField(palette, scheme),
                    _searchTypeRow(scheme),
                  ],
                ),
              ),
            ),
            if (all.isNotEmpty)
              SliverToBoxAdapter(child: _filterRail(searched, palette, scheme)),
            if (_syncingStatus || _syncingChapters)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.all(Radius.circular(2)),
                    child: LinearProgressIndicator(
                      key: ValueKey('shelf-status-loading'),
                      minHeight: 3,
                    ),
                  ),
                ),
              ),
            if (all.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyBox('书架还是空的'),
              )
            else if (entries.isEmpty)
              SliverToBoxAdapter(child: _filterEmpty(all))
            else if (view == 'shelf')
              SliverToBoxAdapter(
                child: _shelfSection(
                  shelfSlots,
                  focus,
                  focused,
                  palette,
                  scheme,
                ),
              )
            else if (view == 'grid')
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                sliver: SliverGrid(
                  gridDelegate: comicGridDelegate,
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => _gridItem(entries[i], palette, scheme),
                    childCount: entries.length,
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                sliver: SliverList.separated(
                  itemCount: entries.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 2),
                  itemBuilder: (context, i) =>
                      _listRow(entries[i], palette, scheme),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        );
      },
    );
  }

  /// 筛选结果为空：正在补数据时显示加载；有作品信息未知时提供重试入口。
  Widget _filterEmpty(List<_ShelfEntry> all) {
    final query = _searchQuery.trim();
    if (query.isNotEmpty) {
      return EmptyBox(
        _filter == 'all'
            ? '书架里没有找到「$query」'
            : '没有符合「${_filterLabel(_filter)}」条件与搜索「$query」的作品',
        actionLabel: '清除搜索',
        onAction: _clearSearch,
      );
    }
    final statusFilter = _filter == 'ongoing' || _filter == 'completed';
    final chapterFilter = _filter == 'new';
    if ((statusFilter && _syncingStatus) ||
        (chapterFilter && _syncingChapters)) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 44),
        child: Center(
          child: SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(strokeWidth: 2.6),
          ),
        ),
      );
    }
    if (chapterFilter) {
      final unknown = all
          .where(
            (e) =>
                e.source != null &&
                e.comic.pw.isNotEmpty &&
                !e.comic.hasLatestChapter,
          )
          .length;
      if (unknown > 0) {
        return EmptyBox(
          '有 $unknown 部作品还没获取到最新章节',
          actionLabel: '重新获取',
          onAction: _retryChapterSync,
        );
      }
    }
    final unknown = statusFilter
        ? all.where((e) => e.comic.status.isEmpty).length
        : 0;
    if (unknown > 0) {
      return EmptyBox(
        '有 $unknown 部作品还没获取到连载状态',
        actionLabel: '重新获取',
        onAction: _retryStatusSync,
      );
    }
    return EmptyBox(
      '没有符合「${_filterLabel(_filter)}」条件的作品',
      actionLabel: '查看全部',
      onAction: () => setState(() {
        _filter = 'all';
        _resetFocus();
      }),
    );
  }

  Widget _headerRow(
    List<_ShelfEntry> all,
    ShelfPalette palette,
    ColorScheme scheme,
  ) {
    return Row(
      children: [
        Expanded(
          child: Text(
            '我的书架 (${all.length})',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'serif',
              fontSize: 23,
              height: 1.2,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: scheme.onSurface,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Material(
          color: scheme.surfaceContainerHigh,
          shape: StadiumBorder(side: BorderSide(color: palette.edge)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('shelf-continue-recent'),
            onTap: all.isEmpty
                ? null
                : () => _continueRecent(_allEntries(widget.store)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.play_circle_outline_rounded,
                    size: 17,
                    color: palette.accent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '继续阅读',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.expand_more_rounded,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _sortButton(ShelfPalette palette) {
    return Tooltip(
      message: '排序方式',
      child: TextButton(
        key: const ValueKey('shelf-sort'),
        onPressed: _showSortSheet,
        style: TextButton.styleFrom(
          foregroundColor: palette.accent,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          minimumSize: const Size(0, 36),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.filter_list_rounded, size: 18),
            const SizedBox(width: 4),
            Text(
              _sortLabel(_sort),
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Icon(Icons.expand_more_rounded, size: 16),
          ],
        ),
      ),
    );
  }

  String get _searchHint => switch (_searchType) {
    SearchType.title => '搜索书架中的作品名',
    SearchType.author => '搜索书架中的作者名',
    SearchType.tag => '手动输入标签名，多个用空格或逗号分隔',
  };

  Widget _searchTypeRow(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '搜索',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          for (final t in SearchType.values)
            ChoiceChip(
              key: ValueKey('shelf-search-type-${t.name}'),
              label: Text(t.label, style: const TextStyle(fontSize: 12)),
              selected: _searchType == t,
              onSelected: (_) => _setSearchType(t),
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
            ),
        ],
      ),
    );
  }

  Widget _searchField(ShelfPalette palette, ColorScheme scheme) {
    final hasText = _searchQuery.isNotEmpty;
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: TextField(
        key: const ValueKey('shelf-search-field'),
        controller: _searchCtrl,
        onChanged: _onSearchChanged,
        textInputAction: TextInputAction.search,
        textAlignVertical: TextAlignVertical.center,
        style: TextStyle(fontSize: 13, color: scheme.onSurface),
        cursorColor: palette.accent,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          hintText: _searchHint,
          hintStyle: TextStyle(
            fontSize: 12.5,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.85),
          ),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 19,
            color: scheme.onSurfaceVariant,
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 38,
            minHeight: 38,
          ),
          suffixIcon: hasText
              ? IconButton(
                  key: const ValueKey('shelf-search-clear'),
                  tooltip: '清除搜索',
                  onPressed: _clearSearch,
                  icon: Icon(
                    Icons.close_rounded,
                    size: 17,
                    color: scheme.onSurfaceVariant,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 34,
                    height: 34,
                  ),
                  style: IconButton.styleFrom(
                    minimumSize: const Size(34, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                )
              : null,
          suffixIconConstraints: const BoxConstraints(
            minWidth: 38,
            minHeight: 38,
          ),
          contentPadding: EdgeInsets.symmetric(
            horizontal: hasText ? 0 : 4,
            vertical: 11,
          ),
        ),
      ),
    );
  }

  Widget _filterRail(
    List<_ShelfEntry> pool,
    ShelfPalette palette,
    ColorScheme scheme,
  ) {
    const filters = ['all', 'reading', 'new', 'ongoing', 'completed'];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Row(
        children: [
          for (final f in filters) ...[
            _FilterPill(
              key: ValueKey('shelf-filter-$f'),
              label: _filterFilledLabel(pool, f),
              selected: _filter == f,
              palette: palette,
              scheme: scheme,
              onTap: () {
                if (_filter == f) return;
                setState(() {
                  _filter = f;
                  _resetFocus();
                });
              },
            ),
            if (f != filters.last) const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  String _filterFilledLabel(List<_ShelfEntry> all, String filter) {
    final base = _filterLabel(filter);
    if (filter == 'reading' ||
        filter == 'new' ||
        filter == 'ongoing' ||
        filter == 'completed') {
      final n = _countFor(all, filter);
      if (n > 0) return '$base ($n)';
    }
    return base;
  }

  Widget _shelfSection(
    List<Shelf3dOrderedEntry<_ShelfEntry>> slots,
    double focus,
    int focused,
    ShelfPalette palette,
    ColorScheme scheme,
  ) {
    final count = slots.length;
    final focusedSlot = slots[focused];
    final books = <Shelf3dBookItem>[
      for (final slot in slots)
        Shelf3dBookItem(
          comic: slot.item.comic,
          orderNumber: slot.item.order,
          hasProgress: slot.item.progress != null,
          progressFraction: slot.item.progress == null
              ? 0
              : _progressFraction(slot.item.progress!),
          isContinueReading: slot.isContinueReading,
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final metrics = Shelf3dGeometry.computeMetrics(
              constraints.maxWidth,
              _stageNominalHeight,
            );
            return Center(
              child: Shelf3dStage(
                items: books,
                focus: focus,
                focusedIndex: focused,
                metrics: metrics,
                palette: palette,
                isScrubbing: _scrubbing,
                onDragFocusDelta: _onDragFocusDelta,
                onFlingTarget: (idx) => _animateTo(idx.toDouble()),
                onTapBook: _onTapBook,
                onLongPressBook: (idx) => _showItemActions(slots[idx].item),
              ),
            );
          },
        ),
        const SizedBox(height: 4),
        Shelf3dScrubber(
          count: count,
          focus: focus,
          focusedIndex: focused,
          palette: palette,
          onScrubToFraction: _onScrubTo,
          onScrubEnd: _onScrubEnd,
          onStep: (d) => _animateTo((focused + d).toDouble()),
        ),
        const SizedBox(height: 12),
        _spotlightCard(focusedSlot, count, palette, scheme),
      ],
    );
  }

  Widget _badge(
    String label,
    ShelfPalette palette,
    ColorScheme scheme, {
    bool accent = false,
    Key? key,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: accent ? palette.chipBg : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: accent ? palette.chipFg : scheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _sourceChip(
    _ShelfEntry e,
    ColorScheme scheme, {
    bool compact = false,
  }) {
    final label = e.sourceMissing
        ? '源已删除'
        : (e.sourceName.isEmpty ? '其他数据源' : e.sourceName);
    return Container(
      constraints: BoxConstraints(maxWidth: compact ? 92 : 140),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 7,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: e.sourceMissing
            ? scheme.errorContainer
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: e.sourceMissing
              ? scheme.error.withValues(alpha: 0.4)
              : scheme.outlineVariant,
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: compact ? 9.5 : 10.5,
          fontWeight: FontWeight.w600,
          color: e.sourceMissing
              ? scheme.onErrorContainer
              : scheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _spotlightCard(
    Shelf3dOrderedEntry<_ShelfEntry> slot,
    int count,
    ShelfPalette palette,
    ColorScheme scheme,
  ) {
    final digits = count >= 100 ? 3 : 2;
    final entry = slot.item;
    final recent = slot.isContinueReading;
    final c = entry.comic;
    final p = entry.progress;
    final busy = _continuingPw == c.pw;
    final subtitle = p == null
        ? (c.author.isNotEmpty ? '${c.author} · 尚未开始阅读' : '尚未开始阅读')
        : '读到 ${p.chapterName.isEmpty ? '上次章节' : p.chapterName} · 第 ${p.page + 1} 页';
    final status = c.status.isEmpty ? '' : normalizeStatusText(c.status);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: recent
                ? palette.accent.withValues(alpha: 0.72)
                : palette.edge,
            width: recent ? 1.2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openDetail(c),
          onLongPress: () => _showItemActions(entry),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 10, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '#${entry.order.toString().padLeft(digits, '0')}',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: palette.accent,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (recent)
                      _badge('最近在读', palette, scheme, accent: true)
                    else if (p != null)
                      _badge('在读', palette, scheme),
                    if (c.hasNewChapters) ...[
                      const SizedBox(width: 6),
                      _badge(
                        '有新章节',
                        palette,
                        scheme,
                        accent: true,
                        key: ValueKey('shelf-new-badge-${c.pw}'),
                      ),
                    ],
                    if (status.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      _badge(status, palette, scheme),
                    ],
                    if (entry.isCrossSource || entry.sourceMissing) ...[
                      const SizedBox(width: 6),
                      _sourceChip(entry, scheme, compact: true),
                    ],
                    const Spacer(),
                    IconButton(
                      tooltip: '更多操作',
                      onPressed: () => _showItemActions(entry),
                      icon: Icon(
                        Icons.more_horiz_rounded,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 32,
                        height: 32,
                      ),
                      style: IconButton.styleFrom(
                        minimumSize: const Size(32, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    c.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 19,
                      height: 1.28,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    color: p == null ? scheme.onSurfaceVariant : palette.accent,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: _tagLine(c, palette, scheme)),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      key: const ValueKey('shelf-continue'),
                      onPressed: busy ? null : () => _continueComic(entry),
                      icon: busy
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: palette.dark
                                    ? const Color(0xFF0B211C)
                                    : Colors.white,
                              ),
                            )
                          : const Icon(Icons.play_arrow_rounded, size: 19),
                      label: Text(p == null ? '开始阅读' : '继续阅读'),
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.accent,
                        foregroundColor: palette.dark
                            ? const Color(0xFF0B211C)
                            : Colors.white,
                        disabledBackgroundColor: palette.accent.withValues(
                          alpha: 0.6,
                        ),
                        disabledForegroundColor: palette.dark
                            ? const Color(0xFF0B211C)
                            : Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        minimumSize: const Size(0, 40),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                        shape: const StadiumBorder(),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tagLine(Comic c, ShelfPalette palette, ColorScheme scheme) {
    if (c.tags.isEmpty) {
      return Text(
        c.author.isEmpty ? '暂未填写作者' : c.author,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11.5,
          color: scheme.onSurfaceVariant.withValues(alpha: 0.85),
        ),
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final tag in c.tags.take(3))
          Container(
            constraints: const BoxConstraints(maxWidth: 96),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.edge),
            ),
            child: Text(
              tag,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  Widget _gridItem(_ShelfEntry e, ShelfPalette palette, ColorScheme scheme) {
    final p = e.progress;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _openDetail(e.comic),
      onLongPress: () => _showItemActions(e),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 0.72,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: scheme.surfaceContainerHighest,
                    child: appImage(
                      e.comic.cover,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                    ),
                  ),
                  Positioned(
                    left: 6,
                    top: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '#${e.order.toString().padLeft(3, '0')}',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ),
                  ),
                  if (e.isCrossSource || e.sourceMissing)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: _sourceChip(e, scheme, compact: true),
                    ),
                  if (e.comic.hasNewChapters)
                    Positioned(
                      left: 6,
                      bottom: 6,
                      child: _badge(
                        '有新章节',
                        palette,
                        scheme,
                        accent: true,
                        key: ValueKey('shelf-new-badge-${e.comic.pw}'),
                      ),
                    ),
                  if (p != null)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: palette.chipBg.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '第 ${p.page + 1} 页',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: palette.chipFg,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            e.comic.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.25,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              p == null
                  ? (e.comic.author.isEmpty ? '还没开始读' : e.comic.author)
                  : '读到 ${p.chapterName.isEmpty ? '上次章节' : p.chapterName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: p == null ? scheme.onSurfaceVariant : palette.accent,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _listRow(_ShelfEntry e, ShelfPalette palette, ColorScheme scheme) {
    final c = e.comic;
    final p = e.progress;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _openDetail(c),
      onLongPress: () => _showItemActions(e),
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
                  Text(
                    '#${e.order.toString().padLeft(3, '0')} · ${c.name}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (c.author.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        c.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (e.isCrossSource || e.sourceMissing)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _sourceChip(e, scheme, compact: true),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    p == null
                        ? '还没开始读'
                        : '读到 ${p.chapterName.isEmpty ? '上次章节' : p.chapterName} · 第 ${p.page + 1} 页',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: p == null
                          ? scheme.onSurfaceVariant
                          : palette.accent,
                    ),
                  ),
                  if (c.hasNewChapters)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _badge(
                          '有新章节',
                          palette,
                          scheme,
                          accent: true,
                          key: ValueKey('shelf-new-badge-${c.pw}'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              key: ValueKey('shelf-list-remove-${c.pw}'),
              tooltip: '移出书架',
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
              onPressed: () => _confirmRemoveEntry(e),
            ),
          ],
        ),
      ),
    );
  }
}

/// 三个视图切换按钮：网格 / 列表 / 3D 书架。
class _ModeToggle extends StatelessWidget {
  final String value;
  final ShelfPalette palette;
  final ColorScheme scheme;
  final ValueChanged<String> onChanged;

  const _ModeToggle({
    required this.value,
    required this.palette,
    required this.scheme,
    required this.onChanged,
  });

  static const _modes = [
    ('grid', Icons.grid_view_rounded, '网格视图'),
    ('list', Icons.format_list_bulleted_rounded, '列表视图'),
    ('shelf', Icons.view_week_rounded, '3D 书架'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final mode in _modes)
            Tooltip(
              message: mode.$3,
              child: Semantics(
                button: true,
                selected: value == mode.$1,
                label: mode.$3,
                child: InkWell(
                  key: ValueKey('shelf-view-${mode.$1}'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => onChanged(mode.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 48,
                    height: 34,
                    decoration: BoxDecoration(
                      color: value == mode.$1
                          ? palette.chipBg
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      mode.$2,
                      size: 19,
                      color: value == mode.$1
                          ? palette.chipFg
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final ShelfPalette palette;
  final ColorScheme scheme;
  final VoidCallback onTap;

  const _FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.palette,
    required this.scheme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? palette.chipBg : Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? palette.chipBg : scheme.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? palette.chipFg : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
