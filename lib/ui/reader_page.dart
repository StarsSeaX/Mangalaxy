import 'dart:async';
import 'dart:io';

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/comic_source.dart';
import '../data/download_manager.dart';
import '../data/image_cache.dart';
import '../data/local_store.dart';
import '../data/reader_platform.dart';
import '../data/reader_prefs.dart';
import '../data/source_registry.dart';
import '../models.dart';
import 'reader_comments.dart';
import 'reader_settings_sheet.dart';
import 'widgets.dart';

class ReaderPage extends StatefulWidget {
  final Comic comic;
  final Chapter chapter;
  final int chapterIndex;
  final List<Chapter> chapters;
  final int startPage;
  final LocalStore store;

  /// 是否在阅读「全部」分组（来源默认分组）：只有它会刷新书架最新话快照，
  /// 并在把当前最新话看到最后一页时清除「有新章节」提醒。
  final bool defaultGroup;

  /// 从书签打开时传入书签 id：页码被截断时回写书签页码，并清除失效标记。
  final String? bookmarkId;

  const ReaderPage({
    super.key,
    required this.comic,
    required this.chapter,
    required this.chapterIndex,
    required this.chapters,
    required this.startPage,
    required this.store,
    this.defaultGroup = true,
    this.bookmarkId,
  });

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage>
    with SingleTickerProviderStateMixin {
  /// 来自书架 / 浏览历史时按记录的来源源加载；旧数据（无来源）跟当前源。
  late final ComicSource? _src = _resolveSource();
  ComicSource? _resolveSource() {
    final sid = widget.comic.sourceId;
    if (sid.isEmpty) return SourceRegistry.instance.active();
    return SourceRegistry.instance.sourceById(sid);
  }

  late Chapter _chapter = widget.chapter;
  late int _chapterIndex = widget.chapterIndex;
  late List<Chapter> _chapters = List<Chapter>.of(widget.chapters);

  List<PageImage> _pages = [];
  bool _loading = true;
  String _error = '';
  bool _chrome = true;
  int _current = 0;
  int _loadSeq = 0;
  bool _chaptersLoading = false;
  bool _bookmarkSynced = false;

  /// 本章读者评论（为空表示没有评论或当前源不提供评论，不追加评论尾页）。
  List<ChapterComment> _comments = const [];
  int _commentsTotal = 0;
  int _commentsOffset = 0;
  bool _commentsHasMore = false;
  bool _commentsLoadingMore = false;

  bool get _hasCommentTail => _comments.isNotEmpty;

  /// 图片页数 + 章末评论尾页。
  int get _itemCount => _pages.length + (_hasCommentTail ? 1 : 0);

  PageController? _pageController;
  final ScrollController _scrollController = ScrollController();

  // ------------------------------------------------------------------ 双指缩放
  // 最小为原始大小 1.0，最大 4.0 倍；围绕两指中点缩放（放大手指所在的地方）。
  static const double _minZoom = 1.0;
  static const double _maxZoom = 4.0;

  double _zoomScale = _minZoom;
  Offset _zoomOffset = Offset.zero;
  Size _zoomViewport = Size.zero;

  /// 当前按在阅读区域上的手指（阅读区域局部坐标），用于识别双指捏合。
  final Map<int, Offset> _zoomPointers = <int, Offset>{};
  bool _pinching = false;
  double _pinchStartDistance = 1;
  double _pinchStartScale = _minZoom;
  Offset _pinchStartFocal = Offset.zero;
  Offset _pinchStartOffset = Offset.zero;

  bool get _isZoomed => _zoomScale > _minZoom + 0.001;

  /// 缩放中或捏合中：锁定底层翻页 / 滚动，改由缩放层处理拖动。
  bool get _zoomLocked => _isZoomed || _pinching;

  // ------------------------------------------------------------------ 边界翻话提示
  // 长条滚到最底 / 最顶或分页翻到最后一页 / 第一页后继续拖动时，从对应边缘
  // 露出「下一话 / 上一话」卡片；没有相邻话时只弹一条轻提示。
  /// 触发卡片展开需要的累计越界拖动距离（逻辑像素）。
  static const double _edgePullThreshold = 56.0;

  /// 卡片完全露出时的位移距离（用于滑入 / 滑出动画）。
  static const double _edgeSlideExtent = 56.0;

  late final AnimationController _edgeAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );

  /// 0 无，-1 顶部（上一话），1 底部（下一话）。
  int _edgeSide = 0;
  bool _edgeShown = false;
  bool _edgeDragActive = false;
  double _edgePull = 0;
  Timer? _edgeHideTimer;

  ReaderPrefs? _applied;
  Timer? _autoTimer;
  Timer? _tickTimer;
  DateTime _now = DateTime.now();
  int? _battery;

  static const Color _bg = Color(0xFF05070A);
  static const Color _dim = Color(0xFF8A93A3);

  @override
  void initState() {
    super.initState();
    _current = widget.startPage < 0 ? 0 : widget.startPage;
    widget.store.addListener(_onStoreChanged);
    _scrollController.addListener(_onVerticalScroll);
    ReaderPlatform.setVolumeKeyHandler(_onVolumeKey);
    _applyPlatformPrefs(widget.store.readerPrefs, force: true, notify: false);
    _load();
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStoreChanged);
    ReaderPlatform.setVolumeKeyHandler(null);
    ReaderPlatform.setKeepScreenOn(false);
    ReaderPlatform.setVolumeKeysEnabled(false);
    _autoTimer?.cancel();
    _tickTimer?.cancel();
    _edgeHideTimer?.cancel();
    _edgeAnim.dispose();
    _scrollController.removeListener(_onVerticalScroll);
    _scrollController.dispose();
    _pageController?.dispose();
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  // ------------------------------------------------------------------ 设置同步

  bool _samePrefs(ReaderPrefs a, ReaderPrefs b) =>
      a.screenOrientation == b.screenOrientation &&
      a.readingDirection == b.readingDirection &&
      a.pageFit == b.pageFit &&
      a.openingPosition == b.openingPosition &&
      a.autoPageTurnSeconds == b.autoPageTurnSeconds &&
      a.keepScreenOn == b.keepScreenOn &&
      a.showClock == b.showClock &&
      a.showProgress == b.showProgress &&
      a.showBattery == b.showBattery &&
      a.showPageGap == b.showPageGap &&
      a.useVolumeKeysForPaging == b.useVolumeKeysForPaging &&
      a.fullscreen == b.fullscreen &&
      a.disablePageTransitionAnimation == b.disablePageTransitionAnimation &&
      a.tapToTurnPage == b.tapToTurnPage;

  void _onStoreChanged() {
    if (!mounted) return;
    final p = widget.store.readerPrefs;
    final old = _applied;
    if (old == null || _samePrefs(old, p)) return;
    final directionChanged = old.readingDirection != p.readingDirection;
    _applyPlatformPrefs(p);
    if (directionChanged) {
      _resetEdge();
      _resetZoom();
      setState(() {
        _resetPager();
        _current = _pages.isEmpty ? 0 : _current.clamp(0, _pages.length - 1);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final prefs = widget.store.readerPrefs;
        if (prefs.readingDirection.isPaged) return;
        if (!_scrollController.hasClients || _pages.length < 2) return;
        final pos = _scrollController.position;
        final target = _verticalOffsetForPage(
          _current,
          prefs,
          MediaQuery.sizeOf(context).width,
        ).clamp(0.0, pos.maxScrollExtent);
        if ((target - pos.pixels).abs() > 1) _scrollController.jumpTo(target);
      });
    }
  }

