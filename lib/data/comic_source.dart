import '../models.dart';
import 'criteria_search.dart';
import 'http.dart';
import 'source_config.dart';

/// 源自己的异常：message 是中文原话，直接显示给用户。
class SourceException implements Exception {
  final String message;
  final int code;

  const SourceException(this.message, {this.code = 0});

  @override
  String toString() => message;
}

/// 风控 / 限流 / 敏感接口返回空数据：换节点没用，应停止重试并把原话交给用户。
class RiskControlException extends SourceException {
  const RiskControlException(super.message);
}

/// 拿到的东西根本不是 JSON：被劫持、被运营商插页，或者用户填的是网页地址。
class NotJsonException extends SourceException {
  const NotJsonException(super.message);
}

/// 请求参数被源站拒绝（如 limit 超过上限）：换节点也没用，直接告诉用户原因。
class InvalidRequestException extends SourceException {
  const InvalidRequestException(super.message);
}

/// 探活结果。message 直接显示给用户，写人话，不要抛堆栈。
class ProbeResult {
  final bool ok;
  final String message;
  final int elapsedMs;

  /// 实际命中的节点，便于用户判断是不是自己填错了。
  final String endpoint;

  const ProbeResult(
    this.ok,
    this.message, {
    this.elapsedMs = 0,
    this.endpoint = '',
  });
}

/// 漫画源契约。所有 UI 只依赖这个接口，不依赖任何站点的字段名或域名。
abstract class ComicSource {
  SourceConfig get config;
  String get id => config.id;
  String get displayName => config.name;
  String get homepage => config.homepage;
  String get description => config.note;

  /// 发现：按热度倒序分页。
  Future<List<Comic>> discover(int offset, int limit, bool onlyChinese);

  /// 搜索。[type] 为按作品名或按作者名搜索。
  Future<List<Comic>> search(
    String query,
    int offset,
    int limit, {
    SearchType type = SearchType.title,
  });

  /// 按作者搜索其全部作品。能拿到源内作者标识（[authorKey]）时走精确作者索引，
  /// 否则退化为按作者名搜索。
  Future<List<Comic>> searchAuthor(
    String author,
    int offset,
    int limit, {
    String authorKey = '',
  }) => search(author, offset, limit, type: SearchType.author);

  /// 单标签分页（标签按热度倒序）。默认返回空列表，表示当前源不支持标签搜索；
  /// 支持标签的源（拷贝 v3 / 网页版 / MangaDex）各自覆盖。
  Future<List<Comic>> searchTag(String tag, int offset, int limit) async =>
      const [];

  /// 按标签搜索：多个标签取交集（作品需同时包含所有已选标签），越选越精准。
  Future<List<Comic>> searchTags(List<String> tags, int offset, int limit) =>
      searchByCriteria(SearchCriteria(tags: tags), offset, limit);

  static const int _criteriaTtlMs = 5 * 60 * 1000;
  final Map<String, ({CriteriaPager pager, int at})> _criteriaCache = {};

  /// 组合搜索：作者与标签同为「同时命中」条件。
  ///
  /// 同时选了作者和标签时，先把范围缩小到该作者的作品，再逐个核对作者作品
  /// 是否包含全部已选标签（不依赖标签列表的长度与排序，避免作者作品排在标签
  /// 列表很后面时被漏掉）。其余情况（只选标签 / 只选作者）把每个条件各当成
  /// 一条按热度排序的分页流，在客户端做交集；支持原生查询的子类可覆盖。
  Future<List<Comic>> searchByCriteria(
    SearchCriteria criteria,
    int offset,
    int limit,
  ) async {
    if (criteria.isEmpty) return const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    final key = criteria.cacheKey;
    var hit = _criteriaCache[key];
    if (hit == null || now - hit.at > _criteriaTtlMs) {
      if (_criteriaCache.length >= 8) {
        _criteriaCache.remove(_criteriaCache.keys.first);
      }
      hit = (pager: _buildCriteriaPager(criteria), at: now);
      _criteriaCache[key] = hit;
    }
    return hit.pager.slice(offset, limit);
  }

  CriteriaPager _buildCriteriaPager(SearchCriteria criteria) {
    if (criteria.hasAuthors && criteria.hasTags) {
      final wanted = {for (final t in criteria.tags) normalizeTagName(t)};
      return FilteredFeedPager(
        fetch: _authorWorksFeed(criteria),
        test: (c) async => _coversAllTags(await _tagsForCriteria(c), wanted),
      );
    }
    return FeedIntersection(_feedsFor(criteria));
  }

