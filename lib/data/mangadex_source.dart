import 'dart:convert';

import '../app_info.dart';
import '../models.dart';
import 'comic_source.dart';
import 'http.dart';
import 'source_config.dart';

/// MangaDex 数据源 —— 官方公开 API（https://api.mangadex.org/docs/）。
///
/// 详情 / 目录 / 页图全部开放；有中文章节（availableTranslatedLanguage=zh），
/// 页图走官方 @Home 分发网络（每话只请求一次 /at-home/server，结果内存缓存 10 分钟）。
class MangaDexSource extends ComicSource {
  MangaDexSource(this.cfg);

  final SourceConfig cfg;

  @override
  SourceConfig get config => cfg;

  @override
  String get homepage => cfg.homepage.isEmpty ? defaultHomepage : cfg.homepage;

  @override
  String get description => cfg.note.isNotEmpty
      ? cfg.note
      : 'MangaDex 公开 API · 详情/目录/页图全开放 · 优先取中文章节，无中文时回退并标注';

  String get _api {
    if (cfg.hosts.isEmpty) return defaultApi;
    return cfg.hosts.first.replaceFirst(RegExp(r'/+$'), '');
  }

  String get _uploads =>
      (cfg.coverBase.isEmpty ? defaultUploads : cfg.coverBase).replaceFirst(RegExp(r'/+$'), '');

  String lastError = '';
  String lastCall = '—';

  String _buildUrl(String path, List<MapEntry<String, String>> params) {
    final q = params
        .map((p) => '${Uri.encodeQueryComponent(p.key)}=${Uri.encodeQueryComponent(p.value)}')
        .join('&');
    return '$_api$path${q.isEmpty ? '' : '?$q'}';
  }

  Future<Map<String, dynamic>> _get(String url) async {
    lastCall = Uri.parse(url).path;
    HttpResult r;
    try {
      r = await httpGet(
        url,
        headers: const {'User-Agent': ua, 'Accept': 'application/json'},
        timeout: const Duration(seconds: 15),
      );
    } catch (e) {
      lastError = describeError(e);
      throw SourceException(lastError);
    }
    if (r.status < 200 || r.status >= 300) {
      lastError = 'HTTP ${r.status}';
      final cut = r.body.length > 160 ? r.body.substring(0, 160) : r.body;
      throw SourceException('HTTP ${r.status} $cut');
    }
    if (r.body.trim().isEmpty) {
      lastError = '空响应';
      throw const SourceException('空响应');
    }
    Map<String, dynamic> root;
    try {
      root = Map<String, dynamic>.from(jsonDecode(r.body) as Map);
    } catch (_) {
      lastError = 'JSON 解析失败';
      throw const SourceException('JSON 解析失败');
    }
    if (root['result'] == 'error') {
      final raw = '${root['errors']}';
      final msg = raw.length > 160 ? raw.substring(0, 160) : raw;
      lastError = msg;
      throw SourceException('接口错误：$msg');
    }
    lastError = '';
    return root;
  }

  List<MapEntry<String, String>> _listParams(int limit, int offset) => [
        MapEntry('limit', limit.clamp(1, 100).toString()),
        MapEntry('offset', (offset < 0 ? 0 : offset).toString()),
        const MapEntry('includes[]', 'cover_art'),
        const MapEntry('includes[]', 'author'),
        const MapEntry('includes[]', 'artist'),
        const MapEntry('contentRating[]', 'safe'),
        const MapEntry('contentRating[]', 'suggestive'),
        const MapEntry('contentRating[]', 'erotica'),
      ];

  @override
  Map<String, String>? imageHeaders(String url) {
    final host = SourceConfig.hostOf(url).toLowerCase();
    if (host.isEmpty) return null;
    final allowed = <String>{
      'mangadex.org',
      if (SourceConfig.hostOf(_uploads).isNotEmpty) SourceConfig.hostOf(_uploads).toLowerCase(),
      if (SourceConfig.hostOf(_api).isNotEmpty) SourceConfig.hostOf(_api).toLowerCase(),
    };
    final hit = allowed.any((a) => host == a || host.endsWith('.$a'));
    return hit ? const {'User-Agent': ua} : null;
  }

  // ---------------- 解析 ----------------

  static String _str(Object? v) => v is String ? v : '';

  static Map<String, dynamic> _obj(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

  static List<Map<String, dynamic>> _arrOfObj(Object? v) =>
      v is List ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];

