import '../../models.dart';
import '../comic_source.dart';
import 'site_html.dart';

/// 网页通道的数据模型。
class SiteCard {
  final String slug;
  final String title;
  final String cover;
  final String author;

  /// 与 [author]（` / ` 分隔）对应的作者标识，网页列表接口有提供时填充。
  final List<String> authorKeys;

  const SiteCard({
    required this.slug,
    required this.title,
    this.cover = '',
    this.author = '',
    this.authorKeys = const [],
  });
}

/// 排行页（`/rank`）的一条：卡片 + 名次 / 升降 / 热度 / 作者信息。
class SiteRankEntry {
  final SiteCard card;
  final int rank;
  final RankTrend trend;
  final int popular;
  final int authorCount;
  final List<String> authorKeys;

  const SiteRankEntry({
    required this.card,
    this.rank = 0,
    this.trend = RankTrend.flat,
    this.popular = 0,
    this.authorCount = 0,
    this.authorKeys = const [],
  });
}

class SiteChapter {
  final String id;
  final String name;
  final String group;

  const SiteChapter({required this.id, required this.name, this.group = '全部'});
}

class SiteDetailPage {
  final String title;
  final String cover;
  final String author;
  final String summary;
  final String dnt;
  final String ccz;

  /// 状态原文（如 `連載中` / `已完結`），由数据源层统一归一。
  final String status;

  /// 最後更新日期文本，如 `2026-11-25`。
  final String updatedAt;

  /// 題材标签（已去掉 `#` 前缀）。
  final List<String> tags;

  const SiteDetailPage({
    this.title = '',
    this.cover = '',
    this.author = '',
    this.summary = '',
    this.dnt = '',
    this.ccz = '',
    this.status = '',
    this.updatedAt = '',
    this.tags = const [],
  });
}

class SiteDetail {
  final String title;
  final String cover;
  final String author;
  final String summary;

  /// 状态原文（如 `連載中` / `已完結`）。
  final String status;

  /// 最後更新日期文本。
  final String updatedAt;

  /// 題材标签。
  final List<String> tags;
  final List<SiteChapter> chapters;

  /// decrypted（密文解出） / dom（页面回退）
  final String chapterSource;
  final String note;

  const SiteDetail({
    this.title = '',
    this.cover = '',
    this.author = '',
    this.summary = '',
    this.status = '',
    this.updatedAt = '',
    this.tags = const [],
    this.chapters = const [],
    this.chapterSource = 'dom',
    this.note = '',
  });
}

class SiteReader {
  final List<String> images;
  final String source;
  final String note;
  final String comicTitle;
  final String chapterTitle;

  const SiteReader({
    this.images = const [],
    this.source = 'dom',
    this.note = '',
    this.comicTitle = '',
    this.chapterTitle = '',
  });
}

class SiteSearchPage {
  final List<SiteCard> items;
  final String suffix;

  const SiteSearchPage({this.items = const [], this.suffix = ''});
}

String _clean(Object? v) => SiteHtml.cleanText(v == null ? '' : '$v');

String _str(Map o, String key) => _clean(o[key]);

({String text, List<String> keys}) _authorInfo(Object? el) {
  final names = <String>[];
  final keys = <String>[];
  if (el is List) {
    for (final item in el) {
      var raw = '';
      var key = '';
      if (item is Map) {
        raw = '${item['name'] ?? ''}';
        key = _clean(item['path_word'] ?? item['pathWord']);
      } else if (item is String) {
        raw = item;
      }
      final c = _clean(raw);
      if (c.isEmpty) continue;
      names.add(c);
      keys.add(key);
    }
  } else if (el is String) {
    final c = _clean(el);
    if (c.isNotEmpty) {
      names.add(c);
      keys.add('');
    }
  }
  return (text: names.join(' / '), keys: keys);
}

/// 搜索结果 JSON、章节/页图密文解出来的 JSON 的解析 —— 全部是纯函数。
class SiteParsing {
  /// 搜索接口返回：`{ code, results: { list: [ { path_word, name, cover, author } ], total } }`。
  /// 返回 null 表示结构不对（调用方据此判断「路由可能已作废」）。
  static List<SiteCard>? parseSearchItems(
    Map<String, dynamic> root,
    String origin,
  ) {
    final results = root['results'];
    if (results is! Map) return null;
    final list = results['list'];
    if (list is! List) return null;
    final base = '${origin.replaceFirst(RegExp(r'/+$'), '')}/';
    final out = <SiteCard>[];
    for (final el in list) {
      if (el is! Map) continue;
      final slug = _clean(
        _firstNonEmpty([el['path_word'], el['pathWord'], el['pw']]),
      );
      final title = _clean(_firstNonEmpty([el['name'], el['title']]));
      if (slug.isEmpty || title.isEmpty) continue;
      final coverRaw = _firstNonEmpty([
        el['cover'],
        el['cover_url'],
        el['image'],
      ]);
      final author = _authorInfo(el['author']);
      out.add(
        SiteCard(
          slug: slug,
          title: title,
          cover: SiteHtml.resolveUrl(_clean(coverRaw), base),
          author: author.text,
          authorKeys: author.keys,
        ),
      );
    }
    return out;
  }

