import 'package:material_ui/material_ui.dart';

import '../data/comic_source.dart';
import '../data/local_store.dart';
import '../data/source_registry.dart';
import '../models.dart';
import 'detail_page.dart';
import 'widgets.dart';

/// 独立搜索结果页：详情页选中作者 / 标签后进入，按已选条件搜索相关作品。
class SearchResultsPage extends StatefulWidget {
  final LocalStore store;

  /// 搜索词（[criteria] 为空时生效）。
  final String query;

  /// [SearchType.title] 按作品名搜索，[SearchType.author] 按作者名搜索，
  /// [SearchType.tag] 按标签搜索。
  final SearchType type;

  /// 源内作者标识（拷贝 v3 的 path_word），有值时走精确作者索引。
  final String authorKey;

  /// 组合条件（作者 + 多标签，同时命中）；非空时优先按它搜索。
  final SearchCriteria? criteria;

  final String? title;

  /// 非空时为「迁移书架作品」模式：点一部结果即把该来源的作品迁移到当前数据源并返回它。
  final Comic? migrateFrom;

  const SearchResultsPage({
    super.key,
    required this.store,
    this.query = '',
    this.type = SearchType.title,
    this.authorKey = '',
    this.criteria,
    this.title,
    this.migrateFrom,
  });

  @override
  State<SearchResultsPage> createState() => _SearchResultsPageState();
}

class _SearchResultsPageState extends State<SearchResultsPage> {
  final SourceRegistry _reg = SourceRegistry.instance;
  final ScrollController _scroll = ScrollController();
  final List<Comic> _items = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _end = false;
  String _error = '';
  int _offset = 0;
  int _reqId = 0;

  static const int _pageSize = 24;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (pos.maxScrollExtent - pos.pixels <= 500) {
      _load(reset: false);
    }
  }

  Future<void> _load({required bool reset}) async {
    if (!reset && (_loading || _loadingMore || _end)) return;
    final req = ++_reqId;
    if (reset) {
      setState(() {
        _items.clear();
        _offset = 0;
        _end = false;
        _error = '';
        _loading = true;
        _loadingMore = false;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final src = _reg.active();
      final criteria = widget.criteria;
      final List<Comic> list;
      if (criteria != null && !criteria.isEmpty) {
        list = await src.searchByCriteria(criteria, _offset, _pageSize);
      } else if (widget.type == SearchType.author) {
        list = await src.searchAuthor(
          widget.query,
          _offset,
          _pageSize,
          authorKey: widget.authorKey,
        );
      } else if (widget.type == SearchType.tag) {
        list = await src.searchTags([widget.query], _offset, _pageSize);
      } else {
        list = await src.search(
          widget.query,
          _offset,
          _pageSize,
          type: widget.type,
        );
      }
      if (!mounted || req != _reqId) return;
      setState(() {
        _items.addAll(list);
        _offset += list.length;
        if (list.length < _pageSize) _end = true;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || req != _reqId) return;
      setState(() {
        _error = e is SourceException ? e.message : '$e';
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  void _openComic(Comic c) {
    final from = widget.migrateFrom;
    if (from != null) {
      final active = _reg.active();
      final target = c.withSource(active.id, sourceName: active.displayName);
      widget.store.migrateComic(from, target);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已迁移到「${active.displayName}」'),
          duration: const Duration(milliseconds: 1500),
        ),
      );
      Navigator.of(context).pop(target);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DetailPage(comic: c, store: widget.store),
      ),
    );
  }

  bool get _isCriteria => widget.criteria != null && !widget.criteria!.isEmpty;

  bool get _isAuthorMode {
    if (_isCriteria) return widget.criteria!.authorsOnly;
    return widget.type == SearchType.author;
  }

  String get _pageTitle {
    final custom = widget.title;
    if (custom != null) return custom;
    if (_isCriteria) {
      final c = widget.criteria!;
      if (c.tagsOnly) {
        return c.tags.length == 1
            ? '标签：${c.tags.first}'
            : '标签：${c.tags.join('、')}';
      }
      if (c.authorsOnly) {
        return c.authors.length == 1
            ? '作者：${c.authors.first}'
            : '作者：${c.authors.join('、')}';
      }
      return '组合搜索：${[...c.authors, ...c.tags].join('、')}';
    }
    if (widget.type == SearchType.author) return '作者：${widget.query}';
    if (widget.type == SearchType.tag) return '标签：${widget.query}';
    return '搜索：${widget.query}';
  }

  String get _sectionLabel => _isAuthorMode ? '作者作品' : '搜索结果';

  String get _emptyText {
    if (_isCriteria) {
      final c = widget.criteria!;
      if (c.authorsOnly) {
        return c.authors.length == 1 ? '没有找到该作者的作品' : '没有找到同时符合已选作者的作品';
      }
      if (c.tagsOnly) {
        return c.tags.length == 1 ? '没有找到包含该标签的作品' : '没有找到同时包含这些标签的作品';
      }
      return '没有找到同时符合已选条件的作品';
    }
    if (widget.type == SearchType.author) return '没有找到该作者的作品';
    if (widget.type == SearchType.tag) return '没有找到包含该标签的作品';
    return '没有找到相关作品';
  }

  @override
  Widget build(BuildContext context) {
    final title = _pageTitle;
    final multiTag = _isCriteria && widget.criteria!.tags.length > 1;
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (widget.migrateFrom != null)
              const SliverToBoxAdapter(
                child: HintText(
                  '点击一部作品，把它与书架里的条目关联并迁移阅读进度',
                  padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
                ),
              ),
            if (multiTag)
              const SliverToBoxAdapter(
                child: HintText(
                  '多标签为交集匹配：作品需同时包含所有已选标签',
                  padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: SectionHeader(
                  _sectionLabel,
                  trailing: _items.isNotEmpty ? '${_items.length} 部' : '',
                ),
              ),
            ),
            if (_loading)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Center(child: CircularProgressIndicator()),
                ),
              )
            else if (_error.isNotEmpty)
              SliverToBoxAdapter(
                child: EmptyBox(
                  '加载失败：$_error',
                  actionLabel: '重试',
                  onAction: () => _load(reset: true),
                ),
              )
            else if (_items.isEmpty)
              SliverToBoxAdapter(
                child: EmptyBox(_emptyText),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                sliver: SliverGrid(
                  gridDelegate: comicGridDelegate,
                  delegate: SliverChildBuilderDelegate(
                    (ctx, i) => ComicCard(
                      comic: _items[i],
                      onTap: () => _openComic(_items[i]),
                    ),
                    childCount: _items.length,
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                child: _footer(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _footer() {
    if (_items.isEmpty) return const SizedBox(height: 8);
    if (_loadingMore) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(8),
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_end) return const HintText('没有更多了');
    return const SizedBox(height: 8);
  }
}