  /// 标题：简中 > 繁中 > altTitles 里的中文 > 英文 > 罗马字 > 任意。
  static String _pickTitle(Map<String, dynamic> a) {
    final titleRaw = a['title'];
    if (titleRaw is! Map) return '';
    final title = Map<String, dynamic>.from(titleRaw);
    for (final k in const ['zh', 'zh-hk', 'zh-tw']) {
      final v = _str(title[k]);
      if (v.trim().isNotEmpty) return v;
    }
    for (final e in _arrOfObj(a['altTitles'])) {
      for (final k in const ['zh', 'zh-hk', 'zh-tw']) {
        final v = _str(e[k]);
        if (v.trim().isNotEmpty) return v;
      }
    }
    for (final k in const ['en', 'ja-ro', 'ja', 'ko']) {
      final v = _str(title[k]);
      if (v.trim().isNotEmpty) return v;
    }
    for (final v in title.values) {
      if (v is String && v.trim().isNotEmpty) return v;
    }
    return '';
  }

  /// 简介：中文优先，回退英文。
  static String _pickDesc(Map<String, dynamic> a) {
    final dRaw = a['description'];
    if (dRaw is! Map) return '';
    final d = Map<String, dynamic>.from(dRaw);
    for (final k in const ['zh', 'zh-hk', 'zh-tw', 'en']) {
      final v = _str(d[k]);
      if (v.trim().isNotEmpty) return v.replaceAll('\n', ' ').trim();
    }
    return '';
  }

  static List<Map<String, dynamic>> _relObjects(Map<String, dynamic> o) => _arrOfObj(o['relationships']);

  String _coverOf(Map<String, dynamic> o, String mangaId) {
    String file = '';
    for (final rel in _relObjects(o)) {
      if (_str(rel['type']) == 'cover_art') {
        file = _str(_obj(rel['attributes'])['fileName']);
        break;
      }
    }
    if (file.isEmpty) return '';
    return '$_uploads/covers/$mangaId/$file.512.jpg';
  }

  static String _authorOf(Map<String, dynamic> o) {
    final rel = _relObjects(o);
    List<String> names(String type) => rel
        .where((r) => _str(r['type']) == type)
        .map((r) => _str(_obj(r['attributes'])['name']))
        .where((n) => n.isNotEmpty)
        .toList();
    final a = names('author');
    final b = names('artist');
    final picked = a.isNotEmpty ? a : b;
    return picked.toSet().join(' / ');
  }

  static List<String> _tagsOf(Map<String, dynamic> a) {
    final raw = a['tags'];
    if (raw is! List) return const [];
    final out = <String>[];
    for (final t in raw) {
      if (t is! Map) continue;
      final name = _obj(_obj(t)['attributes'])['name'];
      if (name is! Map) continue;
      final zh = _str(name['zh']);
      final en = _str(name['en']);
      final pick = zh.isNotEmpty ? zh : en;
      if (pick.isNotEmpty) out.add(pick);
      // 保留足够多的标签，便于「作者 + 标签」组合搜索在作者作品里筛选标签
      if (out.length >= 20) break;
    }
    return out;
  }

  Comic? _parseComic(Map<String, dynamic> o) {
    final mangaId = _str(o['id']);
    if (mangaId.isEmpty) return null;
    final aRaw = o['attributes'];
    if (aRaw is! Map) return null;
    final a = Map<String, dynamic>.from(aRaw);
    final name = _pickTitle(a);
    if (name.isEmpty) return null;
    final yearRaw = a['year'];
    return Comic(
      pw: mangaId,
      name: name,
      cover: _coverOf(o, mangaId),
      author: _authorOf(o),
      brief: _pickDesc(a),
      status: statusName(_str(a['status'])),
      tags: _tagsOf(a),
      year: yearRaw is int ? yearRaw : int.tryParse('${yearRaw ?? ''}') ?? 0,
    );
  }

  List<Comic> _parseList(Map<String, dynamic> root) =>
      _arrOfObj(root['data']).map(_parseComic).whereType<Comic>().toList();

  // ---------------- 能力实现 ----------------

  @override
  Future<List<Comic>> discover(int offset, int limit, bool onlyChinese) async {
    final params = _listParams(limit, offset)
      ..add(const MapEntry('order[followedCount]', 'desc'))
      ..add(const MapEntry('hasAvailableChapters', 'true'));
    if (onlyChinese) params.add(const MapEntry('availableTranslatedLanguage[]', 'zh'));
    return _parseList(await _get(_buildUrl('/manga', params)));
  }

