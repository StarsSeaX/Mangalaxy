import 'dart:async';
import 'dart:convert';

import '../../models.dart';
import '../comic_source.dart';
import '../http.dart';
import 'site_cipher.dart';
import 'site_html.dart';
import 'site_parsing.dart';

/// 拷贝漫画「网页站」客户端（纯 HTTP）。
///
/// 链路：
///   搜索页 `/search` → 读 JS 里的 `countApi` 后缀 → `/api/kb/web/searchc{suffix}/comics`
///   发现页 `/comics` → DOM 卡片 / 页面内嵌列表；翻页用页面自己的「下一页」链接
///   排行页 `/rank` → DOM `.ranking-all-box`
///   详情页 `/comic/{slug}` → 取 `#dnt.value`、`window.ccz`
///     → GET `/comicdetail/{slug}/chapters`（带 `dnts` 头）
///     → `{ results: 密文 }` → AES-128-CBC(ccz, iv=前16字符) → 章节 JSON
///   阅读页 `/comic/{slug}/chapter/{id}` → 取 `contentKey`、`cct`
///     → AES-128-CBC(cct, iv=前16字符) → 页图 URL；失败/为空则回退 DOM img
class CopymangaSiteClient {
  CopymangaSiteClient(
    String origin, {
    String? referer,
    this.timeout = const Duration(seconds: 10),
  }) : base = origin.trim().replaceFirst(RegExp(r'/+$'), ''),
       referer = (referer == null || referer.trim().isEmpty)
           ? '${origin.trim().replaceFirst(RegExp(r'/+$'), '')}/'
           : referer;

  final String base;
  final String referer;
  final Duration timeout;

  String searchSuffix = '';
  bool discoverInitialized = false;
  String? nextDiscoverUrl;

  static const String _htmlAccept =
      'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8';

  // ---------------- 底层请求 ----------------

  Future<HttpResult> _get(
    String url, [
    Map<String, String> headers = const {},
  ]) async {
    final h = <String, String>{
      'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.6',
      ...headers,
    };
    HttpResult r;
    try {
      r = await httpGet(url, headers: h, timeout: timeout);
    } on TimeoutException {
      throw const SourceException('请求超时');
    } catch (e) {
      throw SourceException(describeError(e));
    }
    if (r.status != 200) {
      throw SourceException(
        'HTTP ${r.status}（${r.url.isEmpty ? url : r.url}）',
        code: r.status,
      );
    }
    return r;
  }

  // ---------------- 首页 / 发现 / 排行 ----------------

  Future<String> home() async {
    final r = await _get('$base/', {
      'Accept': _htmlAccept,
      'Referer': '$base/',
      'Cache-Control': 'no-cache',
    });
    return r.body;
  }

  /// 发现页。翻页靠页面上的「下一页」链接：先记住这一页的 nextHref，下次按顺序请求它。
  Future<List<SiteCard>> discover(int offset, int limit) async {
    String url;
    if (offset <= 0) {
      url = '$base/comics';
    } else if (!discoverInitialized) {
      url = '$base/comics';
    } else {
      final next = nextDiscoverUrl;
      if (next == null || next.isEmpty) return const [];
      url = next;
    }
    final r = await _get(url, {
      'Accept': _htmlAccept,
      'Cache-Control': 'no-cache',
    });
    final pageUrl = r.url.isEmpty ? url : r.url;
    var cards = SiteHtml.parseDiscoverCards(r.body, pageUrl);
    var next = SiteHtml.parseNextPageUrl(r.body, pageUrl);
    discoverInitialized = true;
    nextDiscoverUrl = next.isEmpty ? null : next;
    if (cards.isEmpty && offset <= 0) {
      final homeHtml = await home();
      cards = SiteHtml.parseDiscoverCards(homeHtml, '$base/');
    }
    return cards;
  }