  void _applyPlatformPrefs(
    ReaderPrefs p, {
    bool force = false,
    bool notify = true,
  }) {
    final a = _applied;
    _applied = p;
    final all = force || a == null;

    if (all || a.screenOrientation != p.screenOrientation) {
      final List<DeviceOrientation> orient;
      if (p.screenOrientation == ReaderScreenOrientation.landscape) {
        orient = const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ];
      } else {
        orient = const [DeviceOrientation.portraitUp];
      }
      SystemChrome.setPreferredOrientations(orient);
    }
    if (all || a.fullscreen != p.fullscreen) {
      SystemChrome.setEnabledSystemUIMode(
        p.fullscreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
    }
    if (all || a.keepScreenOn != p.keepScreenOn) {
      ReaderPlatform.setKeepScreenOn(p.keepScreenOn);
    }
    if (all || a.useVolumeKeysForPaging != p.useVolumeKeysForPaging) {
      ReaderPlatform.setVolumeKeysEnabled(p.useVolumeKeysForPaging);
    }
    if (all || a.autoPageTurnSeconds != p.autoPageTurnSeconds) {
      _autoTimer?.cancel();
      _autoTimer = null;
      if (p.autoPageTurnSeconds > 0) {
        _autoTimer = Timer.periodic(
          Duration(seconds: p.autoPageTurnSeconds),
          (_) => _turnPage(1),
        );
      }
    }
    if (all || a.showClock != p.showClock || a.showBattery != p.showBattery) {
      _tickTimer?.cancel();
      _tickTimer = null;
      if (p.showClock || p.showBattery) {
        _refreshTicker(notify: notify);
        _tickTimer = Timer.periodic(
          const Duration(seconds: 10),
          (_) => _refreshTicker(),
        );
      }
    }
  }

  void _refreshTicker({bool notify = true}) {
    if (!mounted) return;
    final now = DateTime.now();
    if (notify) {
      setState(() => _now = now);
    } else {
      _now = now;
    }
    if (widget.store.readerPrefs.showBattery) {
      ReaderPlatform.batteryLevel().then((v) {
        if (!mounted || v == null || v == _battery) return;
        setState(() => _battery = v);
      });
    }
  }

  // ------------------------------------------------------------------ 加载