  /// 组名归一：空 / 默認 / 默认 / default / 等于组或作品 path_word → 「全部」。
  static String normalizeGroupName(
    String name,
    String groupPathWord,
    String comicSlug,
  ) {
    final n = _clean(name);
    final gp = _clean(groupPathWord);
    final slug = _clean(comicSlug);
    final defaultish =
        n.isEmpty ||
        n == '默認' ||
        n == '默认' ||
        n.toLowerCase() == 'default' ||
        (gp.isNotEmpty && n == gp) ||
        (slug.isNotEmpty && n == slug);
    return defaultish ? '全部' : n;
  }

  /// 章节密文解出的 JSON：
  /// `{ build: { path_word, type: [{id,name}] }, groups: [ { name, path_word, chapters: [{id,name,type}] } ] }`
  /// groups 可能是数组，也可能是对象（按 key 存）。
  static List<SiteChapter> parseChapterPayload(dynamic payload, String slug) {
    if (payload is! Map) throw const SourceException('章节目录数据格式异常（不是对象）');
    final root = Map<String, dynamic>.from(payload);
    final build = root['build'] is Map
        ? Map<String, dynamic>.from(root['build'] as Map)
        : null;
    final pathWord = _clean(build?['path_word'] ?? build?['pathWord'])
        .ifEmpty(() => _clean(slug));
    final typeLabels = <String, String>{'1': '话', '2': '卷', '3': '番外篇'};
    final typeRaw = build?['type'];
    if (typeRaw is List) {
      for (final item in typeRaw) {
        if (item is! Map) continue;
        final id = '${item['id'] ?? ''}';
        final name = _str(item, 'name');
        if (id.isNotEmpty && name.isNotEmpty) typeLabels[id] = name;
      }
    }
    final rawGroups = <dynamic>[];
    final g = root['groups'];
    if (g is List) {
      rawGroups.addAll(g);
    } else if (g is Map) {
      rawGroups.addAll(g.values);
    }
    final out = <SiteChapter>[];
    final seen = <String>{};
    for (final gi in rawGroups) {
      if (gi is! Map) continue;
      final groupPw = _firstNonEmpty([gi['path_word'], gi['pathWord']]);
      final groupName = normalizeGroupName(
        '${gi['name'] ?? ''}',
        groupPw,
        pathWord,
      );
      final list = gi['chapters'];
      if (list is! List) continue;
      for (final c in list) {
        if (c is! Map) continue;
        final id = _clean(c['id']);
        if (id.isEmpty || !seen.add(id)) continue;
        var name = _str(c, 'name');
        if (name.isEmpty) {
          name = typeLabels[_clean(c['type'])] ?? '章节';
        }
        out.add(SiteChapter(id: id, name: name, group: groupName));
      }
    }
    if (out.isEmpty) throw const SourceException('章节目录为空');
    return out;
  }

  /// 页图密文解出来是一个数组：元素可能是 URL 字符串，也可能是 `{ url }`。
  static List<String> parseReaderImages(dynamic decoded, String pageUrl) {
    if (decoded is! List) return const [];
    final out = <String>{};
    for (final item in decoded) {
      String raw = '';
      if (item is String) {
        raw = _clean(item);
      } else if (item is Map) {
        raw = _clean(item['url'] ?? '');
      }
      if (raw.isEmpty) continue;
      final abs = SiteHtml.resolveUrl(raw, pageUrl);
      if (abs.startsWith('http://') || abs.startsWith('https://')) out.add(abs);
    }
    return out.toList();
  }
}

String _firstNonEmpty(List<Object?> values) {
  for (final v in values) {
    if (v == null) continue;
    final s = '$v';
    if (s.trim().isNotEmpty) return s;
  }
  return '';
}

extension _StringExt on String {
  String ifEmpty(String Function() fallback) => isEmpty ? fallback() : this;
}