  /// 排行页：`/rank?type=male|female&table=day|week|month|total`。
  Future<List<SiteRankEntry>> ranking({
    String type = 'male',
    String table = 'day',
  }) async {
    final url = '$base/rank?type=${enc(type)}&table=${enc(table)}';
    final r = await _get(url, {
      'Accept': _htmlAccept,
      'Cache-Control': 'no-cache',
    });
    final pageUrl = r.url.isEmpty ? url : r.url;
    return SiteHtml.parseRankEntries(r.body, pageUrl);
  }

  /// 筛选菜单：解析 `/comics` 页里的题材 / 地区 / 状态 / 排序四组标签。
  Future<FilterCatalog> filterCatalog() async {
    final url = '$base/comics';
    final r = await _get(url, {
      'Accept': _htmlAccept,
      'Cache-Control': 'no-cache',
    });
    return SiteHtml.parseFilterCatalog(r.body);
  }

  /// 按筛选条件浏览：`/comics?theme=...&region=...&status=...&ordering=...&offset=...&limit=...`。
  Future<List<SiteCard>> browse(
    Map<String, String> filter,
    int offset,
    int limit,
  ) async {
    final query = <String>[];
    for (final key in const ['theme', 'region', 'status']) {
      final v = (filter[key] ?? '').trim();
      if (v.isNotEmpty) query.add('$key=${enc(v)}');
    }
    final ordering = (filter['ordering'] ?? '').trim();
    query.add(
      'ordering=${enc(ordering.isEmpty ? '-datetime_updated' : ordering)}',
    );
    query.add('offset=${offset < 0 ? 0 : offset}');
    query.add('limit=${limit.clamp(1, 50)}');
    final url = '$base/comics?${query.join('&')}';
    final r = await _get(url, {
      'Accept': _htmlAccept,
      'Cache-Control': 'no-cache',
    });
    final pageUrl = r.url.isEmpty ? url : r.url;
    return SiteHtml.parseDiscoverCards(r.body, pageUrl);
  }

  // ---------------- 搜索 ----------------

  Future<String> _discoverSuffix(String query) async {
    final url = '$base/search?q=${enc(query)}&q_type=';
    final r = await _get(url, {
      'Accept': _htmlAccept,
      'Cache-Control': 'no-cache',
    });
    final suffix = SiteHtml.parseSearchSuffix(r.body);
    if (suffix.isEmpty) {
      throw const SourceException('搜索页里没有 countApi 声明（站点可能改版了）');
    }
    return suffix;
  }