  List<FeedFetcher> _feedsFor(SearchCriteria criteria) {
    final feeds = <FeedFetcher>[];
    for (var i = 0; i < criteria.authors.length; i++) {
      final name = criteria.authors[i];
      final key = i < criteria.authorKeys.length ? criteria.authorKeys[i] : '';
      feeds.add(
        (off, lim) => searchAuthor(name, off, lim, authorKey: key),
      );
    }
    for (final tag in criteria.tags) {
      feeds.add((off, lim) => searchTag(tag, off, lim));
    }
    return feeds;
  }

  /// 作者作品候选流：多个作者时取各作者作品流的交集（作品需同时包含已选作者）。
  FeedFetcher _authorWorksFeed(SearchCriteria criteria) {
    final authors = <FeedFetcher>[];
    for (var i = 0; i < criteria.authors.length; i++) {
      final name = criteria.authors[i];
      final key = i < criteria.authorKeys.length ? criteria.authorKeys[i] : '';
      authors.add((off, lim) => searchAuthor(name, off, lim, authorKey: key));
    }
    if (authors.length == 1) return authors.first;
    final intersection = FeedIntersection(authors);
    return (off, lim) => intersection.slice(off, lim);
  }

  /// 组合条件筛选用的作品标签：优先详情接口给出的完整标签，详情不可用时退回列表标签。
  Future<List<String>> _tagsForCriteria(Comic comic) async {
    try {
      final d = await detail(comic);
      if (d != null && d.tags.isNotEmpty) return d.tags;
    } catch (_) {
      // 详情失败时退回列表里的标签
    }
    return comic.tags;
  }

  static bool _coversAllTags(List<String> tags, Set<String> wanted) {
    if (wanted.isEmpty) return true;
    final have = {for (final t in tags) normalizeTagName(t)};
    return wanted.every(have.contains);
  }

  /// 榜单（含名次、升降与热度）。各源通过 [rankBoards] 声明自己支持哪些榜单。
  Future<List<RankItem>> ranking(RankBoard board, int limit);

  /// 当前源支持的榜单类型（默认只支持人气榜）。
  List<RankBoard> get rankBoards => const [RankBoard.popular];

  /// 推荐流。不支持独立推荐接口的源回退到发现列表。
  Future<List<Comic>> recommend(int offset, int limit) =>
      discover(offset, limit, true);

  /// 筛选菜单目录。返回空目录表示当前源不支持标签筛选。
  Future<FilterCatalog> filterCatalog() async => const FilterCatalog();

  /// 按筛选条件浏览，filter 为「分组 key → 选中 option value」，空值代表全部/默认。
  Future<List<Comic>> browse(
    Map<String, String> filter,
    int offset,
    int limit,
  ) => discover(offset, limit, true);

  /// 详情补充信息：连载状态、最后更新时间、简介与题材标签。
  /// 返回 null 表示当前源不提供（详情页退化为展示列表数据里的简介 / 标签）。
  Future<ComicDetail?> detail(Comic comic) async => null;

  /// 目录。优先返回中文章节，没有则回退并说明。
  /// [group] 为版本分组 key（见 [ChapterList.groups]），空串表示使用默认版本。
  Future<ChapterList> chapters(Comic comic, {String group = ''});

  /// 某一话的页图列表，按阅读顺序排列。
  Future<List<PageImage>> pages(Comic comic, Chapter chapter);

  /// 某一话的读者评论（分页）。返回 null 表示当前数据源不提供评论，阅读器不展示评论区。
  Future<ChapterCommentFeed?> comments(
    Comic comic,
    Chapter chapter, {
    int offset = 0,
    int limit = 10,
  }) async => null;

  /// 图片请求需要的额外请求头；null 表示这张图不归我管。
  Map<String, String>? imageHeaders(String url) => null;

  /// 连通性自检默认实现：真的拿到作品才算可用。
  Future<ProbeResult> probe() async {
    final t0 = DateTime.now().millisecondsSinceEpoch;
    try {
      final list = await discover(0, 2, true);
      final ms = DateTime.now().millisecondsSinceEpoch - t0;
      if (list.isEmpty) {
        return ProbeResult(false, '能连通，但没拿到作品（可能被限频或库为空）', elapsedMs: ms);
      }
      return ProbeResult(true, '可用 · 示例《${list.first.name}》', elapsedMs: ms);
    } catch (e) {
      return ProbeResult(
        false,
        describeError(e),
        elapsedMs: DateTime.now().millisecondsSinceEpoch - t0,
      );
    }
  }
}

/// 注册表里的一项：配置 + 由它构造出的实现。
class SourceEntry {
  final SourceConfig config;
  final ComicSource source;

  const SourceEntry(this.config, this.source);
}