  @override
  Future<List<Comic>> search(String query, int offset, int limit, {SearchType type = SearchType.title}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    if (type == SearchType.author) return _searchAuthor(q, offset, limit);
    if (type == SearchType.tag) return searchTag(q, offset, limit);
    final params = _listParams(limit, offset)
      ..add(MapEntry('title', q))
      ..add(const MapEntry('order[relevance]', 'desc'))
      ..add(const MapEntry('hasAvailableChapters', 'true'));
    return _parseList(await _get(_buildUrl('/manga', params)));
  }

  static final RegExp _uuidRe = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// 标签名（或标签 UUID）→ MangaDex 标签 UUID；找不到返回空串。
  Future<String> _tagIdOf(String tag) async {
    final name = tag.trim();
    if (name.isEmpty) return '';
    if (_uuidRe.hasMatch(name)) return name;
    final norm = normalizeTagName(name);
    try {
      final catalog = await filterCatalog();
      for (final g in catalog.groups) {
        if (g.key != 'theme') continue;
        for (final o in g.options) {
          if (o.label == name || normalizeTagName(o.label) == norm) return o.value;
        }
      }
    } catch (_) {
      // 标签表拿不到时只能靠 UUID 直传
    }
    return '';
  }

  /// 单标签查询：`includedTags[]` 由服务端过滤，按人气倒序。
  @override
  Future<List<Comic>> searchTag(String tag, int offset, int limit) async {
    final id = await _tagIdOf(tag);
    if (id.isEmpty) return const [];
    final params = _listParams(limit, offset)
      ..add(MapEntry('includedTags[]', id))
      ..add(const MapEntry('order[followedCount]', 'desc'))
      ..add(const MapEntry('hasAvailableChapters', 'true'));
    return _parseList(await _get(_buildUrl('/manga', params)));
  }

  /// 组合搜索：MangaDex 原生支持多个 `includedTags[]`（服务端交集），
  /// 只选标签时一次请求直接分页；带作者条件时回退到通用的客户端交集。
  @override
  Future<List<Comic>> searchByCriteria(
    SearchCriteria criteria,
    int offset,
    int limit,
  ) async {
    if (criteria.isEmpty) return const [];
    if (criteria.authors.isNotEmpty) {
      return super.searchByCriteria(criteria, offset, limit);
    }
    final ids = <String>[];
    for (final t in criteria.tags) {
      final id = await _tagIdOf(t);
      if (id.isEmpty) return const [];
      if (!ids.contains(id)) ids.add(id);
    }
    if (ids.isEmpty) return const [];
    final params = _listParams(limit, offset);
    for (final id in ids) {
      params.add(MapEntry('includedTags[]', id));
    }
    params
      ..add(const MapEntry('order[followedCount]', 'desc'))
      ..add(const MapEntry('hasAvailableChapters', 'true'));
    return _parseList(await _get(_buildUrl('/manga', params)));
  }

  /// MangaDex 的 authorOrArtist 只认作者 UUID：先 `/author?name=` 找作者，再查其作品。
  Future<List<Comic>> _searchAuthor(String author, int offset, int limit) async {
    final root = await _get(_buildUrl('/author', [
      const MapEntry('limit', '8'),
      MapEntry('name', author),
    ]));
    final ids = _arrOfObj(root['data'])
        .map((e) => _str(e['id']))
        .where((e) => e.isNotEmpty)
        .take(4)
        .toList();
    if (ids.isEmpty) return const [];
    final out = <Comic>[];
    final seen = <String>{};
    for (final id in ids) {
      final params = _listParams(limit, offset)
        ..add(MapEntry('authorOrArtist', id))
        ..add(const MapEntry('order[relevance]', 'desc'))
        ..add(const MapEntry('hasAvailableChapters', 'true'));
      try {
        for (final c in _parseList(await _get(_buildUrl('/manga', params)))) {
          if (seen.add(c.pw)) out.add(c);
        }
      } catch (_) {
        // 单个作者查询失败不影响其它同名/合作作者
      }
    }
    return out;
  }

  @override
  List<RankBoard> get rankBoards => const [RankBoard.popular, RankBoard.rating, RankBoard.latest];

