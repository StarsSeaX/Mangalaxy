import 'dart:async';
import 'dart:math' as math;

import '../models.dart';
import 'comic_source.dart';
import 'comment_parser.dart';
import 'criteria_search.dart';
import 'http.dart';
import 'site/copymanga_site_client.dart';
import 'site/copy_directory.dart';
import 'site/site_hosts.dart';
import 'site/site_html.dart';
import 'site/site_parsing.dart';
import 'source_config.dart';
import 'source_fingerprint.dart';

/// 拷贝漫画「网页通道」数据源：以纯 HTTP 访问网页站。
///
/// 与 `CopymangaSource`（api 域的 v3 接口）是两个独立引擎，互不影响。
/// 抓取走纯 HTTP（package:http），不依赖 WebView；节点池是网页站镜像域名，不是 api.* 域名。
class CopymangaSiteSource extends ComicSource {
  CopymangaSiteSource(
    this.cfg, {
    Future<List<String>> Function()? directory,
    void Function()? onStaleDirectory,
  }) : _directory =
           directory ??
           (() async => cfg.builtIn
               ? CopyDirectory.instance.siteHosts()
               : const <String>[]),
       _onStaleDirectory =
           onStaleDirectory ?? CopyDirectory.instance.invalidate {
    _hosts = cfg.hosts.isEmpty ? const [defaultHost] : cfg.hosts;
    _activeHost = _hosts.first;
  }

  final SourceConfig cfg;
  final Future<List<String>> Function() _directory;
  final void Function() _onStaleDirectory;

  @override
  SourceConfig get config => cfg;

  @override
  String get homepage => cfg.homepage.isEmpty ? defaultHomepage : cfg.homepage;

  @override
  String get description => cfg.note.isNotEmpty
      ? cfg.note
      : '拷贝漫画网页通道：搜索走站内接口，章节与页图走密文解密 · ${cfg.hosts.length} 个站点节点自动降级';

  late final List<String> _hosts;
  late String _activeHost;

  /// _activeHost 是否来自一次真实成功（而不是「列表第一个」的默认值）。
  bool _activeVerified = false;

  /// 最近一次目录发现的站点节点（排在静态节点池前面）。
  List<String> _freshHosts = const [];

  /// 最近失败过的节点（host → 失败时刻）：45 秒内排到候选末尾。
  final Map<String, int> _failedAt = {};

  String lastError = '';
  String get lastHost => _activeHost;

  final Map<String, CopymangaSiteClient> _clients = {};

  CopymangaSiteClient _clientFor(String host) => _clients.putIfAbsent(
    host,
    () => CopymangaSiteClient(
      host,
      referer: cfg.referer.isEmpty ? null : cfg.referer,
      timeout: const Duration(seconds: 10),
    ),
  );

  int get _now => DateTime.now().millisecondsSinceEpoch;

  // ---------------- 节点轮换 ----------------

  Future<List<String>> _candidateHosts() async {
    List<String> discovered = const [];
    try {
      final raw = await _directory();
      discovered = raw
          .map((h) => h.trim().replaceFirst(RegExp(r'/+$'), ''))
          .where((h) => h.isNotEmpty)
          .toList();
    } catch (_) {
      discovered = const [];
    }
    _freshHosts = discovered;
    final seen = <String>{};
    final out = <String>[];
    for (final h in [...discovered, ..._hosts]) {
      if (seen.add(h)) out.add(h);
    }
    return out;
  }

  List<String> _orderedHosts(List<String> all) {
    String seed;
    if (_activeVerified && all.contains(_activeHost)) {
      seed = _activeHost;
    } else if (_freshHosts.isNotEmpty) {
      seed = _freshHosts.first;
    } else {
      seed = _activeHost;
    }
    final base = SiteHosts.ordered(all, seed);
    final now = _now;
    final healthy = <String>[];
    final recent = <String>[];
    for (final h in base) {
      final t = _failedAt[h] ?? 0;
      if (now - t > _hostCooldownMs) {
        healthy.add(h);
      } else {
        recent.add(h);
      }
    }
    return [...healthy, ...recent];
  }