  void _resetPager() {
    final old = _pageController;
    _pageController = PageController(initialPage: _current);
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = '';
      _pages = [];
      _pageAspects.clear();
      _zoomPointers.clear();
      _pinching = false;
      _zoomScale = _minZoom;
      _zoomOffset = Offset.zero;
      _comments = const [];
      _commentsTotal = 0;
      _commentsOffset = 0;
      _commentsHasMore = false;
      _commentsLoadingMore = false;
    });
    final src = _src;
    if (src == null) {
      setState(() {
        _loading = false;
        _error =
            '该作品来自已删除的数据源「${widget.comic.sourceName.isNotEmpty ? widget.comic.sourceName : widget.comic.sourceId}」，请回到详情页重新关联数据源';
      });
      return;
    }
    try {
      // 历史记录迁移后章节 cid 可能失效（为空）：按章节名在新源目录里找回来
      if (_chapter.cid.isEmpty) {
        final res = await src.chapters(widget.comic);
        if (res.items.isNotEmpty) {
          var idx = res.items.indexWhere((c) => c.name == _chapter.name);
          if (idx < 0) idx = 0;
          _chapter = res.items[idx];
          _chapterIndex = idx;
          if (mounted) setState(() => _chapters = res.items);
        }
      }
      final local = DownloadManager.instance.localPages(
        widget.comic.pw,
        _chapter.cid,
      );
      final List<PageImage> pages;
      if (local != null && local.isNotEmpty) {
        pages = [
          for (var i = 0; i < local.length; i++)
            PageImage(index: i, localPath: local[i]),
        ];
      } else {
        pages = await src.pages(widget.comic, _chapter);
      }
      if (!mounted || seq != _loadSeq) return;
      final safe = pages.isEmpty ? 0 : _current.clamp(0, pages.length - 1);
      setState(() {
        _pages = pages;
        _pageAspects.clear();
        _current = safe;
        _loading = false;
        _resetPager();
      });
      // 先按「全部」目录刷新书架最新话快照，再判断是否已看完（避免看完又被提示）。
      _refreshShelfSnapshot();
      if (!_bookmarkSynced && widget.bookmarkId != null) {
        _bookmarkSynced = true;
        if (safe != widget.startPage) {
          widget.store.rebindBookmark(widget.bookmarkId!, page: safe);
        }
      }
      if (!widget.store.readerPrefs.readingDirection.isPaged) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scrollController.hasClients) return;
          if (safe > 0) {
            final pos = _scrollController.position;
            final target = _verticalOffsetForPage(
              safe,
              widget.store.readerPrefs,
              MediaQuery.sizeOf(context).width,
            ).clamp(0.0, pos.maxScrollExtent);
            if ((target - pos.pixels).abs() > 1) {
              _scrollController.jumpTo(target);
            }
          }
          _checkVerticalEnd();
        });
      } else if (safe == _pages.length - 1) {
        _markFinished();
      }
      _saveProgress(safe);
      _precacheAround(safe);
      unawaited(_loadComments(seq));
      if (_chapters.isEmpty) _ensureChapters(seq);
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = e is SourceException ? e.message : '$e';
        _loading = false;
      });
    }
  }

  /// 从浏览历史/书架直达时可能没带完整目录，后台补全以便「上一话/下一话」可用。
  Future<void> _ensureChapters(int seq) async {
    if (_chaptersLoading) return;
    _chaptersLoading = true;
    try {
      final src = _src;
      if (src == null) return;
      final res = await src.chapters(widget.comic);
      final list = res.items;
      if (!mounted || seq != _loadSeq || list.isEmpty) return;
      setState(() {
        _chapters = list;
        final idx = list.indexWhere((c) => c.cid == _chapter.cid);
        if (idx >= 0) _chapterIndex = idx;
      });
      _refreshShelfSnapshot();
    } catch (_) {
      // 目录补全失败不影响当前章阅读
    } finally {
      _chaptersLoading = false;
    }
  }

  /// 解析当前作品所属来源 id（旧数据没有来源标记时跟随当前源）。
  String _resolvedSourceId() {
    if (widget.comic.sourceId.isNotEmpty) return widget.comic.sourceId;
    return _src?.id ?? '';
  }

  Comic _resolvedComic() {
    if (widget.comic.sourceId.isNotEmpty) return widget.comic;
    final src = _src;
    if (src == null) return widget.comic;
    return widget.comic.withSource(src.id, sourceName: src.displayName);
  }

  /// 用「全部」分组目录刷新书架最新话快照（只有默认分组阅读才调用）。
  void _refreshShelfSnapshot() {
    if (!widget.defaultGroup || _chapters.isEmpty) return;
    final comic = _resolvedComic();
    if (!widget.store.inShelf(comic.pw, sourceId: comic.sourceId)) return;
    final latest = _chapters.last;
    widget.store.updateShelfComic(
      comic.withLatestChapter(
        cid: latest.cid,
        chapterName: latest.name,
        chapterCount: _chapters.length,
      ),
      catalog: List<Chapter>.of(_chapters),
    );
  }

  /// 把当前最新话从第一页看到最后一页：记入已见集合，清除「有新章节」提醒。
  void _markFinished() {
    if (!widget.defaultGroup || _loading || _pages.isEmpty) return;
    widget.store.markShelfChapterSeen(
      pw: widget.comic.pw,
      sourceId: _resolvedSourceId(),
      cid: _chapter.cid,
      chapterName: _chapter.name,
    );
  }

  /// 长条模式：滚动到最后一页底部（章节内容末尾）即算看完；评论区不算。
  void _checkVerticalEnd() {
    if (!mounted || _loading || _pages.isEmpty || !widget.defaultGroup) return;
    if (widget.store.readerPrefs.readingDirection.isPaged) return;
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final prefs = widget.store.readerPrefs;
    final width = MediaQuery.sizeOf(context).width;
    final lastBottom =
        _verticalOffsetForPage(_pages.length, prefs, width) -
        _verticalGap(prefs);
    if (lastBottom <= 0) return;
    if (pos.pixels + pos.viewportDimension >= lastBottom - 0.5) {
      _markFinished();
    }
  }

  // ------------------------------------------------------------------ 边界翻话提示

  /// 边界方向对应的相邻话；目录未知或已经到头时返回 null。
  Chapter? _edgeTargetChapter(int side) {
    if (side == 0 || _chapters.isEmpty) return null;
    final idx = _chapterIndex + (side > 0 ? 1 : -1);
    if (idx < 0 || idx >= _chapters.length) return null;
    return _chapters[idx];
  }

  String _edgeHintText(int side) => side > 0 ? '已是最后一话' : '已是第一话';

  /// 监听阅读区的滚动通知：累计越界拖动决定是否露出边界卡片。
  /// 嵌套滚动（章末评论区等）depth > 0，不参与触发。
  bool _onReaderScroll(ScrollNotification n) {
    if (n.depth != 0 || _loading || _pages.isEmpty || _zoomLocked) return false;
    if (n is ScrollStartNotification) {
      if (n.dragDetails != null) {
        _edgeHideTimer?.cancel();
        _edgeDragActive = true;
        if (!_edgeShown) _edgePull = 0;
      }
      return false;
    }
    if (n is OverscrollNotification) {
      // Clamping 物理：到边界后继续拖，pixels 不变，越界量在 overscroll 里。
      if (n.dragDetails != null && n.overscroll != 0) {
        _accumulateEdge(
          n.overscroll < 0 ? -1 : 1,
          n.overscroll.abs(),
          replace: false,
        );
      }
      return false;
    }
    if (n is ScrollUpdateNotification) {
      if (n.dragDetails != null) {
        final m = n.metrics;
        // Bouncing 物理：越界时 pixels 会冲过 min / max，直接按越界量算。
        final overshoot = m.pixels > m.maxScrollExtent
            ? m.pixels - m.maxScrollExtent
            : (m.pixels < m.minScrollExtent
                  ? -(m.minScrollExtent - m.pixels)
                  : 0.0);
        if (overshoot != 0) {
          _accumulateEdge(
            overshoot < 0 ? -1 : 1,
            overshoot.abs(),
            replace: true,
          );
        } else if (_edgeShown || _edgeAnim.value > 0) {
          // 往反方向正常滚动：收起卡片。
          _dismissEdge();
        }
      }
      return false;
    }
    if (n is UserScrollNotification) {
      if (n.direction == ScrollDirection.idle) _finishEdgeDrag();
    } else if (n is ScrollEndNotification) {
      _finishEdgeDrag();
    }
    return false;
  }

  void _accumulateEdge(int side, double amount, {required bool replace}) {
    _edgeHideTimer?.cancel();
    _edgeHideTimer = null;
    _edgeDragActive = true;
    if (_edgeShown) return;
    final sideChanged = _edgeSide != side;
    if (sideChanged) {
      _edgeSide = side;
      _edgePull = 0;
    }
    _edgePull = replace
        ? (amount > _edgePull ? amount : _edgePull)
        : _edgePull + amount;
    final t = (_edgePull / _edgePullThreshold).clamp(0.0, 1.0);
    if (t >= 1) {
      _edgeShown = true;
      _edgeAnim.value = 1;
      if (mounted) setState(() {});
    } else {
      _edgeAnim.value = t;
      if (sideChanged && mounted) setState(() {});
    }
  }

  /// 松手：超过阈值则停住卡片并定时收起，否则缩回。
  void _finishEdgeDrag() {
    if (!_edgeDragActive) return;
    _edgeDragActive = false;
    if (_edgeAnim.value >= 1 - 0.001) {
      _edgeShown = true;
      _edgeAnim.value = 1;
      final hint = _edgeTargetChapter(_edgeSide) == null;
      _edgeHideTimer = Timer(
        hint ? const Duration(seconds: 2) : const Duration(seconds: 3),
        _dismissEdge,
      );
      if (mounted) setState(() {});
    } else {
      _dismissEdge();
    }
  }

  /// 收起边界卡片 / 轻提示。
  void _dismissEdge() {
    _edgeHideTimer?.cancel();
    _edgeHideTimer = null;
    _edgeDragActive = false;
    if (!_edgeShown && _edgeAnim.value <= 0) return;
    _edgeShown = false;
    _edgePull = 0;
    if (mounted) setState(() {});
    _edgeAnim.animateTo(
      0,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  /// 立即清空边界提示状态（打开新话、切换阅读方向等）。
  void _resetEdge() {
    _edgeHideTimer?.cancel();
    _edgeHideTimer = null;
    _edgeDragActive = false;
    _edgeShown = false;
    _edgeSide = 0;
    _edgePull = 0;
    _edgeAnim.stop();
    _edgeAnim.value = 0;
  }

  /// 加载本章评论。源不提供评论（null）、没有评论或失败时都不追加评论尾页。
  Future<void> _loadComments(int seq) async {
    final src = _src;
    final chapter = _chapter;
    if (src == null || chapter.cid.isEmpty) return;
    try {
      final feed = await src.comments(widget.comic, chapter, offset: 0);
      if (!mounted || seq != _loadSeq) return;
      if (feed == null || feed.comments.isEmpty) return;
      final seen = <String>{};
      final list = <ChapterComment>[];
      for (final c in feed.comments) {
        if (c.message.trim().isEmpty) continue;
        if (seen.add(c.identity)) list.add(c);
      }
      if (list.isEmpty) return;
      final total = feed.total < list.length ? list.length : feed.total;
      setState(() {
        _comments = list;
        _commentsTotal = total;
        _commentsOffset = feed.comments.length;
        _commentsHasMore = _commentsOffset < total;
      });
    } catch (_) {
      // 评论加载失败不干扰阅读
    }
  }

  Future<void> _loadMoreComments() async {
    if (_commentsLoadingMore || !_commentsHasMore) return;
    final src = _src;
    final chapter = _chapter;
    if (src == null) return;
    final seq = _loadSeq;
    setState(() => _commentsLoadingMore = true);
    try {
      final feed = await src.comments(
        widget.comic,
        chapter,
        offset: _commentsOffset,
      );
      if (!mounted || seq != _loadSeq) return;
      if (feed == null) return;
      final seen = _comments.map((c) => c.identity).toSet();
      final add = <ChapterComment>[];
      for (final c in feed.comments) {
        if (c.message.trim().isEmpty) continue;
        if (seen.add(c.identity)) add.add(c);
      }
      setState(() {
        _comments = [..._comments, ...add];
        _commentsOffset = _commentsOffset + feed.comments.length;
        final total = feed.total < _comments.length
            ? _comments.length
            : feed.total;
        _commentsTotal = total;
        _commentsHasMore =
            feed.comments.isNotEmpty &&
            add.isNotEmpty &&
            _commentsOffset < total;
      });
    } catch (_) {
      // 失败保留「加载更多」按钮，可再次点击重试
    } finally {
      if (mounted) setState(() => _commentsLoadingMore = false);
    }
  }

  Widget _commentsTail() => ReaderCommentsSection(
    comments: _comments,
    total: _commentsTotal,
    loadingMore: _commentsLoadingMore,
    onLoadMore: _loadMoreComments,
  );

  /// 只有真正加载出页面内容后才写进度 + 记录浏览历史（仅点详情页不会走到这里）。
  /// 停在评论尾页时按最后一页图片记录进度。
  void _saveProgress(int page) {
    if (_pages.isEmpty) return;
    final safe = page < 0
        ? 0
        : (page >= _pages.length ? _pages.length - 1 : page);
    widget.store.saveProgress(
      widget.comic.pw,
      sourceId: widget.comic.sourceId,
      cid: _chapter.cid,
      chapterName: _chapter.name,
      page: safe,
      comic: widget.comic,
    );
  }

  void _precacheAround(int page) {
    final next = page + 1;
    if (next < 0 || next >= _pages.length) return;
    final url = _pages[next].url;
    if (url.isEmpty) return;
    // ignore: unawaited_futures
    precacheImage(
      NetworkImage(url, headers: SourceRegistry.instance.imageHeadersFor(url)),
      context,
      onError: (_, _) {},
    );
  }

  void _openChapter(int idx) {
    if (idx < 0 || idx >= _chapters.length) return;
    _resetEdge();
    _resetZoom();
    setState(() {
      _chapterIndex = idx;
      _chapter = _chapters[idx];
      _current = 0;
      _pageAspects.clear();
      _comments = const [];
      _commentsTotal = 0;
      _commentsOffset = 0;
      _commentsHasMore = false;
      _commentsLoadingMore = false;
      _resetPager();
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    _load();
  }

  // ------------------------------------------------------------------ 翻页

  void _turnPage(int delta) {
    if (_loading || _pages.isEmpty || !mounted) return;
    _resetZoom();
    final prefs = widget.store.readerPrefs;
    if (prefs.readingDirection.isPaged) {
      final c = _pageController;
      if (c == null || !c.hasClients) return;
      final target = (_current + delta).clamp(0, _itemCount - 1);
      if (target == _current) return;
      if (prefs.disablePageTransitionAnimation) {
        c.jumpToPage(target);
      } else {
        c.animateToPage(
          target,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    } else {
      if (!_scrollController.hasClients) return;
      final pos = _scrollController.position;
      final target = (pos.pixels + delta * pos.viewportDimension * 0.86).clamp(
        0.0,
        pos.maxScrollExtent,
      );
      if ((target - pos.pixels).abs() < 1) return;
      if (prefs.disablePageTransitionAnimation) {
        _scrollController.jumpTo(target);
      } else {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  /// 长条模式下每页图片的高宽比（高 / 宽）。图片尺寸未探测出来前用占位比例
  /// （与加载占位 AspectRatio(0.7) 一致），探测到真实尺寸后更新。
  final Map<int, double> _pageAspects = {};

  static const double _fallbackPageAspect = 1 / 0.7;

  double _pageAspectOf(int index) => _pageAspects[index] ?? _fallbackPageAspect;

  double _verticalGap(ReaderPrefs p) => p.showPageGap ? 8.0 : 0.0;

  /// 长条模式下第 [target] 页顶部对应的滚动偏移（按每页真实高度累加）。
  double _verticalOffsetForPage(int target, ReaderPrefs p, double width) {
    final gap = _verticalGap(p);
    var acc = 0.0;
    for (var i = 0; i < target && i < _pages.length; i++) {
      acc += width * _pageAspectOf(i) + gap;
    }
    return acc;
  }

  /// 长条模式下当前滚动位置最接近的页码（按每页真实高度计算）。
  int _verticalPageForOffset(double offset, ReaderPrefs p, double width) {
    final gap = _verticalGap(p);
    var acc = 0.0;
    for (var i = 0; i < _pages.length; i++) {
      final h = width * _pageAspectOf(i) + gap;
      if (offset < acc + h * 0.5) return i;
      acc += h;
    }
    return _pages.length - 1;
  }

  void _onVerticalScroll() {
    if (!mounted || _pages.isEmpty || _loading) return;
    if (!_scrollController.hasClients) return;
    _checkVerticalEnd();
    final pos = _scrollController.position;
    if (pos.maxScrollExtent <= 0) return;
    final width = MediaQuery.sizeOf(context).width;
    final idx = _verticalPageForOffset(
      pos.pixels,
      widget.store.readerPrefs,
      width,
    ).clamp(0, _pages.length - 1);
    if (idx == _current) return;
    setState(() => _current = idx);
    _saveProgress(idx);
    _precacheAround(idx);
  }

  void _onPageAspect(int index, double aspect) {
    if (!mounted) return;
    final safe = aspect.clamp(0.2, 6.0).toDouble();
    final old = _pageAspects[index];
    if (old != null && (old - safe).abs() < 0.005) return;
    // 探测到真实高度后，如果该页整页位于当前视口上方，下方内容会整体平移；
    // 同步补偿滚动偏移，保持正在阅读的页面位置不跳动。
    var adjust = 0.0;
    if (_scrollController.hasClients && _pages.isNotEmpty) {
      final width = MediaQuery.sizeOf(context).width;
      final oldAspect = old ?? _fallbackPageAspect;
      final oldTop = _verticalOffsetForPage(
        index,
        widget.store.readerPrefs,
        width,
      );
      final oldHeight = width * oldAspect;
      final pos = _scrollController.position;
      if (oldTop + oldHeight <= pos.pixels + 0.5) {
        adjust = width * (safe - oldAspect);
      }
    }
    setState(() => _pageAspects[index] = safe);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkVerticalEnd());
    if (adjust != 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final pos = _scrollController.position;
        final target = (pos.pixels + adjust).clamp(0.0, pos.maxScrollExtent);
        if ((target - pos.pixels).abs() > 0.5) _scrollController.jumpTo(target);
      });
    }
  }

  /// 长条模式下拖动底部进度条，直接跳到指定页（0 起）。
  /// 分页模式（左→右 / 右→左，含 reverse）用 PageController.jumpToPage；
  /// 从上到下模式按每页实际高度累加的偏移跳转。三种阅读方向共用同一套逻辑。
  void _seekPage(int page) {
    if (_loading || _pages.isEmpty || !mounted) return;
    _resetZoom();
    final target = page.clamp(0, _pages.length - 1);
    final prefs = widget.store.readerPrefs;
    if (prefs.readingDirection.isPaged) {
      final c = _pageController;
      if (c == null || !c.hasClients) return;
      if ((c.page ?? _current.toDouble()).round() != target) {
        c.jumpToPage(target);
      }
    } else {
      if (!_scrollController.hasClients) return;
      final pos = _scrollController.position;
      if (pos.maxScrollExtent > 0) {
        final width = MediaQuery.sizeOf(context).width;
        final offset = _verticalOffsetForPage(
          target,
          prefs,
          width,
        ).clamp(0.0, pos.maxScrollExtent);
        if ((offset - pos.pixels).abs() > 0.5) {
          _scrollController.jumpTo(offset);
        }
      }
    }
    if (target != _current) {
      setState(() => _current = target);
      _saveProgress(target);
      _precacheAround(target);
    }
    if (widget.defaultGroup && target == _pages.length - 1) {
      // 通过进度条跳到最后一页也算到达
      _markFinished();
    }
  }

  void _onVolumeKey(bool up) {
    if (!mounted || !widget.store.readerPrefs.useVolumeKeysForPaging) return;
    _turnPage(up ? -1 : 1);
  }

  void _handleTap(TapUpDetails d, ReaderPrefs p) {
    if (_loading || _error.isNotEmpty || _zoomLocked) return;
    if (_edgeShown || _edgeAnim.value > 0) _dismissEdge();
    final width = MediaQuery.sizeOf(context).width;
    final x = d.localPosition.dx;
    // 屏幕中心 40% 区域：打开阅读设置面板
    if (x >= width * 0.3 && x <= width * 0.7) {
      _openSettings();
      return;
    }
    if (!p.tapToTurnPage) {
      setState(() => _chrome = !_chrome);
      return;
    }
    final vertical = !p.readingDirection.isPaged;
    final rtl = p.readingDirection == ReaderReadingDirection.rightToLeft;
    final leftSide = x < width * 0.3;
    final int delta;
    if (vertical) {
      delta = leftSide ? -1 : 1;
    } else {
      delta = rtl ? (leftSide ? 1 : -1) : (leftSide ? -1 : 1);
    }
    _turnPage(delta);
  }

  void _openSettings() {
    if (!mounted) return;
    _resetEdge();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ReaderSettingsSheet(store: widget.store),
    );
  }

  /// 书签默认名字：章节名 + 页码（用户可在弹窗里改成任意名字）。
  String _bookmarkDefaultName(int page) => '${_chapter.name} · 第 ${page + 1} 页';

  /// 在当前页添加书签：屏幕中心弹出小窗确认并输入书签名字。
  /// 分页（左→右 / 右→左）与长条（上→下）模式共用 [_current]，因此各阅读方向都定位到当前页。
  Future<void> _addBookmark() async {
    if (_loading || _pages.isEmpty) {
      _readerSnack('页面尚未加载完成');
      return;
    }
    final page = _current.clamp(0, _pages.length - 1);
    final defaultName = _bookmarkDefaultName(page);
    final chapterName = _chapter.name;
    final chapterCid = _chapter.cid;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _AddBookmarkDialog(
        comicName: widget.comic.name,
        chapterName: chapterName,
        pageIndex: page,
        defaultName: defaultName,
      ),
    );
    if (!mounted || name == null) return;
    final src = _src;
    final comic = widget.comic.sourceId.isEmpty && src != null
        ? widget.comic.withSource(src.id, sourceName: src.displayName)
        : widget.comic;
    final saved = widget.store.addBookmark(
      name: name,
      comic: comic,
      chapter: Chapter(cid: chapterCid, name: chapterName),
      page: page,
    );
    _readerSnack('已添加书签「${saved.name}」');
  }

  // ------------------------------------------------------------------ 双指缩放实现

  /// 把缩放后的画面平移限制在视口内，不露出空白边；原始大小时偏移归零。
  Offset _clampZoomOffset(Offset offset, double scale) {
    if (scale <= _minZoom + 0.001 || _zoomViewport.isEmpty) {
      return Offset.zero;
    }
    final w = _zoomViewport.width;
    final h = _zoomViewport.height;
    final minX = -w * (scale - 1);
    final minY = -h * (scale - 1);
    return Offset(
      offset.dx.clamp(minX, 0.0).toDouble(),
      offset.dy.clamp(minY, 0.0).toDouble(),
    );
  }

  void _beginPinchBaseline() {
    if (_zoomPointers.length < 2) return;
    final pts = _zoomPointers.values.take(2).toList(growable: false);
    final d = (pts[0] - pts[1]).distance;
    _pinchStartDistance = d < 1 ? 1 : d;
    _pinchStartFocal = (pts[0] + pts[1]) / 2;
    _pinchStartScale = _zoomScale;
    _pinchStartOffset = _zoomOffset;
  }

  /// 双指落下时立刻停住底层翻页 / 长条滚动（含正在进行的单指拖动与惯性），
  /// 避免第二指落下前已经带动列表、缩放锁定后停在两页之间。
  void _stopReaderScrollForZoom() {
    if (widget.store.readerPrefs.readingDirection.isPaged) {
      final c = _pageController;
      if (c == null || !c.hasClients) return;
      final pos = c.position;
      final target = (_current * pos.viewportDimension).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
      if ((pos.pixels - target).abs() > 0.5) {
        pos.jumpTo(target);
      } else if (pos.isScrollingNotifier.value) {
        pos.jumpTo(pos.pixels);
      }
    } else if (_scrollController.hasClients) {
      final pos = _scrollController.position;
      if (pos.isScrollingNotifier.value) pos.jumpTo(pos.pixels);
    }
  }

  void _onZoomPointerDown(PointerDownEvent e) {
    _zoomPointers[e.pointer] = e.localPosition;
    if (_zoomPointers.length == 2) {
      _stopReaderScrollForZoom();
      _beginPinchBaseline();
      if (!_pinching) setState(() => _pinching = true);
    } else if (_zoomPointers.length > 2) {
      _beginPinchBaseline();
    }
  }

  void _onZoomPointerMove(PointerMoveEvent e) {
    if (!_zoomPointers.containsKey(e.pointer)) return;
    _zoomPointers[e.pointer] = e.localPosition;
    if (_zoomPointers.length >= 2) {
      final pts = _zoomPointers.values.take(2).toList(growable: false);
      final dist = (pts[0] - pts[1]).distance;
      final focal = (pts[0] + pts[1]) / 2;
      final scale = (_pinchStartScale * (dist / _pinchStartDistance))
          .clamp(_minZoom, _maxZoom)
          .toDouble();
      // 放大两指中点下的内容：起始焦点下的内容点始终跟着当前焦点走。
      final ratio = scale / _pinchStartScale;
      final offset = _clampZoomOffset(
        focal -
            (_pinchStartFocal - _pinchStartOffset) * ratio +
            (focal - _pinchStartFocal),
        scale,
      );
      if (scale != _zoomScale || offset != _zoomOffset) {
        setState(() {
          _zoomScale = scale;
          _zoomOffset = offset;
        });
      }
    } else if (_isZoomed) {
      // 放大后单指拖动查看放大区域
      final offset = _clampZoomOffset(_zoomOffset + e.localDelta, _zoomScale);
      if (offset != _zoomOffset) setState(() => _zoomOffset = offset);
    }
  }

  void _onZoomPointerEnd(PointerEvent e) {
    if (!_zoomPointers.containsKey(e.pointer)) return;
    _zoomPointers.remove(e.pointer);
    if (_zoomPointers.length >= 2) {
      _beginPinchBaseline();
      return;
    }
    if (_pinching) {
      setState(() {
        _pinching = false;
        // 缩回到原始大小时复位偏移，解除锁定。
        if (_zoomScale <= _minZoom + 0.001) {
          _zoomScale = _minZoom;
          _zoomOffset = Offset.zero;
        }
      });
    }
  }

  void _resetZoom() {
    if (_zoomScale == _minZoom &&
        _zoomOffset == Offset.zero &&
        _zoomPointers.isEmpty &&
        !_pinching) {
      return;
    }
    _zoomPointers.clear();
    _pinching = false;
    _zoomScale = _minZoom;
    _zoomOffset = Offset.zero;
    if (mounted) setState(() {});
  }

  /// 给阅读内容套上双指缩放层。手指事件用原始指针监听（不参与手势竞技场），
  /// 未缩放时不干扰翻页 / 长条滚动与点击；缩放中或捏合中吸收子组件事件并
  /// 锁定滚动，改由单指拖动平移放大区域。
  Widget _zoomable(Widget child) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _zoomViewport = constraints.biggest;
        final matrix = Matrix4.identity()
          ..setEntry(0, 0, _zoomScale)
          ..setEntry(1, 1, _zoomScale)
          ..setEntry(0, 3, _zoomOffset.dx)
          ..setEntry(1, 3, _zoomOffset.dy);
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onZoomPointerDown,
          onPointerMove: _onZoomPointerMove,
          onPointerUp: _onZoomPointerEnd,
          onPointerCancel: _onZoomPointerEnd,
          child: ClipRect(
            child: Transform(
              key: const ValueKey('reader-zoom-transform'),
              transform: matrix,
              alignment: Alignment.topLeft,
              child: AbsorbPointer(
                key: const ValueKey('reader-zoom-absorb'),
                absorbing: _zoomLocked,
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------------ 界面

  void _readerSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  }

  Widget _downloadAction() {
    final task = DownloadManager.instance.taskFor(
      widget.comic.pw,
      _chapter.cid,
    );
    final Widget icon;
    VoidCallback? onTap;
    switch (task?.state) {
      case DownloadState.done:
        icon = const Icon(Icons.download_done, color: Colors.white);
        onTap = () => _readerSnack('本章已下载');
      case DownloadState.downloading:
        icon = SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: Colors.white,
            value: task!.progress,
          ),
        );
        onTap = () => _readerSnack('正在下载中');
      case DownloadState.queued:
        icon = const Icon(Icons.schedule, color: Colors.white);
        onTap = () => _readerSnack('正在排队下载');
      case DownloadState.failed:
      case null:
        icon = const Icon(Icons.download_outlined, color: Colors.white);
        onTap = () {
          final ok = DownloadManager.instance.enqueue(widget.comic, _chapter);
          _readerSnack(ok ? '已加入下载队列' : '已在下载或已下载');
        };
    }
    return IconButton(tooltip: '下载本话', onPressed: onTap, icon: icon);
  }

  bool _hudVisible(ReaderPrefs p) =>
      !_loading &&
      _error.isEmpty &&
      _pages.isNotEmpty &&
      (p.showClock || p.showProgress || p.showBattery);

  Widget _hud(ReaderPrefs p) {
    final parts = <String>[];
    if (p.showClock) {
      final h = _now.hour.toString().padLeft(2, '0');
      final m = _now.minute.toString().padLeft(2, '0');
      parts.add('$h:$m');
    }
    if (p.showProgress) {
      final idx = _current >= _pages.length ? _pages.length - 1 : _current;
      parts.add('${idx + 1}/${_pages.length}');
    }
    if (p.showBattery && _battery != null) parts.add('$_battery%');
    if (parts.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xAA000000),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        parts.join('  ·  '),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([widget.store, DownloadManager.instance]),
      builder: (context, _) {
        final p = widget.store.readerPrefs;
        final bottomInset = MediaQuery.paddingOf(context).bottom;
        return Scaffold(
          backgroundColor: _bg,
          body: Stack(
            children: [
              Positioned.fill(
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onReaderScroll,
                  child: _body(p),
                ),
              ),
              if (_hudVisible(p))
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: (_chrome ? 124 : 18) + bottomInset,
                  child: IgnorePointer(child: Center(child: _hud(p))),
                ),
              if (_chrome)
                Positioned(top: 0, left: 0, right: 0, child: _topBar()),
              if (_chrome)
                Positioned(bottom: 0, left: 0, right: 0, child: _bottomBar(p)),
              if (_edgeSide != 0) _edgeOverlay(),
            ],
          ),
        );
      },
    );
  }

  /// 边界翻话提示层：从顶部 / 底部滑出一个可点击的「前往上一话 / 下一话」卡片；
  /// 没有相邻话时只显示一条轻提示。
  Widget _edgeOverlay() {
    final side = _edgeSide;
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final topOffset = (_chrome ? topInset + 72 : topInset) + 10;
    final bottomOffset = (_chrome ? bottomInset + 106 : bottomInset) + 12;
    final target = _edgeTargetChapter(side);
    final Widget content;
    if (target != null) {
      content = _edgeCard(side, target);
    } else if (_chapters.isNotEmpty) {
      content = _edgeHintPill(_edgeHintText(side));
    } else {
      content = const SizedBox.shrink();
    }
    return Positioned(
      left: 16,
      right: 16,
      top: side < 0 ? topOffset : null,
      bottom: side > 0 ? bottomOffset : null,
      child: AnimatedBuilder(
        animation: _edgeAnim,
        builder: (context, child) {
          final t = _edgeAnim.value.clamp(0.0, 1.0);
          if (t <= 0.001) return const SizedBox.shrink();
          final dy = (1 - t) * _edgeSlideExtent * (side > 0 ? 1 : -1);
          return IgnorePointer(
            ignoring: !_edgeShown,
            child: Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, dy),
                child: Center(child: child),
              ),
            ),
          );
        },
        child: content,
      ),
    );
  }

  Widget _edgeCard(int side, Chapter target) {
    final isNext = side > 0;
    final icon = Icon(
      isNext ? Icons.skip_next_rounded : Icons.skip_previous_rounded,
      color: Colors.white,
      size: 22,
    );
    return Material(
      color: const Color(0xEE12161D),
      elevation: 6,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey(isNext ? 'reader-edge-next' : 'reader-edge-prev'),
        onTap: () => _openChapter(_chapterIndex + (isNext ? 1 : -1)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isNext) ...[icon, const SizedBox(width: 10)],
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isNext ? '前往下一话' : '前往上一话',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        target.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isNext) ...[const SizedBox(width: 10), icon],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _edgeHintPill(String text) => Container(
    key: const ValueKey('reader-edge-hint'),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: const Color(0xCC000000),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 12,
        fontWeight: FontWeight.w500,
      ),
    ),
  );

  Widget _body(ReaderPrefs p) {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(strokeWidth: 2, color: _dim),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                '正在加载 ${_chapter.name}',
                style: const TextStyle(color: _dim, fontSize: 12),
              ),
            ),
          ],
        ),
      );
    }
    if (_error.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '加载失败',
                style: TextStyle(
                  color: Color(0xFFD5DAE3),
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  _error,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: _dim,
                    fontSize: 12.5,
                    height: 1.5,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 20),
                child: FilledButton(onPressed: _load, child: const Text('重试')),
              ),
            ],
          ),
        ),
      );
    }
    if (_pages.isEmpty) {
      return const Center(
        child: Text('这一话没有图片', style: TextStyle(color: _dim)),
      );
    }
    if (!p.readingDirection.isPaged) {
      return _zoomable(
        CustomScrollView(
          controller: _scrollController,
          physics: _zoomLocked
              ? const NeverScrollableScrollPhysics()
              : const _VerticalReaderScrollPhysics().applyTo(
                  ScrollConfiguration.of(context).getScrollPhysics(context),
                ),
          slivers: [
            SliverVariedExtentList.builder(
              itemCount: _pages.length,
              // 每页高度取自已探测到的图片高宽比：条目高度确定后，长条列表在
              // 大幅/快速滑动或进度条跳转时不会因懒加载高度估算失真而跳回顶部。
              itemExtentBuilder: (index, dims) =>
                  dims.crossAxisExtent * _pageAspectOf(index) + _verticalGap(p),
              itemBuilder: (ctx, i) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => _handleTap(d, p),
                child: _PageAspectProbe(
                  key: ValueKey('reader-page-$i'),
                  page: _pages[i],
                  onAspect: (a) => _onPageAspect(i, a),
                  child: _PageImage(page: _pages[i], prefs: p),
                ),
              ),
            ),
            if (_hasCommentTail)
              SliverToBoxAdapter(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => _handleTap(d, p),
                  child: _commentsTail(),
                ),
              ),
          ],
        ),
      );
    }

    _pageController ??= PageController(initialPage: _current);
    return _zoomable(
      PageView.builder(
        // 切换章节（含快速加载、没有中间 loading 帧）时强制重建分页视图：
        // 否则新的 PageController.initialPage 会被复用的 Scrollable 旧滚动位置忽略，
        // 新话会停在上/下一话之前的页码（甚至被夹到最后一页或评论尾页）。
        key: ValueKey('reader-pager-$_loadSeq'),
        controller: _pageController,
        reverse: p.readingDirection == ReaderReadingDirection.rightToLeft,
        physics: _zoomLocked ? const NeverScrollableScrollPhysics() : null,
        itemCount: _itemCount,
        onPageChanged: (i) {
          setState(() => _current = i);
          _saveProgress(i);
          _precacheAround(i);
          if (widget.defaultGroup && i == _pages.length - 1) {
            _markFinished();
          }
        },
        itemBuilder: (ctx, i) {
          if (i >= _pages.length) {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _handleTap(d, p),
              child: SingleChildScrollView(
                key: const ValueKey('reader-comments-scroll'),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: MediaQuery.sizeOf(context).height,
                  ),
                  child: _commentsTail(),
                ),
              ),
            );
          }
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _handleTap(d, p),
            child: _PageImage(page: _pages[i], prefs: p),
          );
        },
      ),
    );
  }

  Widget _topBar() {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      padding: EdgeInsets.fromLTRB(4, top + 4, 12, 14),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xDD000000), Color(0x00000000)],
        ),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: '退出阅读',
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () => Navigator.of(context).pop(),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.comic.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  _chapter.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ],
            ),
          ),
          _downloadAction(),
        ],
      ),
    );
  }

  /// 底部可拖动进度条：拖动即跳到对应页，适配左→右 / 右→左 / 从上到下三种阅读方向。
  /// 作为底部栏的一部分，随书签等按钮一起显示或隐藏。
  Widget _pageProgressSlider() {
    final n = _pages.length;
    if (n < 2) return const SizedBox.shrink();
    final maxValue = (n - 1).toDouble();
    final current = _current.clamp(0, n - 1).toDouble();
    return SizedBox(
      height: 30,
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: Text(
              '${current.toInt() + 1}',
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 10.5,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.5,
                activeTrackColor: Colors.white,
                inactiveTrackColor: Colors.white24,
                thumbColor: Colors.white,
                overlayColor: Colors.white12,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                trackShape: const RoundedRectSliderTrackShape(),
              ),
              child: Slider(
                key: const ValueKey('reader-page-slider'),
                min: 0,
                max: maxValue,
                divisions: n - 1,
                value: current,
                onChanged: (v) => _seekPage(v.round()),
              ),
            ),
          ),
          SizedBox(
            width: 34,
            child: Text(
              '$n',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 10.5,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar(ReaderPrefs p) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final hasChapters = _chapters.length > 1;
    return Container(
      padding: EdgeInsets.fromLTRB(6, 14, 6, bottom + 8),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xDD000000)],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_pages.length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _pageProgressSlider(),
            ),
          Row(
            children: [
              if (hasChapters)
                IconButton(
                  tooltip: '上一话',
                  onPressed: _chapterIndex > 0
                      ? () => _openChapter(_chapterIndex - 1)
                      : null,
                  icon: Icon(
                    Icons.skip_previous_rounded,
                    color: _chapterIndex > 0 ? Colors.white : Colors.white24,
                  ),
                )
              else
                const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _chapter.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasChapters
                          ? '第 ${_chapterIndex + 1} / ${_chapters.length} 话'
                          : (_loading ? '加载中…' : '共 ${_pages.length} 页'),
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (hasChapters)
                IconButton(
                  tooltip: '下一话',
                  onPressed: _chapterIndex < _chapters.length - 1
                      ? () => _openChapter(_chapterIndex + 1)
                      : null,
                  icon: Icon(
                    Icons.skip_next_rounded,
                    color: _chapterIndex < _chapters.length - 1
                        ? Colors.white
                        : Colors.white24,
                  ),
                ),
              IconButton(
                key: const ValueKey('reader-add-bookmark'),
                tooltip: '添加书签',
                onPressed: _addBookmark,
                icon: const Icon(
                  Icons.bookmark_add_outlined,
                  color: Colors.white,
                ),
              ),
              IconButton(
                key: const ValueKey('reader-open-settings'),
                tooltip: '阅读设置',
                onPressed: _openSettings,
                icon: const Icon(Icons.tune_rounded, color: Colors.white),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 长条阅读模式（从上到下）的滚动物理：限制松手后的最大惯性速度，
/// 避免大幅滑动或短时间连续快滑时惯性一路把列表带到漫画开头。
class _VerticalReaderScrollPhysics extends ScrollPhysics {
  const _VerticalReaderScrollPhysics({super.parent});

  /// 松手后允许的最大惯性速度（逻辑像素 / 秒）。约为 1 屏高度的滑动量。
  static const double maxReaderFlingVelocity = 1800;

  @override
  _VerticalReaderScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _VerticalReaderScrollPhysics(parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final capped = velocity
        .clamp(-maxReaderFlingVelocity, maxReaderFlingVelocity)
        .toDouble();
    return super.createBallisticSimulation(position, capped);
  }
}

/// 探测单页图片的真实高宽比（高 / 宽），供长条模式计算每个条目的高度。
/// 与页面上显示的图片共用同一个图片提供者（本地文件 / 磁盘缓存文件），不会重复下载。
class _PageAspectProbe extends StatefulWidget {
  final PageImage page;
  final ValueChanged<double> onAspect;
  final Widget child;

  const _PageAspectProbe({
    super.key,
    required this.page,
    required this.onAspect,
    required this.child,
  });

  @override
  State<_PageAspectProbe> createState() => _PageAspectProbeState();
}

class _PageAspectProbeState extends State<_PageAspectProbe> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  int _seq = 0;
  bool _reported = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _PageAspectProbe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page.localPath != widget.page.localPath ||
        oldWidget.page.url != widget.page.url) {
      _detach();
      _reported = false;
      _resolve();
    }
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  void _detach() {
    final stream = _stream;
    final listener = _listener;
    if (stream != null && listener != null) {
      stream.removeListener(listener);
    }
    _stream = null;
    _listener = null;
    _seq++;
  }

  Future<void> _resolve() async {
    final seq = _seq;
    final page = widget.page;
    ImageProvider? provider;
    if (page.localPath.isNotEmpty) {
      provider = FileImage(File(page.localPath));
    } else if (page.url.isNotEmpty) {
      final cache = ImageCacheManager.instance;
      final headers = SourceRegistry.instance.imageHeadersFor(page.url);
      if (cache.isReady) {
        final sync = cache.syncFile(page.url);
        if (sync != null) {
          provider = FileImage(sync);
        } else {
          try {
            final file = await cache.fileFor(page.url, headers: headers);
            if (!mounted || seq != _seq) return;
            provider = FileImage(file);
          } catch (_) {
            return;
          }
        }
      } else {
        provider = NetworkImage(page.url, headers: headers);
      }
    }
    if (provider == null || !mounted || seq != _seq) return;
    final stream = provider.resolve(ImageConfiguration.empty);
    void onImage(ImageInfo info, bool _) {
      if (_reported) return;
      final w = info.image.width;
      final h = info.image.height;
      if (w <= 0 || h <= 0) return;
      _reported = true;
      final ratio = h / w;
      void apply() {
        if (!mounted) return;
        widget.onAspect(ratio);
      }

      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        WidgetsBinding.instance.addPostFrameCallback((_) => apply());
      } else {
        apply();
      }
    }

    final listener = ImageStreamListener(onImage, onError: (_, _) {});
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 单张漫画页：按阅读方向（分页/从上到下）、页面缩放（匹配宽度/适应屏幕）、开页位置（顶部/中心）渲染。
/// 已下载的章节直接读本地文件；否则走图片磁盘缓存（离线时命中缓存仍可看）。
class _PageImage extends StatelessWidget {
  final PageImage page;
  final ReaderPrefs prefs;

  const _PageImage({required this.page, required this.prefs});

  static const Color _spin = Color(0xFF5C6575);

  Widget _spinner() => const Center(
    child: SizedBox(
      width: 26,
      height: 26,
      child: CircularProgressIndicator(strokeWidth: 2, color: _spin),
    ),
  );

  Widget _failed() => const Center(
    child: Text(
      '图片加载失败',
      style: TextStyle(color: Color(0xFF8A93A3), fontSize: 12),
    ),
  );

  Widget _tallLoading() => const AspectRatio(
    aspectRatio: 0.7,
    child: Center(
      child: SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(strokeWidth: 2, color: _spin),
      ),
    ),
  );

  Widget _tallFailed() => const AspectRatio(
    aspectRatio: 0.7,
    child: Center(
      child: Text(
        '图片加载失败',
        style: TextStyle(color: Color(0xFF8A93A3), fontSize: 12),
      ),
    ),
  );

  Widget _image({
    required BoxFit fit,
    double? width,
    double? height,
    Widget? loading,
    Widget? error,
  }) {
    if (page.localPath.isNotEmpty) {
      return Image.file(
        File(page.localPath),
        fit: fit,
        width: width,
        height: height,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => error ?? _failed(),
      );
    }
    return appImage(
      page.url,
      fit: fit,
      width: width,
      height: height,
      loadingWidget: loading,
      errorWidget: error,
    );
  }

  @override
  Widget build(BuildContext context) {
    final vertical = !prefs.readingDirection.isPaged;
    final align = prefs.openingPosition == ReaderOpeningPosition.top
        ? Alignment.topCenter
        : Alignment.center;
    if (vertical) {
      final img = _image(
        fit: BoxFit.fitWidth,
        width: double.infinity,
        loading: _tallLoading(),
        error: _tallFailed(),
      );
      if (!prefs.showPageGap) return img;
      return Padding(padding: const EdgeInsets.only(bottom: 8), child: img);
    }
    if (prefs.pageFit == ReaderPageFit.fitScreen) {
      return SizedBox.expand(
        child: _image(
          fit: BoxFit.contain,
          width: double.infinity,
          height: double.infinity,
          loading: _spinner(),
          error: _failed(),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        padding: EdgeInsets.zero,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight),
          child: Align(
            alignment: align,
            child: _image(
              fit: BoxFit.fitWidth,
              width: double.infinity,
              loading: _tallLoading(),
              error: _tallFailed(),
            ),
          ),
        ),
      ),
    );
  }
}

