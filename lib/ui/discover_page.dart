import 'package:material_ui/material_ui.dart';

import '../data/comic_source.dart';
import '../data/local_store.dart';
import '../data/source_registry.dart';
import '../models.dart';
import 'detail_page.dart';
import 'widgets.dart';

class DiscoverPage extends StatefulWidget {
  final LocalStore store;

  const DiscoverPage({super.key, required this.store});

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  final SourceRegistry _reg = SourceRegistry.instance;
  final TextEditingController _queryCtrl = TextEditingController();
  final TextEditingController _tagInputCtrl = TextEditingController();
  final ScrollController _scroll = ScrollController();

  String _submitted = '';
  bool _onlyChinese = true;
  SearchType _searchType = SearchType.title;

  /// 标签搜索：选择中的标签（可多选）与已提交生效的标签组合。
  final List<String> _selectedTags = [];
  List<String> _tagQuery = const [];

  /// 搜索历史默认折叠，点「展开」才显示全部历史词。
  bool _historyExpanded = false;
  final List<Comic> _items = [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _end = false;
  String _error = '';
  int _offset = 0;
  int _reqId = 0;

  // 推荐
  final List<Comic> _recs = [];
  bool _recLoading = false;
  int _recOffset = 0;
  int _recReq = 0;

  // 标签筛选
  FilterCatalog _catalog = const FilterCatalog();
  final Map<String, String> _filter = {};
  int _catalogReq = 0;

  /// 已展开全部分组（默认每个分组只显示前 [_collapsedFilterCount] 个标签）。
  final Set<String> _expandedGroups = {};
  static const int _collapsedFilterCount = 8;

  static const int _pageSize = 24;
  static const int _recPageSize = 12;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _tagInputCtrl.addListener(_onTagInputChanged);
    _load(reset: true);
    _loadCatalog();
    _loadRecommend();
  }