  @override
  Future<List<RankItem>> ranking(RankBoard board, int limit) async {
    final params = _listParams(limit, 0);
    params.add(switch (board) {
      RankBoard.rating => const MapEntry('order[rating]', 'desc'),
      RankBoard.latest => const MapEntry('order[latestUploadedChapter]', 'desc'),
      _ => const MapEntry('order[followedCount]', 'desc'),
    });
    params.add(const MapEntry('hasAvailableChapters', 'true'));
    params.add(const MapEntry('availableTranslatedLanguage[]', 'zh'));
    final list = _parseList(await _get(_buildUrl('/manga', params)));
    return [for (var i = 0; i < list.length; i++) RankItem(comic: list[i], sort: i + 1)];
  }

  FilterCatalog? _catalog;
  int _catalogAt = 0;

  @override
  Future<FilterCatalog> filterCatalog() async {
    final cached = _catalog;
    if (cached != null && DateTime.now().millisecondsSinceEpoch - _catalogAt < 3600000) {
      return cached;
    }
    final root = await _get(_buildUrl('/manga/tag', const []));
    final options = <FilterOption>[];
    for (final t in _arrOfObj(root['data'])) {
      final id = _str(t['id']);
      if (id.isEmpty) continue;
      final a = _obj(t['attributes']);
      final names = _obj(a['name']);
      var label = _str(names['zh']).trim();
      if (label.isEmpty) label = _str(names['zh-hk']).trim();
      if (label.isEmpty) label = _str(names['en']).trim();
      if (label.isEmpty) continue;
      final group = _str(a['group']);
      if (group != 'genre' && group != 'theme') continue;
      options.add(FilterOption(label: label, value: id));
    }
    final catalog = FilterCatalog(
      groups: [
        if (options.isNotEmpty) FilterGroup(key: 'theme', label: '标签', options: options),
        const FilterGroup(
          key: 'ordering',
          label: '排序',
          allowEmpty: false,
          options: [
            FilterOption(label: '人氣', value: 'popular'),
            FilterOption(label: '最新', value: 'latest'),
            FilterOption(label: '評分', value: 'rating'),
          ],
        ),
      ],
      defaults: const {'ordering': 'popular'},
    );
    _catalog = catalog;
    _catalogAt = DateTime.now().millisecondsSinceEpoch;
    return catalog;
  }

  @override
  Future<List<Comic>> browse(Map<String, String> filter, int offset, int limit) async {
    final params = _listParams(limit, offset);
    final tag = (filter['theme'] ?? '').trim();
    if (tag.isNotEmpty) params.add(MapEntry('includedTags[]', tag));
    final ordering = (filter['ordering'] ?? 'popular').trim();
    params.add(switch (ordering) {
      'latest' => const MapEntry('order[latestUploadedChapter]', 'desc'),
      'rating' => const MapEntry('order[rating]', 'desc'),
      _ => const MapEntry('order[followedCount]', 'desc'),
    });
    params.add(const MapEntry('hasAvailableChapters', 'true'));
    params.add(const MapEntry('availableTranslatedLanguage[]', 'zh'));
    return _parseList(await _get(_buildUrl('/manga', params)));
  }

  @override
  Future<ComicDetail?> detail(Comic comic) async {
    final d = ComicDetail(
      status: normalizeStatusText(comic.status),
      brief: comic.brief,
      tags: comic.tags,
    );
    return d.isEmpty ? null : d;
  }

  @override
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async {
    final zh = await _fetchFeed(comic.pw, 'zh');
    if (zh.isNotEmpty) {
      final note = zh.length <= 3
          ? '中文章节来自社区汉化，目前只有 ${zh.length} 话；后续更新取决于汉化进度。'
          : '';
      return ChapterList(items: zh, note: note, lang: 'zh');
    }
    final any = await _fetchFeed(comic.pw, null);
    if (any.isEmpty) {
      return const ChapterList(items: [], note: '这部作品暂时没有可读章节（可能只在外部站点连载）');
    }
    final lang = any.first.lang;
    return ChapterList(
      items: any,
      note: '该作品暂无中文章节，已回退到${langName(lang)}目录（共 ${any.length} 话）',
      lang: lang,
    );
  }