/// 阅读页「添加书签」弹窗：朝屏幕中心弹出，询问是否在此处添加书签，可编辑书签名字。
/// 使用 AlertDialog 居中显示，不依赖阅读方向，分页 / 长条 / 左→右 / 右→左都一致。
class _AddBookmarkDialog extends StatefulWidget {
  final String comicName;
  final String chapterName;
  final int pageIndex;
  final String defaultName;

  const _AddBookmarkDialog({
    required this.comicName,
    required this.chapterName,
    required this.pageIndex,
    required this.defaultName,
  });

  @override
  State<_AddBookmarkDialog> createState() => _AddBookmarkDialogState();
}

class _AddBookmarkDialogState extends State<_AddBookmarkDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.defaultName,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    Navigator.of(context).pop(text.isEmpty ? widget.defaultName : text);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      key: const ValueKey('reader-bookmark-dialog'),
      title: const Text('添加书签'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('是否在此处添加书签？'),
            const SizedBox(height: 8),
            Text(
              '${widget.comicName} · ${widget.chapterName} · 第 ${widget.pageIndex + 1} 页',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('reader-bookmark-name'),
              controller: _controller,
              autofocus: true,
              maxLength: 40,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                labelText: '书签名字',
                hintText: '输入书签名字',
                border: OutlineInputBorder(),
                counterText: '',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('reader-bookmark-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('reader-bookmark-confirm'),
          onPressed: _submit,
          child: const Text('确定'),
        ),
      ],
    );
  }
}