  void _invalidateDirectoryIfFresh() {
    if (_freshHosts.isNotEmpty) {
      try {
        _onStaleDirectory();
      } catch (_) {}
    }
  }

  /// 依次试节点，命中后把它提到最前。最多试 3 个、总耗时不超过 20 秒、单节点不超过 12 秒。
  Future<T> _withHosts<T>(
    Future<T> Function(CopymangaSiteClient client, String host) block,
  ) async {
    final ordered = _orderedHosts(await _candidateHosts());
    if (ordered.isEmpty) throw const SourceException('所有节点均不可用');
    final failedAliases = <String>{};
    final deferred = <String>[];
    var attempts = 0;
    SourceException? last;
    final deadline = _now + _callBudgetMs;

    Future<T?> attempt(String host) async {
      final remaining = deadline - _now;
      if (remaining <= 0) {
        last = const SourceException('节点响应超时（20 秒）');
        return null;
      }
      final limit = math.min(_attemptTimeoutMs, remaining);
      final hostName = SourceConfig.hostOf(host).isEmpty
          ? host
          : SourceConfig.hostOf(host);
      try {
        final value = await block(
          _clientFor(host),
          host,
        ).timeout(Duration(milliseconds: limit));
        _activeHost = host;
        _activeVerified = true;
        lastError = '';
        _failedAt.remove(host);
        return value;
      } on TimeoutException {
        last = SourceException('$hostName 响应超时（${limit ~/ 1000} 秒）');
        _failedAt[host] = _now;
        return null;
      } catch (e) {
        last = e is SourceException ? e : SourceException(describeError(e));
        _failedAt[host] = _now;
        return null;
      }
    }

    for (final host in ordered) {
      if (attempts >= _maxHostsPerCall) break;
      if (_now >= deadline) break;
      if (failedAliases.contains(SiteHosts.aliasKey(host))) {
        deferred.add(host);
        continue;
      }
      attempts++;
      final v = await attempt(host);
      if (v != null) return v;
      failedAliases.add(SiteHosts.aliasKey(host));
    }

    for (final host in deferred) {
      if (attempts >= _maxHostsPerCall) break;
      if (_now >= deadline) break;
      attempts++;
      final v = await attempt(host);
      if (v != null) return v;
    }

    lastError = last?.message ?? '所有节点均不可用';
    _invalidateDirectoryIfFresh();
    throw last ?? const SourceException('所有节点均不可用');
  }

  Comic _toComic(SiteCard card) => Comic(
    pw: card.slug,
    name: card.title,
    cover: card.cover,
    author: card.author,
    authorKeys: card.authorKeys,
  );

  /// 作者名是否与查询一致（按 ` / ` 拆开逐个比较，忽略大小写、空白与常见繁简差异）。
  /// 站内作者搜索会把名字相近的其它作者也带出来，必须用它过滤。
  static bool authorMatches(String authorField, String query) =>
      authorNameMatches(authorField, query);