  /// 手动输入框内容变化时刷新摘要与搜索按钮可用状态。
  void _onTagInputChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _queryCtrl.dispose();
    _tagInputCtrl.removeListener(_onTagInputChanged);
    _tagInputCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (pos.maxScrollExtent - pos.pixels <= 500) {
      _load(reset: false);
    }
  }

  /// 当前生效的是文本搜索（作品名 / 作者名）。
  bool get _textSearchActive =>
      _submitted.isNotEmpty && _searchType != SearchType.tag;

  /// 当前生效的是标签搜索（按已提交的标签组合）。
  bool get _tagSearchActive =>
      _searchType == SearchType.tag && _tagQuery.isNotEmpty;

  bool get _searchActive => _textSearchActive || _tagSearchActive;

  /// 当前数据源的题材标签组（标签搜索的可选项）。
  FilterGroup? _themeTagGroup() {
    for (final g in _catalog.groups) {
      if (g.key == 'theme' && g.options.isNotEmpty) return g;
    }
    return null;
  }

  bool get _hasActiveFilter {
    for (final e in _filter.entries) {
      if (e.value.isEmpty) continue;
      if (_catalog.defaults[e.key] != e.value) return true;
    }
    return false;
  }

  Map<String, String> get _activeFilterMap =>
      Map<String, String>.from(_filter)..removeWhere((_, v) => v.isEmpty);

  Future<void> _loadCatalog() async {
    final req = ++_catalogReq;
    try {
      final catalog = await _reg.active().filterCatalog();
      if (!mounted || req != _catalogReq) return;
      setState(() {
        _catalog = catalog;
        _filter
          ..clear()
          ..addAll(catalog.defaults);
      });
    } catch (_) {
      if (!mounted || req != _catalogReq) return;
      setState(() {
        _catalog = const FilterCatalog();
        _filter.clear();
      });
    }
  }

  Future<void> _loadRecommend({bool next = false}) async {
    if (_recLoading) return;
    final req = ++_recReq;
    setState(() => _recLoading = true);
    final offset = next ? _recOffset + _recPageSize : 0;
    try {
      var list = await _reg.active().recommend(offset, _recPageSize);
      if (next && list.isEmpty && offset > 0) {
        // 翻到底后从头再来一批
        list = await _reg.active().recommend(0, _recPageSize);
        if (mounted && req == _recReq) _recOffset = 0;
      } else if (mounted && req == _recReq) {
        _recOffset = offset;
      }
      if (!mounted || req != _recReq) return;
      setState(() {
        _recs
          ..clear()
          ..addAll(list);
        _recLoading = false;
      });
    } catch (_) {
      if (!mounted || req != _recReq) return;
      setState(() => _recLoading = false);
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
    final src = _reg.active();
    try {
      final List<Comic> list;
      if (_tagSearchActive) {
        list = await src.searchTags(_tagQuery, _offset, _pageSize);
      } else if (_textSearchActive) {
        list = await src.search(_submitted, _offset, _pageSize, type: _searchType);
      } else if (_hasActiveFilter) {
        list = await src.browse(_activeFilterMap, _offset, _pageSize);
      } else {
        list = await src.discover(_offset, _pageSize, _onlyChinese);
      }
      if (!mounted || req != _reqId) return;
      setState(() {
        _items.addAll(list);
        _offset += list.length;
        if (list.length < _pageSize) _end = true;
        _loading = false;
        _loadingMore = false;
        _error = '';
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

  void _submit(String value) {
    final q = value.trim();
    if (q.isNotEmpty) widget.store.addSearchHistory(q);
    setState(() {
      _submitted = q;
      _tagQuery = const [];
    });
    _load(reset: true);
  }

  /// 提交标签搜索：按已选的全部标签（含手动输入）取交集查找作品。
  void _submitTagSearch() {
    if (_searchType != SearchType.tag) return;
    _addTagsFromInput();
    if (_selectedTags.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _tagQuery = List<String>.of(_selectedTags);
      _submitted = '';
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _load(reset: true);
  }

  bool get _isTagSelectedAny => _selectedTags.isNotEmpty;

  /// 某个标签名（归一化后）是否已选中。
  bool _isTagSelected(String name) {
    final norm = normalizeTagName(name);
    return _selectedTags.any((t) => normalizeTagName(t) == norm);
  }

  /// 把手动输入的标签名规整为已选标签；若命中已提供的题材标签，则用其标准名，
  /// 便于对应标签 chip 同步高亮。返回空串表示无效输入。
  String _canonicalTag(String raw) {
    final name = raw.trim().replaceFirst(RegExp(r'^#+'), '').trim();
    if (name.isEmpty) return '';
    final norm = normalizeTagName(name);
    for (final o in _themeTagGroup()?.options ?? const <FilterOption>[]) {
      if (normalizeTagName(o.label) == norm || o.value.toLowerCase() == name.toLowerCase()) {
        return o.label;
      }
    }
    return name;
  }

  /// 将输入框里的文字解析为标签（支持空格 / 逗号 / 顿号 / 分号分隔）并加入已选。
  /// 返回是否新增了标签。
  bool _addTagsFromInput() {
    final raw = _tagInputCtrl.text;
    final existing = _selectedTags.map(normalizeTagName).toSet();
    final added = <String>[];
    for (final part in raw.split(RegExp(r'[,，、;；\s]+'))) {
      final tag = _canonicalTag(part);
      if (tag.isEmpty) continue;
      if (!existing.add(normalizeTagName(tag))) continue;
      added.add(tag);
    }
    if (raw.isNotEmpty) _tagInputCtrl.clear();
    if (added.isEmpty) return false;
    setState(() => _selectedTags.addAll(added));
    return true;
  }

  void _toggleTagSearch(String label) {
    final norm = normalizeTagName(label);
    setState(() {
      final idx = _selectedTags.indexWhere((t) => normalizeTagName(t) == norm);
      if (idx >= 0) {
        _selectedTags.removeAt(idx);
      } else {
        _selectedTags.add(label);
      }
    });
  }

  /// 移除单个已选标签（含手动输入的标签）。
  void _removeTag(String tag) {
    final norm = normalizeTagName(tag);
    setState(() {
      _selectedTags.removeWhere((t) => normalizeTagName(t) == norm);
    });
  }

  /// 手动添加、且不在当前源提供列表中的标签。
  List<String> _manualOnlyTags() {
    final options = _themeTagGroup()?.options ?? const <FilterOption>[];
    final known = <String>{
      for (final o in options) normalizeTagName(o.label),
      for (final o in options) o.value.toLowerCase(),
    };
    return [
      for (final t in _selectedTags)
        if (!known.contains(normalizeTagName(t)) && !known.contains(t.toLowerCase())) t,
    ];
  }

  void _applyHistory(String q) {
    _queryCtrl.text = q;
    _queryCtrl.selection = TextSelection.collapsed(offset: q.length);
    FocusScope.of(context).unfocus();
    _submit(q);
  }

  void _clearSearch() {
    _queryCtrl.clear();
    _tagInputCtrl.clear();
    setState(() {
      _submitted = '';
      _tagQuery = const [];
      _selectedTags.clear();
    });
    _load(reset: true);
  }

  /// 切换「作品名 / 作者名 / 标签」搜索；已有搜索条件时立刻按新模式重搜。
  void _setSearchType(SearchType type) {
    if (_searchType == type) return;
    setState(() => _searchType = type);
    if (type == SearchType.tag) {
      FocusScope.of(context).unfocus();
    }
    if (_submitted.isNotEmpty || _tagQuery.isNotEmpty) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _load(reset: true);
    }
  }

  void _selectFilter(String key, String value) {
    setState(() {
      if (value.isEmpty) {
        _filter.remove(key);
      } else {
        _filter[key] = value;
        // 选中的标签若藏在折叠区里，自动展开该分组，保证能看到当前选中项
        for (final group in _catalog.groups) {
          if (group.key != key) continue;
          final idx = group.options.indexWhere((o) => o.value == value);
          if (idx >= _collapsedFilterCount) _expandedGroups.add(key);
          break;
        }
      }
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _load(reset: true);
  }

  void _resetFilters() {
    setState(() {
      _filter
        ..clear()
        ..addAll(_catalog.defaults);
    });
    _load(reset: true);
  }

  void _switchLanguage(bool onlyChinese) {
    if (_onlyChinese == onlyChinese) return;
    setState(() => _onlyChinese = onlyChinese);
    _load(reset: true);
  }

  void _openComic(Comic comic) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DetailPage(comic: comic, store: widget.store)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final showRec = !_searchActive && !_hasActiveFilter;
    final hasFilters = !_catalog.isEmpty;
    return RefreshIndicator(
      onRefresh: () async {
        await _load(reset: true);
        if (showRec) _loadRecommend();
      },
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('发现', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: scheme.onSurface)),
                  const SizedBox(height: 12),
                  if (_searchType != SearchType.tag) ...[
                    TextField(
                      controller: _queryCtrl,
                      textInputAction: TextInputAction.search,
                      onSubmitted: _submit,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: _searchType == SearchType.author ? '搜索作者名' : '搜索漫画标题',
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text('搜索', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                            for (final t in SearchType.values)
                              ChoiceChip(
                                key: ValueKey('search-type-${t.name}'),
                                label: Text(t.label, style: const TextStyle(fontSize: 12)),
                                selected: _searchType == t,
                                onSelected: (_) => _setSearchType(t),
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                              ),
                          ],
                        ),
                      ),
                      if (_submitted.isNotEmpty || _tagQuery.isNotEmpty)
                        TextButton(
                          onPressed: _clearSearch,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: const Size(0, 28),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text('清除搜索'),
                        ),
                    ],
                  ),
                  if (_searchType == SearchType.tag) _tagSearchPanel(scheme),
                  if (_submitted.isEmpty && _searchType != SearchType.tag)
                    _historySection(scheme),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      ChoiceChip(
                        label: const Text('有中文'),
                        selected: _onlyChinese,
                        onSelected: (_) => _switchLanguage(true),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('全部语言'),
                        selected: !_onlyChinese,
                        onSelected: (_) => _switchLanguage(false),
                      ),
                    ],
                  ),
                  if (_loading && _items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: LinearProgressIndicator(),
                    ),
                ],
              ),
            ),
          ),
          if (showRec) SliverToBoxAdapter(child: _recommendSection(scheme)),
          if (!_searchActive && hasFilters)
            SliverToBoxAdapter(child: _filterPanel(scheme)),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            sliver: SliverToBoxAdapter(
              child: SectionHeader(
                _tagSearchActive
                    ? '标签搜索结果'
                    : _textSearchActive
                        ? (_searchType == SearchType.author ? '作者搜索结果' : '搜索结果')
                        : _hasActiveFilter
                            ? '筛选结果'
                            : (_onlyChinese ? '中文热门' : '全站热门'),
                trailing: _items.isNotEmpty ? '${_items.length} 部' : '',
              ),
            ),
          ),
          if (_items.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              sliver: SliverGrid(
                gridDelegate: comicGridDelegate,
                delegate: SliverChildBuilderDelegate(
                  (ctx, i) => ComicCard(comic: _items[i], onTap: () => _openComic(_items[i])),
                  childCount: _items.length,
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              child: _footer(scheme),
            ),
          ),
        ],
      ),
    );
  }

  Widget _historySection(ColorScheme scheme) {
    final history = widget.store.searchHistory;
    if (history.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.history, size: 15, color: scheme.onSurfaceVariant),
              const SizedBox(width: 5),
              Text('搜索历史', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              if (!_historyExpanded)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text('${history.length}', style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                ),
              const Spacer(),
              TextButton(
                key: const ValueKey('search-history-toggle'),
                onPressed: () => setState(() => _historyExpanded = !_historyExpanded),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_historyExpanded ? '收起' : '展开', style: const TextStyle(fontSize: 12)),
                    const SizedBox(width: 1),
                    Icon(
                      _historyExpanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      size: 17,
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () {
                  setState(() => _historyExpanded = false);
                  widget.store.clearSearchHistory();
                },
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('清空', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (_historyExpanded)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final q in history)
                    InputChip(
                      label: Text(q, style: const TextStyle(fontSize: 12)),
                      onPressed: () => _applyHistory(q),
                      onDeleted: () => widget.store.removeSearchHistory(q),
                      deleteIcon: const Icon(Icons.close, size: 14),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _recommendSection(ColorScheme scheme) {
    if (!_recLoading && _recs.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text('推荐', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: scheme.onSurface)),
                const SizedBox(width: 8),
                Text('${_recs.length} 部', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                const Spacer(),
                TextButton.icon(
                  onPressed: _recLoading ? null : () => _loadRecommend(next: true),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('换一批'),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 230,
            child: _recs.isEmpty
                ? const Center(
                    child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: _recs.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (ctx, i) => SizedBox(
                      width: 112,
                      child: ComicCard(comic: _recs[i], onTap: () => _openComic(_recs[i])),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _filterPanel(ColorScheme scheme) {
    final groups = _catalog.groups.where((g) => g.options.isNotEmpty).toList();
    if (groups.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('筛选', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: scheme.onSurface)),
              const Spacer(),
              if (_hasActiveFilter)
                TextButton(
                  onPressed: _resetFilters,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('重置', style: TextStyle(fontSize: 12)),
                )
              else
                const SizedBox(height: 28),
            ],
          ),
          for (final group in groups)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 38,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        group.label,
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                  Expanded(child: _filterGroupWrap(group, scheme)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 一组筛选项：自动换行平铺；标签过多时默认只展示前几个，末尾追加「展开全部 / 收起」。
  Widget _filterGroupWrap(FilterGroup group, ColorScheme scheme) {
    final expanded = _expandedGroups.contains(group.key);
    final collapsible = group.options.length > _collapsedFilterCount;
    final visible = collapsible && !expanded
        ? group.options.take(_collapsedFilterCount).toList()
        : group.options;
    final selected = _filter[group.key] ?? '';
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (group.allowEmpty)
          _filterChip(
            key: ValueKey('filter-${group.key}-'),
            label: '全部',
            selected: selected.isEmpty,
            onTap: () => _selectFilter(group.key, ''),
          ),
        for (final option in visible)
          _filterChip(
            key: ValueKey('filter-${group.key}-${option.value}'),
            label: option.label,
            selected: selected == option.value,
            onTap: () => _selectFilter(group.key, option.value),
          ),
        if (collapsible)
          _filterToggleChip(
            key: ValueKey('filter-toggle-${group.key}'),
            label: expanded ? '收起' : '展开全部',
            expanded: expanded,
            onTap: () => setState(() {
              if (expanded) {
                _expandedGroups.remove(group.key);
              } else {
                _expandedGroups.add(group.key);
              }
            }),
          ),
      ],
    );
  }

  Widget _filterChip({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      key: key,
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
    );
  }

  Widget _filterToggleChip({
    required Key key,
    required String label,
    required bool expanded,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: scheme.primary.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: scheme.primary.withValues(alpha: 0.55)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: scheme.primary),
            ),
            const SizedBox(width: 2),
            Icon(
              expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: scheme.primary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _footer(ColorScheme scheme) {
    if (_items.isEmpty && _loading) return const SizedBox(height: 24);
    if (_items.isEmpty && _error.isNotEmpty) {
      return EmptyBox(
        '加载失败：$_error',
        actionLabel: '重试',
        onAction: () => _load(reset: true),
      );
    }
    if (_items.isNotEmpty && _loadingMore) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(8),
          child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }
    if (_items.isNotEmpty && _error.isNotEmpty) {
      return Column(
        children: [
          HintText('加载更多失败：$_error'),
          TextButton(onPressed: () => _load(reset: false), child: const Text('重试')),
        ],
      );
    }
    if (_end && _items.isNotEmpty) {
      return const HintText('没有更多了');
    }
    if (_items.isEmpty && !_loading) {
      if (_tagSearchActive) {
        return EmptyBox(
          _tagQuery.length > 1 ? '没有找到同时包含这些标签的作品' : '没有找到包含该标签的作品',
        );
      }
      return EmptyBox(
        _textSearchActive && _searchType == SearchType.author ? '没有找到该作者的作品' : '没有找到相关作品',
      );
    }
    return const SizedBox(height: 8);
  }

  /// 标签搜索模式：题材标签多选面板 + 手动输入标签 + 搜索按钮。
  Widget _tagSearchPanel(ColorScheme scheme) {
    final group = _themeTagGroup();
    final options = group?.options ?? const <FilterOption>[];
    if (options.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text(
          '当前数据源暂不支持标签搜索',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
      );
    }
    final expanded = _expandedGroups.contains('tag-search');
    final collapsible = options.length > _collapsedFilterCount;
    final visible = collapsible && !expanded
        ? options.take(_collapsedFilterCount).toList()
        : options;
    final manualTags = _manualOnlyTags();
    final hasInput = _tagInputCtrl.text.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.sell_outlined, size: 15, color: scheme.onSurfaceVariant),
              const SizedBox(width: 5),
              Text(
                '标签搜索（可多选，取交集）',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              if (_isTagSelectedAny || hasInput)
                TextButton(
                  key: const ValueKey('tag-search-clear'),
                  onPressed: () {
                    _tagInputCtrl.clear();
                    setState(() => _selectedTags.clear());
                  },
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('清空已选', style: TextStyle(fontSize: 12)),
                )
              else
                const SizedBox(height: 28),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('tag-search-input'),
                  controller: _tagInputCtrl,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addTagsFromInput(),
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.tag, size: 17),
                    prefixIconConstraints: const BoxConstraints(minWidth: 32),
                    hintText: '手动输入标签名，多个用空格或逗号分隔',
                    hintStyle: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              OutlinedButton(
                key: const ValueKey('tag-search-add'),
                onPressed: _addTagsFromInput,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('添加', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final option in visible)
                FilterChip(
                  key: ValueKey('tag-search-${option.value}'),
                  label: Text(option.label, style: const TextStyle(fontSize: 12)),
                  selected: _isTagSelected(option.label),
                  onSelected: (_) => _toggleTagSearch(option.label),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
                ),
              if (collapsible)
                _filterToggleChip(
                  key: const ValueKey('tag-search-toggle'),
                  label: expanded ? '收起' : '展开全部',
                  expanded: expanded,
                  onTap: () => setState(() {
                    if (expanded) {
                      _expandedGroups.remove('tag-search');
                    } else {
                      _expandedGroups.add('tag-search');
                    }
                  }),
                ),
            ],
          ),
          if (manualTags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '手动输入：',
                    style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                  ),
                  for (final tag in manualTags)
                    InputChip(
                      key: ValueKey('tag-search-manual-$tag'),
                      label: Text(tag, style: const TextStyle(fontSize: 12)),
                      selected: true,
                      showCheckmark: false,
                      onSelected: (_) => _removeTag(tag),
                      onDeleted: () => _removeTag(tag),
                      deleteIcon: const Icon(Icons.close, size: 14),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 0),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  _selectedTags.isEmpty
                      ? '选择 1 个或多个标签，也可手动输入标签，点右侧按钮精准搜索'
                      : '已选 ${_selectedTags.length} 个标签：${_selectedTags.join('、')}',
                  key: const ValueKey('tag-search-summary'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const ValueKey('tag-search-submit'),
                onPressed: (_selectedTags.isEmpty && !hasInput) ? null : _submitTagSearch,
                icon: const Icon(Icons.search_rounded, size: 16),
                label: Text(_tagQuery.isEmpty ? '搜索标签' : '重新搜索'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