  Future<List<Chapter>> _fetchFeed(String mangaId, String? lang) async {
    final params = <MapEntry<String, String>>[
      const MapEntry('limit', '500'),
      const MapEntry('offset', '0'),
      const MapEntry('order[volume]', 'asc'),
      const MapEntry('order[chapter]', 'asc'),
      const MapEntry('includeExternalUrl', '0'),
      const MapEntry('includeEmptyPages', '0'),
      const MapEntry('includeFutureUpdates', '0'),
      const MapEntry('contentRating[]', 'safe'),
      const MapEntry('contentRating[]', 'suggestive'),
      const MapEntry('contentRating[]', 'erotica'),
    ];
    if (lang != null) params.add(MapEntry('translatedLanguage[]', lang));
    final root = await _get(_buildUrl('/manga/$mangaId/feed', params));
    final chapters = _arrOfObj(root['data']).map(_parseChapter).whereType<Chapter>().toList();
    final indexed = chapters.indexed.map((e) => (e.$2, e.$1)).toList();
    indexed.sort((x, y) {
      final vx = double.tryParse(x.$1.volume.isEmpty ? '999' : x.$1.volume) ?? 999.0;
      final vy = double.tryParse(y.$1.volume.isEmpty ? '999' : y.$1.volume) ?? 999.0;
      final c = vx.compareTo(vy);
      if (c != 0) return c;
      final nx = double.tryParse(x.$1.number) ?? 9999.0;
      final ny = double.tryParse(y.$1.number) ?? 9999.0;
      final c2 = nx.compareTo(ny);
      if (c2 != 0) return c2;
      return x.$2.compareTo(y.$2);
    });
    return indexed.map((e) => e.$1).toList();
  }

  Chapter? _parseChapter(Map<String, dynamic> o) {
    final cid = _str(o['id']);
    if (cid.isEmpty) return null;
    final aRaw = o['attributes'];
    if (aRaw is! Map) return null;
    final a = Map<String, dynamic>.from(aRaw);
    if (_str(a['externalUrl']).isNotEmpty) return null;
    final pagesRaw = a['pages'];
    final pages = pagesRaw is int ? pagesRaw : int.tryParse('$pagesRaw') ?? 0;
    if (pages <= 0) return null;

    final num = _str(a['chapter']);
    final vol = _str(a['volume']);
    final title = _str(a['title']);
    final lang = _str(a['translatedLanguage']);

    String name;
    if (num.isNotEmpty) {
      final buf = StringBuffer('第 $num 话');
      if (title.isNotEmpty && !title.toLowerCase().contains('chapter')) {
        buf.write(' · ${title.length > 16 ? title.substring(0, 16) : title}');
      }
      name = buf.toString();
    } else if (title.isNotEmpty) {
      name = title.length > 24 ? title.substring(0, 24) : title;
    } else {
      name = '未编号';
    }
    return Chapter(cid: cid, name: name, volume: vol, number: num, lang: lang, pages: pages);
  }

  final Map<String, _AtHome> _atHomeCache = {};

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async {
    final cached = _atHomeCache[chapter.cid];
    final fresh = cached != null && DateTime.now().millisecondsSinceEpoch - cached.at < 10 * 60 * 1000;
    final at = fresh ? cached : await _fetchAtHome(chapter.cid);
    return [
      for (var i = 0; i < at.files.length; i++)
        PageImage(index: i, url: '${at.baseUrl}/data/${at.hash}/${at.files[i]}'),
    ];
  }

  Future<_AtHome> _fetchAtHome(String chapterId) async {
    final root = await _get(_buildUrl('/at-home/server/$chapterId', const []));
    final base = _str(root['baseUrl']);
    final cRaw = root['chapter'];
    if (cRaw is! Map) throw const SourceException('at-home 返回缺少 chapter');
    final c = Map<String, dynamic>.from(cRaw);
    final hash = _str(c['hash']);
    final filesRaw = c['data'];
    final files = filesRaw is List
        ? filesRaw.whereType<String>().where((f) => f.isNotEmpty).toList()
        : <String>[];
    if (base.isEmpty || hash.isEmpty || files.isEmpty) {
      throw const SourceException('at-home 返回不完整（可能是章节被下架）');
    }
    final at = _AtHome(baseUrl: base, hash: hash, files: files, at: DateTime.now().millisecondsSinceEpoch);
    _atHomeCache[chapterId] = at;
    return at;
  }

  static const String ua = appUserAgent;
  static const String defaultApi = 'https://api.mangadex.org';
  static const String defaultUploads = 'https://uploads.mangadex.org';
  static const String defaultHomepage = 'https://mangadex.org';
}

class _AtHome {
  final String baseUrl;
  final String hash;
  final List<String> files;
  final int at;

  const _AtHome({required this.baseUrl, required this.hash, required this.files, required this.at});
}