  /// 返回 null 表示「路由失效或响应格式不对」；空列表是合法结果。
  /// [qType] 为空按作品名搜索，`author` 按作者名搜索（与站内搜索页 q_type 参数一致）。
  Future<SiteSearchPage?> _searchApi(
    String suffix,
    String query,
    int offset,
    int limit, {
    String qType = '',
  }) async {
    final path =
        '/api/kb/web/searchc$suffix/comics'
        '?offset=$offset&platform=2&limit=$limit&q=${enc(query)}&q_type=${enc(qType)}';
    HttpResult r;
    try {
      r = await httpGet(
        '$base$path',
        headers: {
          'Accept': 'application/json',
          'platform': '2',
          'Referer': referer,
          'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.6',
        },
        timeout: timeout,
      );
    } catch (e) {
      throw SourceException(describeError(e));
    }
    if (r.status == 401 ||
        r.status == 403 ||
        r.status == 429 ||
        r.status >= 500) {
      throw SourceException('搜索请求失败（HTTP ${r.status}）', code: r.status);
    }
    if (r.status != 200) return null;
    dynamic decoded;
    try {
      decoded = jsonDecode(r.body);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final root = Map<String, dynamic>.from(decoded);
    final code = int.tryParse('${root['code'] ?? 200}') ?? 200;
    if (code == 401 || code == 403 || code == 429 || code >= 500) {
      throw SourceException('搜索请求失败（code $code）', code: code);
    }
    if (code != 200) return null;
    final items = SiteParsing.parseSearchItems(root, base);
    if (items == null) return null;
    return SiteSearchPage(items: items, suffix: suffix);
  }

  Future<SiteSearchPage> search(
    String query, {
    int offset = 0,
    int limit = 20,
    String qType = '',
  }) async {
    final q = SiteHtml.cleanText(query);
    if (q.isEmpty) return SiteSearchPage(items: const [], suffix: searchSuffix);
    var suffix = searchSuffix;
    if (suffix.isNotEmpty) {
      final first = await _searchApi(suffix, q, offset, limit, qType: qType);
      if (first != null && first.items.isNotEmpty) return first;
      final fresh = await _discoverSuffix(q);
      if (fresh == suffix) {
        if (first != null) return first; // 站点仍发布这个后缀 → 真没搜到
        throw const SourceException('搜索接口不可用（返回格式不符合预期）');
      }
      suffix = fresh;
    } else {
      suffix = await _discoverSuffix(q);
    }
    final result = await _searchApi(suffix, q, offset, limit, qType: qType);
    if (result == null) throw const SourceException('搜索接口不可用（返回格式不符合预期）');
    searchSuffix = suffix;
    return result;
  }

  /// 作者主页的作品列表（精确作者索引），`/author/{key}/comics?offset=&limit=`。
  Future<List<SiteCard>> authorComics(
    String authorKey,
    int offset,
    int limit,
  ) async {
    final key = SiteHtml.cleanText(authorKey);
    if (key.isEmpty) return const [];
    final off = offset < 0 ? 0 : offset;
    final lim = limit.clamp(1, 50);
    final url = '$base/author/${enc(key)}/comics?offset=$off&limit=$lim';
    final r = await _get(url, {
      'Accept': _htmlAccept,
      'Cache-Control': 'no-cache',
    });
    final pageUrl = r.url.isEmpty ? url : r.url;
    return SiteHtml.parseAuthorCards(r.body, pageUrl);
  }

  // ---------------- 详情 + 章节 ----------------

  Future<_DetailAttempt> _parseDetailHtml(
    String html,
    String pageUrl,
    String slug,
  ) async {
    final page = SiteHtml.parseDetailPage(html, pageUrl, slug);
    final safeSlug = enc(slug);
    var chapters = <SiteChapter>[];
    var source = 'dom';
    var note = '';
    var cipherEmpty = false;
    if (page.dnt.isNotEmpty && page.ccz.isNotEmpty) {
      try {
        final cr = await _get('$base/comicdetail/$safeSlug/chapters', {
          'Accept': 'application/json, text/plain, */*',
          'dnts': page.dnt,
          'Referer': '$base/comic/$safeSlug',
        });
        final env = jsonDecode(cr.body);
        if (env is! Map) throw const SourceException('章节接口返回的不是 JSON');
        final cipher = '${env['results'] ?? ''}'.trim();
        if (cipher.length <= 16) throw const SourceException('章节接口没有返回密文');
        final decoded = SiteCipher.decryptJson(page.ccz, cipher);
        try {
          chapters = SiteParsing.parseChapterPayload(decoded, slug);
        } on SourceException catch (e) {
          if (e.message == '章节目录为空') cipherEmpty = true;
          rethrow;
        }
        source = 'decrypted';
      } catch (e) {
        note = e is SourceException ? e.message : describeError(e);
      }
    } else {
      note = '详情页缺少 dnt / ccz';
    }

    // 密文失败或缺失时回退 DOM 里的章节链接；密文明确返回空章节时不再回退
    if (chapters.isEmpty && !cipherEmpty) {
      final links = SiteHtml.parseChapterLinks(html, pageUrl);
      if (links.isNotEmpty) {
        chapters = [
          for (final (label, href) in links)
            SiteChapter(
              id: SiteHtml.chapterIdFromHref(href),
              name: label,
              group: '全部',
            ),
        ];
        source = 'dom';
      }
    }
    return _DetailAttempt(
      page: page,
      chapters: chapters,
      source: source,
      note: note,
    );
  }

  Future<SiteDetail> detail(String slug) async {
    final cleanSlug = SiteHtml.cleanText(slug);
    final safeSlug = enc(cleanSlug);
    final url = '$base/comic/$safeSlug';
    final r = await _get(url, {'Accept': _htmlAccept});
    final pageUrl = r.url.isEmpty ? url : r.url;
    final result = await _parseDetailHtml(r.body, pageUrl, cleanSlug);
    if (result.chapters.isEmpty) {
      if (result.note == '章节目录为空') {
        throw const SourceException(
          '站点返回了空的章节目录（网页版对当前网络/大陆 IP 限流，与解析无关）——请改用「拷贝漫画」v3 源或稍后再试',
        );
      }
      throw SourceException(
        '详情页章节解析失败（密文：${result.note.isEmpty ? '无' : result.note}；DOM 也没有章节链接）',
      );
    }
    return SiteDetail(
      title: result.page.title,
      cover: result.page.cover,
      author: result.page.author,
      summary: result.page.summary,
      status: result.page.status,
      updatedAt: result.page.updatedAt,
      tags: result.page.tags,
      chapters: result.chapters,
      chapterSource: result.source,
      note: result.note,
    );
  }

  // ---------------- 阅读页 ----------------

  _ReaderAttempt _parseReaderHtml(String html, String pageUrl) {
    var images = <String>[];
    var source = 'dom';
    var note = '';
    final contentKey = SiteHtml.extractAssignedString(html, 'contentKey');
    final cct = SiteHtml.extractAssignedString(html, 'cct');
    if (contentKey.isNotEmpty && cct.isNotEmpty) {
      try {
        final decoded = SiteCipher.decryptJson(cct, contentKey);
        final list = SiteParsing.parseReaderImages(decoded, pageUrl);
        if (list.isNotEmpty) {
          images = list;
          source = 'decrypted';
        }
      } catch (e) {
        note = e is SourceException ? e.message : '$e';
      }
    }
    if (images.isEmpty) {
      images = SiteHtml.parseReaderDomImages(html, pageUrl);
      source = 'dom';
    }
    return _ReaderAttempt(
      images: images,
      source: source,
      note: note,
      header: SiteHtml.parseHeaderText(html),
    );
  }

  Future<SiteReader> reader(String chapterPath) async {
    var relative = chapterPath;
    if (chapterPath.startsWith('http://') ||
        chapterPath.startsWith('https://')) {
      relative = Uri.parse(chapterPath).path;
    }
    final url = '$base${relative.startsWith('/') ? relative : '/$relative'}';
    // 阅读页自然来源是详情页（/comic/{slug}/chapter/{id} → /comic/{slug}）
    var detailPath = relative.replaceFirst(RegExp(r'/chapter/.*$'), '');
    if (!detailPath.startsWith('/')) detailPath = '/$detailPath';
    final detailReferer = '$base$detailPath';
    final r = await _get(url, {
      'Accept': _htmlAccept,
      'Referer': detailReferer,
    });
    final pageUrl = r.url.isEmpty ? url : r.url;
    final attempt = _parseReaderHtml(r.body, pageUrl);
    if (attempt.images.isEmpty) {
      final detail = attempt.note.isNotEmpty ? '（${attempt.note}）' : '';
      throw SourceException(
        '阅读页没有返回页图$detail：网页版对当前网络/大陆 IP 限流（contentKey 与 DOM 均为空）——请改用「拷贝漫画」v3 源或稍后再试',
      );
    }
    final parts = attempt.header
        .split('/')
        .map(SiteHtml.cleanText)
        .where((s) => s.isNotEmpty)
        .toList();
    return SiteReader(
      images: attempt.images,
      source: attempt.source,
      note: attempt.note,
      comicTitle: parts.isNotEmpty ? parts.first : '',
      chapterTitle: parts.length > 1 ? parts.sublist(1).join(' / ') : '',
    );
  }

  static String enc(String value) => Uri.encodeComponent(value);
}

class _DetailAttempt {
  final SiteDetailPage page;
  final List<SiteChapter> chapters;
  final String source;
  final String note;

  const _DetailAttempt({
    required this.page,
    required this.chapters,
    required this.source,
    required this.note,
  });
}

class _ReaderAttempt {
  final List<String> images;
  final String source;
  final String note;
  final String header;

  const _ReaderAttempt({
    required this.images,
    required this.source,
    required this.note,
    required this.header,
  });
}