  static String _normalizeAuthorName(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// 作者名 → 站内作者 path_word 缓存，分页加载时避免重复解析。
  final Map<String, String> _authorKeyCache = {};

  String _keyOfAuthor(SiteCard card, String query) {
    final names = splitAuthors(card.author);
    final keys = card.authorKeys;
    for (var i = 0; i < names.length; i++) {
      if (_normalizeAuthorName(names[i]) != _normalizeAuthorName(query)) {
        continue;
      }
      if (i < keys.length && keys[i].isNotEmpty) return keys[i];
    }
    return '';
  }

  // ---------------- 探活 ----------------

  @override
  Future<ProbeResult> probe() async {
    final t0 = _now;
    final all = await _candidateHosts();
    if (all.isEmpty) return const ProbeResult(false, '没有配置节点');
    final order = _orderedHosts(all).take(_maxProbeHosts).toList();
    final deadline = t0 + _probeBudgetMs;
    var reason = '所有节点都无响应';
    var endpoint = '';
    for (final host in order) {
      final remaining = deadline - _now;
      if (remaining < _minProbeLeftMs) break;
      endpoint = host;
      final hostName = SourceConfig.hostOf(host).isEmpty
          ? host
          : SourceConfig.hostOf(host);
      final client = _clientFor(host);
      final limit = math.min(remaining, _attemptProbeTimeoutMs);
      try {
        final list = await () async {
          final homeHtml = await client.home();
          if (!SiteHtml.looksLikeSiteHome(homeHtml)) {
            throw const SourceException('首页指纹不匹配（不是拷贝漫画，或被劫持/拦截）');
          }
          return client.discover(0, 24);
        }().timeout(Duration(milliseconds: limit));
        if (list.isNotEmpty) {
          _activeHost = host;
          _activeVerified = true;
          lastError = '';
          _failedAt.remove(host);
          return ProbeResult(
            true,
            '可用 · 示例《${list.first.title}》',
            elapsedMs: _now - t0,
            endpoint: host,
          );
        }
        _failedAt[host] = _now;
        reason = '$hostName 能连上但没解析出作品（/comics 页面结构可能变了）';
      } on TimeoutException {
        _failedAt[host] = _now;
        reason = '$hostName 在 ${limit ~/ 1000} 秒内没有响应';
      } catch (e) {
        _failedAt[host] = _now;
        final msg = e is SourceException ? e.message : describeError(e);
        reason = '$hostName：$msg';
      }
    }
    _invalidateDirectoryIfFresh();
    return ProbeResult(false, reason, elapsedMs: _now - t0, endpoint: endpoint);
  }

  // ---------------- 能力实现 ----------------

  @override
  Future<List<Comic>> discover(int offset, int limit, bool onlyChinese) async {
    final cards = await _withHosts((c, _) => c.discover(offset, limit));
    return cards.map(_toComic).toList();
  }

  @override
  Future<List<Comic>> search(
    String query,
    int offset,
    int limit, {
    SearchType type = SearchType.title,
  }) async {
    if (type == SearchType.author) {
      return _searchByAuthor(query, offset, limit);
    }
    if (type == SearchType.tag) {
      return searchTag(query, offset, limit);
    }
    final page = await _withHosts(
      (c, _) => c.search(query, offset: offset, limit: limit, qType: ''),
    );
    return page.items.map(_toComic).toList();
  }

  static final RegExp _slugRe = RegExp(r'^[a-zA-Z0-9_-]+$');

  /// 按单个题材标签浏览：标签名（如「愛情」/「校园」）先映射到 `theme` 的 path_word，
  /// 再按 `/comics?theme=<path_word>&ordering=-popular` 翻页。
  @override
  Future<List<Comic>> searchTag(String tag, int offset, int limit) async {
    final name = tag.trim();
    if (name.isEmpty) return const [];
    var value = '';
    try {
      final catalog = await filterCatalog();
      final norm = normalizeTagName(name);
      for (final g in catalog.groups) {
        if (g.key != 'theme') continue;
        for (final o in g.options) {
          if (o.value == name) {
            value = o.value;
            break;
          }
        }
        if (value.isEmpty) {
          for (final o in g.options) {
            if (o.label == name || normalizeTagName(o.label) == norm) {
              value = o.value;
              break;
            }
          }
        }
        if (value.isNotEmpty) break;
      }
    } catch (_) {
      // 筛选目录不可用时，若本身像 path_word 仍可尝试
    }
    if (value.isEmpty) {
      if (!_slugRe.hasMatch(name)) return const [];
      value = name;
    }
    final cards = await _withHosts(
      (c, _) => c.browse(
        {'theme': value, 'ordering': '-popular'},
        offset,
        limit,
      ),
    );
    return cards.map(_toComic).toList();
  }

  @override
  Future<List<Comic>> searchAuthor(
    String author,
    int offset,
    int limit, {
    String authorKey = '',
  }) => _searchByAuthor(author, offset, limit, authorKey: authorKey);

  /// 按作者搜索：优先走精确作者主页（`/author/{key}/comics`）；
  /// 没有作者标识时先用站内搜索接口解析出 path_word；
  /// 都拿不到时才退回站内模糊搜索并只保留同名作者的作品。
  Future<List<Comic>> _searchByAuthor(
    String author,
    int offset,
    int limit, {
    String authorKey = '',
  }) async {
    final q = author.trim();
    if (q.isEmpty) return const [];
    var key = authorKey.trim();
    if (key.isEmpty) key = _authorKeyCache[_normalizeAuthorName(q)] ?? '';
    if (key.isEmpty) {
      try {
        final probe = await _withHosts(
          (c, _) => c.search(q, offset: 0, limit: 30, qType: 'author'),
        );
        for (final card in probe.items) {
          if (!authorMatches(card.author, q)) continue;
          final found = _keyOfAuthor(card, q);
          if (found.isNotEmpty) {
            key = found;
            break;
          }
        }
      } catch (_) {
        // 解析作者标识失败时继续走下方兜底
      }
      if (key.isNotEmpty) _authorKeyCache[_normalizeAuthorName(q)] = key;
    }
    if (key.isNotEmpty) {
      return _authorWorksByKey(key, q, offset, limit);
    }
    final page = await _withHosts(
      (c, _) => c.search(q, offset: offset, limit: limit, qType: 'author'),
    );
    return page.items
        .where((card) => authorMatches(card.author, q))
        .map(_toComic)
        .toList();
  }

  /// 作者作品分页缓存（已按作品作者名过滤）。
  final Map<String, FilteredFeedPager> _authorPagers = {};

  /// 按作者主页取作品并过滤掉作者页里混入的其它作者作品，保证结果都带有该作者。
  Future<List<Comic>> _authorWorksByKey(
    String key,
    String author,
    int offset,
    int limit,
  ) {
    final cacheKey = '$key|${normalizeTagName(author)}';
    var pager = _authorPagers[cacheKey];
    if (pager == null) {
      if (_authorPagers.length >= 16) _authorPagers.clear();
      pager = FilteredFeedPager(
        fetch: (off, lim) async {
          final cards = await _withHosts(
            (c, _) => c.authorComics(key, off, lim),
          );
          return cards.map(_toComic).toList();
        },
        test: (c) async => authorMatches(c.author, author),
        pageSize: 30,
        maxItems: 300,
      );
      _authorPagers[cacheKey] = pager;
    }
    return pager.slice(offset, limit);
  }

  @override
  List<RankBoard> get rankBoards => const [
    RankBoard.maleDay,
    RankBoard.maleWeek,
    RankBoard.maleMonth,
    RankBoard.maleTotal,
    RankBoard.femaleDay,
    RankBoard.femaleWeek,
    RankBoard.femaleMonth,
    RankBoard.femaleTotal,
  ];

  @override
  Future<List<RankItem>> ranking(RankBoard board, int limit) async {
    final type = board.audience == RankAudience.female ? 'female' : 'male';
    final table = switch (board.period) {
      RankPeriod.day => 'day',
      RankPeriod.week => 'week',
      RankPeriod.month => 'month',
      RankPeriod.total => 'total',
      _ => switch (board) {
        RankBoard.rating => 'month',
        RankBoard.popular => 'total',
        _ => 'day',
      },
    };
    final entries = await _withHosts(
      (c, _) => c.ranking(type: type, table: table),
    );
    final take = entries.take(math.max(1, limit)).toList();
    final out = <RankItem>[];
    for (var i = 0; i < take.length; i++) {
      final e = take[i];
      final card = e.card;
      final comic = Comic(
        pw: card.slug,
        name: card.title,
        cover: card.cover,
        author: card.author,
        authorKeys: e.authorKeys,
      );
      final riseSort = switch (e.trend) {
        RankTrend.up => 1,
        RankTrend.down => -1,
        RankTrend.flat => 0,
      };
      out.add(
        RankItem(
          comic: comic,
          sort: e.rank > 0 ? e.rank : i + 1,
          riseSort: riseSort,
          popular: e.popular,
          authorCount: e.authorCount,
        ),
      );
    }
    return out;
  }

  FilterCatalog? _catalog;
  int _catalogAt = 0;
  static const int _catalogTtlMs = 10 * 60 * 1000;

  @override
  Future<FilterCatalog> filterCatalog() async {
    final cached = _catalog;
    if (cached != null && _now - _catalogAt < _catalogTtlMs) return cached;
    final catalog = await _withHosts((c, _) => c.filterCatalog());
    _catalog = catalog;
    _catalogAt = _now;
    return catalog;
  }

  @override
  Future<List<Comic>> browse(
    Map<String, String> filter,
    int offset,
    int limit,
  ) async {
    final cards = await _withHosts((c, _) => c.browse(filter, offset, limit));
    return cards.map(_toComic).toList();
  }

  /// 详情（含全部版本的章节）按 slug 缓存 5 分钟：详情补充信息与切换版本都不重复抓页。
  final Map<String, ({SiteDetail detail, int at})> _detailCache = {};
  static const int _detailTtlMs = 300000;

  Future<SiteDetail> _getDetail(String slug) async {
    final hit = _detailCache[slug];
    if (hit != null && _now - hit.at < _detailTtlMs) return hit.detail;
    final d = await _withHosts((c, _) => c.detail(slug));
    if (_detailCache.length > 32) _detailCache.clear();
    _detailCache[slug] = (detail: d, at: _now);
    return d;
  }

  @override
  Future<ComicDetail?> detail(Comic comic) async {
    final slug = comic.pw.trim();
    if (slug.isEmpty) return null;
    final d = await _getDetail(slug);
    return ComicDetail(
      status: normalizeStatusText(d.status),
      updatedAt: d.updatedAt,
      brief: d.summary,
      tags: d.tags,
    );
  }

  @override
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async {
    final d = await _getDetail(comic.pw);
    // 网页版的版本分组信息随章节目录一起下发：按分组名归类并统计章节数
    final counts = <String, int>{};
    for (final ch in d.chapters) {
      counts[ch.group] = (counts[ch.group] ?? 0) + 1;
    }
    final groups = [
      for (final e in counts.entries)
        ChapterGroup(key: e.key, name: e.key, count: e.value),
    ]..sort((a, b) {
        if (a.name == '全部' && b.name != '全部') return -1;
        if (b.name == '全部' && a.name != '全部') return 1;
        return b.count.compareTo(a.count);
      });
    final wanted = group.trim();
    final String active;
    if (wanted.isNotEmpty && counts.containsKey(wanted)) {
      active = wanted;
    } else if (counts.containsKey('全部')) {
      active = '全部';
    } else {
      active = groups.isEmpty ? '全部' : groups.first.key;
    }
    final picked = groups.length > 1
        ? d.chapters.where((ch) => ch.group == active).toList()
        : d.chapters;
    final items = [
      for (final ch in picked)
        Chapter(cid: ch.id, name: ch.name, volume: ch.group, lang: 'zh'),
    ];
    final note = StringBuffer();
    if (d.chapterSource == 'dom') {
      note.write('章节由页面 DOM 回退解析（密文通道不可用');
      if (d.note.isNotEmpty) note.write('：${d.note}');
      note.write('）。');
    }
    return ChapterList(
      items: items,
      note: note.toString().trim(),
      lang: 'zh',
      groups: groups,
      activeGroup: active,
    );
  }

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async {
    final path =
        '/comic/${CopymangaSiteClient.enc(comic.pw)}/chapter/${CopymangaSiteClient.enc(chapter.cid)}';
    final rd = await _withHosts((c, _) => c.reader(path));
    return [
      for (var i = 0; i < rd.images.length; i++)
        PageImage(index: i, url: rd.images[i]),
    ];
  }

  /// 章节评论：网页版的章节 id 与接口版一致，直接读同一套 `/api/v3/roasts`。
  /// 优先用当前站点对应的 `api.{域名}`，不可用时退回内置接口节点。
  @override
  Future<ChapterCommentFeed?> comments(
    Comic comic,
    Chapter chapter, {
    int offset = 0,
    int limit = 10,
  }) async {
    final cid = chapter.cid.trim();
    if (cid.isEmpty) return null;
    final off = offset < 0 ? 0 : offset;
    final siteBase = _activeHost.replaceFirst(RegExp(r'/+$'), '');
    final siteHost = SourceConfig.hostOf(siteBase).toLowerCase();
    final bare = siteHost.startsWith('www.') ? siteHost.substring(4) : siteHost;
    final candidates = <String>{
      if (bare.isNotEmpty) 'https://api.$bare',
      'https://api.copy-manga.com',
      'https://api.copy2000.online',
    }.toList();
    final headers = <String, String>{
      'User-Agent': browserUa,
      'Accept': 'application/json',
      'platform': '2',
      'Origin': siteBase,
      'Referer': '$siteBase/',
    };
    Object? lastError;
    for (final host in candidates) {
      try {
        final url =
            '$host/api/v3/roasts?chapter_id=${Uri.encodeQueryComponent(cid)}'
            '&limit=${limit.clamp(1, 30)}&offset=$off&_update=true&platform=2';
        final r = await httpGet(
          url,
          headers: headers,
          timeout: const Duration(seconds: 8),
        );
        final env = SourceFingerprint.parseEnvelope(r.body);
        if (!env.ok || env.root == null) {
          lastError = SourceException(env.reason);
          continue;
        }
        return parseChapterCommentFeed(env.root!, offset: off);
      } catch (e) {
        lastError = e;
      }
    }
    throw SourceException(
      lastError is SourceException
          ? lastError.message
          : (lastError == null ? '评论加载失败' : describeError(lastError)),
    );
  }

  @override
  Map<String, String>? imageHeaders(String url) {
    if (url.trim().isEmpty) return null;
    final u = url.toLowerCase();
    final own = [_activeHost, ..._freshHosts, ..._hosts].any((h) {
      final host = SourceConfig.hostOf(h).toLowerCase();
      return host.isNotEmpty && u.contains('://$host');
    });
    final onCdn = _cdnMarkers.any(u.contains);
    if (!own && !onCdn) return null;
    return {
      'User-Agent': browserUa,
      'Referer': '${_activeHost.replaceFirst(RegExp(r'/+$'), '')}/',
    };
  }

  static const String defaultHost = 'https://www.copy5000.com';
  static const String defaultHomepage = 'https://www.copy5000.com';
  static const String browserUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/113.0.0.0 Safari/537.36';

  static const int _maxHostsPerCall = 3;
  static const int _maxProbeHosts = 3;
  static const int _probeBudgetMs = 12000;
  static const int _attemptProbeTimeoutMs = 5500;
  static const int _minProbeLeftMs = 2500;
  static const int _callBudgetMs = 20000;
  static const int _attemptTimeoutMs = 12000;
  static const int _hostCooldownMs = 45000;

  static const List<String> _cdnMarkers = [
    'mangafunb',
    'xsskc',
    'mangacopy',
    '2026copy',
    '2025copy',
    '2027copy',
    'copy-manga',
    'copy20',
    'copymanga',
    'copy3000',
  ];
}
