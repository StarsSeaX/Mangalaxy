import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../../models.dart';
import 'site_parsing.dart';

/// 网页站 HTML / 页面脚本的提取。
///
/// 两套手段刻意分开：
///  - 页面变量与隐藏域（`countApi`、`#dnt`、`ccz`、`contentKey`、`cct`）用正则 / 字面量扫描，
///    因为它们写在 `<script>` 里，DOM 查询取不到；
///  - 列表、卡片、章节链接、页图用 DOM 选择器（package:html）。
class SiteHtml {
  static final RegExp _ws = RegExp(r'\s+');

  /// 页面脚本里的 countApi 声明：`const countApi = "/api/kb/web/searchc{b}/comics"`。
  static final RegExp _searchSuffixRe = RegExp(
    r'''\b(?:const|let|var)\s+countApi\s*=\s*(['"])/api/kb/web/searchc([A-Za-z0-9_-]+)/comics\1''',
  );

  static const List<String> _startReadingLabels = ['開始閱讀', '开始阅读'];

  static const List<String> _challengeMarkers = [
    'just a moment',
    '__cf_chl',
    'cf-challenge',
    'challenge-platform',
    'checking your browser',
    'cf-browser-verification',
    'enable javascript and cookies to continue',
  ];

  static String cleanText(Object? value) =>
      (value?.toString() ?? '').replaceAll(_ws, ' ').trim();

  // ---------------- 页面脚本 / 隐藏域 ----------------

  static String parseSearchSuffix(String html) {
    final m = _searchSuffixRe.firstMatch(html);
    return m?.group(2) ?? '';
  }

  /// 站点首页指纹：防 DNS 劫持 / 运营商假站 / 空壳 200。三条必须同时出现。
  static bool looksLikeSiteHome(String html) {
    final s = html.toLowerCase();
    return s.contains('content-box') &&
        s.contains('swiperlist') &&
        s.contains('comicrank');
  }

  /// 响应是不是 Cloudflare 一类的浏览器挑战页。
  static bool looksLikeChallenge(String body) {
    if (body.length > 20000) return false;
    final s = body.toLowerCase();
    return _challengeMarkers.any(s.contains);
  }

  /// 提取页面脚本里的字符串变量（`var/let/const NAME = "..."` 或 `window.NAME = "..."`）。
  static String extractAssignedString(String html, String variableName) {
    final source = html
        .replaceAll(RegExp(r'<script\b[^>]*>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</script>', caseSensitive: false), '\n;');
    final name = RegExp.escape(variableName);
    final patterns = [
      RegExp(
        '(?:^|[;\\s])(?:var|let|const)\\s+$name\\s*=\\s*',
        caseSensitive: false,
        multiLine: true,
      ),
      RegExp(
        '(?:^|[;\\s])window\\.$name\\s*=\\s*',
        caseSensitive: false,
        multiLine: true,
      ),
    ];
    for (final p in patterns) {
      final m = p.firstMatch(source);
      if (m == null) continue;
      final literal = _parseJsStringLiteral(source, m.end);
      if (literal == null) continue;
      final value = cleanText(literal);
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  static String? _parseJsStringLiteral(String source, int start) {
    var i = start;
    while (i < source.length && _isJsSpace(source.codeUnitAt(i))) {
      i++;
    }
    if (i >= source.length) return null;
    final quote = source[i];
    if (quote != "'" && quote != '"' && quote != '`') return null;
    i++;
    final out = StringBuffer();
    while (i < source.length) {
      final ch = source[i];
      i++;
      if (ch == quote) return out.toString();
      if (ch != r'\') {
        out.write(ch);
        continue;
      }
      if (i >= source.length) return null;
      final esc = source[i];
      i++;
      switch (esc) {
        case 'b':
          out.write('\b');
        case 'f':
          out.write('\f');
        case 'n':
          out.write('\n');
        case 'r':
          out.write('\r');
        case 't':
          out.write('\t');
        case 'u':
          if (i + 4 > source.length) return null;
          final hex = source.substring(i, i + 4);
          final code = int.tryParse(hex, radix: 16);
          if (code == null) return null;
          out.writeCharCode(code);
          i += 4;
        default:
          out.write(esc);
      }
    }
    return null;
  }

  static bool _isJsSpace(int c) =>
      c == 0x20 ||
      c == 0x09 ||
      c == 0x0A ||
      c == 0x0D ||
      c == 0x0B ||
      c == 0x0C;

  /// 简单属性表解析，键小写；用于隐藏域取值。
  static Map<String, String> parseAttributes(String tagText) {
    final out = <String, String>{};
    final re = RegExp(
      r'''([^\s=<>/]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))''',
    );
    for (final m in re.allMatches(tagText)) {
      final key = m.group(1)!.toLowerCase();
      if (out.containsKey(key)) continue;
      final raw = (m.group(2) ?? '').ifEmpty(
        () => (m.group(3) ?? '').ifEmpty(() => m.group(4) ?? ''),
      );
      out[key] = _unescapeEntities(raw);
    }
    return out;
  }

  static String _unescapeEntities(String s) {
    if (!s.contains('&')) return s;
    return s.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'), (m) {
      final e = m.group(1)!;
      switch (e) {
        case 'amp':
          return '&';
        case 'lt':
          return '<';
        case 'gt':
          return '>';
        case 'quot':
          return '"';
        case 'apos':
          return "'";
        case 'nbsp':
          return ' ';
      }
      if (e.startsWith('#x') || e.startsWith('#X')) {
        final code = int.tryParse(e.substring(2), radix: 16);
        if (code != null) return String.fromCharCode(code);
      } else if (e.startsWith('#')) {
        final code = int.tryParse(e.substring(1));
        if (code != null) return String.fromCharCode(code);
      }
      return m.group(0)!;
    });
  }

  /// 对应 `document.querySelector('#id').value`，如 `#dnt`。
  static String extractElementValue(String html, String id) {
    final tagRe = RegExp(r'<([a-zA-Z][\w:-]*)\b[^>]*>');
    for (final m in tagRe.allMatches(html)) {
      final attrs = parseAttributes(m.group(0)!);
      if (attrs['id']?.trim() == id) return (attrs['value'] ?? '').trim();
    }
    return '';
  }

  // ---------------- URL 工具 ----------------

  /// 把相对地址解析成绝对地址（`//`、`/`、相对路径、已是绝对地址四种）。
  static String resolveUrl(String raw, String base) {
    final r = raw.trim();
    if (r.isEmpty) return '';
    if (r.toLowerCase().startsWith('http://') ||
        r.toLowerCase().startsWith('https://')) {
      return r;
    }
    final b = Uri.tryParse(base.trim());
    if (b == null || b.host.isEmpty) return '';
    try {
      return b.resolve(r).toString();
    } catch (_) {
      return '';
    }
  }

  static String _pathOf(String href) {
    final uri = Uri.tryParse(href.trim());
    if (uri == null) return '';
    return uri.path;
  }

  static String slugFromHref(String href) {
    final path = _pathOf(href);
    const marker = '/comic/';
    final idx = path.indexOf(marker);
    if (idx < 0) return '';
    final rest = path
        .substring(idx + marker.length)
        .replaceAll(RegExp(r'^/+|/+$'), '');
    return rest.split('/').first;
  }

  static String chapterIdFromHref(String href) {
    final path = _pathOf(href);
    const marker = '/chapter/';
    final idx = path.indexOf(marker);
    if (idx < 0) return '';
    final rest = path
        .substring(idx + marker.length)
        .replaceAll(RegExp(r'^/+|/+$'), '');
    return rest.split('/').first;
  }

  // ---------------- DOM 辅助 ----------------

  static dom.Document? _parse(String html) {
    try {
      return html_parser.parse(html);
    } catch (_) {
      return null;
    }
  }

  static dom.Element? _qs(dynamic root, String selector) {
    if (root == null) return null;
    try {
      final hit = root.querySelector(selector);
      return hit is dom.Element ? hit : null;
    } catch (_) {
      return null;
    }
  }

  static List<dom.Element> _qsa(dynamic root, String selector) {
    if (root == null) return const [];
    try {
      final hits = root.querySelectorAll(selector);
      return (hits as Iterable).whereType<dom.Element>().toList();
    } catch (_) {
      return const [];
    }
  }

  static bool _hasClass(dom.Element el, String cls) {
    final raw = el.attributes['class'];
    if (raw == null || raw.isEmpty) return false;
    return raw.split(_ws).contains(cls);
  }

  static dom.Element? _closestByClass(dom.Element start, String cls) {
    dom.Element? cur = start;
    var guard = 0;
    while (cur != null && guard < 12) {
      if (_hasClass(cur, cls)) return cur;
      final p = cur.parent;
      cur = p is dom.Element ? p : null;
      guard++;
    }
    return null;
  }

  static dom.Element? _closestByClasses(
    dom.Element start,
    List<String> classes,
  ) {
    for (final c in classes) {
      final hit = _closestByClass(start, c);
      if (hit != null) return hit;
    }
    return null;
  }

  static Iterable<dom.Element> _anchorsWith(dynamic root, String fragment) {
    return _qsa(
      root,
      'a',
    ).where((a) => (a.attributes['href'] ?? '').contains(fragment));
  }

  static String _imgSrc(dom.Element? img, String baseUrl) {
    if (img == null) return '';
    var raw = '';
    for (final k in const ['data-src', 'data-original', 'data', 'src']) {
      final v = cleanText(img.attributes[k] ?? '');
      if (v.isNotEmpty) {
        raw = v;
        break;
      }
    }
    if (raw.isEmpty || raw == '#') return '';
    return resolveUrl(raw, baseUrl);
  }

  // ---------------- DOM：卡片 / 列表 ----------------

  static const List<String> _discoverContainerClasses = [
    'exemptComic-box',
    'correlationList',
    'col-auto',
    'carousel-item',
  ];

  /// 发现页（`/comics`）的卡片：优先读 `.exemptComic-box[list]` 内嵌列表（就是当前筛选与分页的准确结果），
  /// 没有内嵌列表时再退回 DOM 选择器。
  static List<SiteCard> parseDiscoverCards(String html, String baseUrl) {
    final embedded = parseEmbeddedComicList(html, baseUrl);
    if (embedded.isNotEmpty) return embedded;
    final out = <String, SiteCard>{};
    final doc = _parse(html);
    if (doc == null) return out.values.toList();
    for (final card in _collectComicCards(doc, baseUrl)) {
      out.putIfAbsent(card.slug, () => card);
    }
    return out.values.toList();
  }

  /// 解析 `.exemptComic-box[list]` 内嵌列表（新模板 `/comics` 的 50 条/页，Python 风格单引号数组）。
  static List<SiteCard> parseEmbeddedComicList(String html, String baseUrl) {
    final doc = _parse(html);
    if (doc == null) return const [];
    String raw = '';
    for (final el in _qsa(doc, '[list]').followedBy(
      _qsa(doc, 'div').where((e) => e.attributes.containsKey('list')),
    )) {
      final v = (el.attributes['list'] ?? '').trim();
      if (v.isNotEmpty) {
        raw = v;
        break;
      }
    }
    if (!raw.startsWith('[') || !raw.contains('path_word')) return const [];
    final out = <SiteCard>[];
    final seen = <String>{};
    for (final m in _embeddedItemRe.allMatches(raw)) {
      final slug = m.group(1)!.trim();
      final title = cleanText(_unescapeEmbedded(m.group(2)!));
      if (slug.isEmpty || title.isEmpty || !seen.add(slug)) continue;
      final cover = resolveUrl(_unescapeEmbedded(m.group(3)!).trim(), baseUrl);
      final author = cleanText(_unescapeEmbedded(m.group(4) ?? ''));
      out.add(SiteCard(slug: slug, title: title, cover: cover, author: author));
    }
    return out;
  }

  static String _unescapeEmbedded(String raw) =>
      raw.replaceAll(r"\'", "'").replaceAll('\\\\', '\\');

  static final RegExp _embeddedItemRe = RegExp(
    r"""'path_word'\s*:\s*'((?:\\.|[^'\\])*)'\s*,\s*'name'\s*:\s*'((?:\\.|[^'\\])*)'\s*,\s*'cover'\s*:\s*'((?:\\.|[^'\\])*)'(?:\s*,\s*'status'\s*:\s*-?\d+)?(?:\s*,\s*'author'\s*:\s*\[\s*\{\s*'name'\s*:\s*'((?:\\.|[^'\\])*)')?""",
  );

  static List<SiteCard> _collectComicCards(dynamic doc, String baseUrl) {
    final out = <String, SiteCard>{};
    for (final cls in _discoverContainerClasses) {
      for (final box in _qsa(doc, '.$cls')) {
        for (final anchor in _anchorsWith(box, '/comic/')) {
          final href = resolveUrl(anchor.attributes['href'] ?? '', baseUrl);
          final slug = slugFromHref(href);
          if (slug.isEmpty) continue;
          final card = _cardOf(anchor, baseUrl, slug);
          if (card.title.isNotEmpty) out.putIfAbsent(href, () => card);
        }
      }
    }
    return out.values.toList();
  }

  static SiteCard _cardOf(dom.Element anchor, String baseUrl, String slug) {
    final container =
        _closestByClasses(anchor, const [
          'exemptComic_Item',
          'dailyRecommendation-box',
          'col-auto',
          'topThree',
          'carousel-item',
        ]) ??
        (anchor.parent is dom.Element ? anchor.parent as dom.Element : anchor);

    String title = '';
    final titleEl = _qs(container, '[title]');
    if (titleEl != null) title = cleanText(titleEl.attributes['title']);
    for (final cls in const [
      'edit-txt',
      'twoLines',
      'dailyRecommendation-txt',
      'threeLines',
    ]) {
      if (title.isNotEmpty) break;
      title = cleanText(_qs(container, '.$cls')?.text);
    }
    if (title.isEmpty) title = cleanText(anchor.text);

    final cover = _imgSrc(_qs(container, 'img'), baseUrl);

    final authors = <String>[];
    for (final a in _anchorsWith(container, '/author/')) {
      final t = cleanText(a.text);
      if (t.isNotEmpty && !authors.contains(t)) authors.add(t);
    }
    var author = authors.join(' / ');
    if (author.isEmpty) {
      var textAuthor = cleanText(
        _qs(container, '.exemptComicItem-txt-span')?.text,
      );
      for (final prefix in const ['作者：', '作者:']) {
        if (textAuthor.startsWith(prefix)) {
          textAuthor = textAuthor.substring(prefix.length);
        }
      }
      author = textAuthor.trim();
    }
    return SiteCard(slug: slug, title: title, cover: cover, author: author);
  }

  /// 作者主页（`/author/{key}/comics?offset=&limit=`）的作品卡片。
  /// 这是站内精确作者索引，避免 `/search?q_type=author` 把名字相近的其他作者也带进来。
  static List<SiteCard> parseAuthorCards(String html, String baseUrl) {
    final doc = _parse(html);
    if (doc == null) return const [];
    final out = <SiteCard>[];
    final seen = <String>{};
    for (final card in _qsa(doc, '.correlationItem')) {
      final anchors = _anchorsWith(card, '/comic/');
      if (anchors.isEmpty) continue;
      final href = resolveUrl(anchors.first.attributes['href'] ?? '', baseUrl);
      final slug = slugFromHref(href);
      final titleEl = _qs(card, '.twoLines');
      var title = cleanText(titleEl?.attributes['title']);
      if (title.isEmpty) title = cleanText(titleEl?.text);
      if (title.isEmpty) title = cleanText(_qs(card, 'img')?.attributes['alt']);
      if (slug.isEmpty || title.isEmpty || !seen.add(slug)) continue;
      final cover = _imgSrc(_qs(card, 'img'), baseUrl);
      final names = <String>[];
      final authorBox = _qs(card, '.correlationItem-txt-span');
      if (authorBox != null) {
        for (final a in _qsa(authorBox, 'a')) {
          final name = cleanText(a.text);
          if (name.isNotEmpty && !names.contains(name)) names.add(name);
        }
      }
      out.add(
        SiteCard(
          slug: slug,
          title: title,
          cover: cover,
          author: names.join(' / '),
        ),
      );
    }
    return out;
  }

  /// 排行页（`/rank`）的卡片：`.ranking-all-box`。
  static List<SiteCard> parseRankCards(String html, String baseUrl) =>
      parseRankEntries(html, baseUrl).map((e) => e.card).toList();

  /// 排行页（`/rank?type=male|female&table=day|week|month|total`）完整条目：
  /// 名次（`.ranking-all-icon`）、作者（`.oneLines` 里的作者链接 + 「等N位」）、
  /// 热度（`.update` 文本如 `1903.7W`）、趋势（`.update-icon` 的 up / end / ping / NEW）。
  static List<SiteRankEntry> parseRankEntries(String html, String baseUrl) {
    final doc = _parse(html);
    if (doc == null) return const [];
    final out = <SiteRankEntry>[];
    final seen = <String>{};
    for (final card in _qsa(doc, '.ranking-all-box')) {
      final anchors = _anchorsWith(card, '/comic/');
      if (anchors.isEmpty) continue;
      final anchor = anchors.first;
      final href = resolveUrl(anchor.attributes['href'] ?? '', baseUrl);
      final slug = slugFromHref(href);
      final titleEl = _qs(card, '.threeLines');
      var title = cleanText(titleEl?.attributes['title']);
      if (title.isEmpty) title = cleanText(titleEl?.text);
      if (slug.isEmpty || title.isEmpty || !seen.add(href)) continue;

      final rank =
          int.tryParse(cleanText(_qs(card, '.ranking-all-icon')?.text)) ?? 0;

      final names = <String>[];
      final keys = <String>[];
      var authorCount = 0;
      final authorBox = _qs(card, '.oneLines');
      if (authorBox != null) {
        for (final a in _qsa(authorBox, 'a')) {
          final name = cleanText(a.text);
          if (name.isNotEmpty && !names.contains(name)) names.add(name);
          final m = RegExp(r'/author/([^/?#]+)/comics')
              .firstMatch(a.attributes['href'] ?? '');
          if (m != null) {
            var key = m.group(1)!;
            try {
              key = Uri.decodeComponent(key);
            } catch (_) {}
            if (key.isNotEmpty) keys.add(key);
          }
        }
        final total = RegExp(r'等\s*(\d+)\s*位')
            .firstMatch(cleanText(authorBox.text));
        authorCount = int.tryParse(total?.group(1) ?? '') ?? names.length;
      }
      final author = names.join(' / ');

      final updateEl = _qs(card, '.update');
      final popular = parseCompactNumber(cleanText(updateEl?.text));
      final trendEl = _qs(card, '.update-icon');
      final cls = (trendEl?.attributes['class'] ?? '').split(_ws);
      final RankTrend trend;
      if (cls.contains('end')) {
        trend = RankTrend.down;
      } else if (cls.contains('ping')) {
        trend = RankTrend.flat;
      } else {
        // up（上升）或没有方向类（NEW 新上榜，按上升展示）
        trend = RankTrend.up;
      }

      final cover = _imgSrc(_qs(card, 'img'), baseUrl);
      out.add(
        SiteRankEntry(
          card: SiteCard(
            slug: slug,
            title: title,
            cover: cover,
            author: author,
          ),
          rank: rank,
          trend: trend,
          popular: popular,
          authorCount: authorCount,
          authorKeys: keys,
        ),
      );
    }
    return out;
  }

  /// 把站点的紧凑热度文本（`1903.7W` / `1.2亿` / `3,456`）还原成整数。
  static int parseCompactNumber(String raw) {
    final s = raw.replaceAll(',', '').replaceAll(' ', '');
    final m = RegExp(r'([0-9]+(?:\.[0-9]+)?)\s*([万亿億WwKk]?)').firstMatch(s);
    if (m == null) return 0;
    final v = double.tryParse(m.group(1)!) ?? 0;
    final unit = m.group(2) ?? '';
    final mul = switch (unit) {
      '亿' || '億' => 100000000.0,
      '万' || '萬' || 'W' || 'w' => 10000.0,
      'K' || 'k' => 1000.0,
      _ => 1.0,
    };
    return (v * mul).round();
  }

  /// 发现页（`/comics`）的筛选菜单：解析 `dl.classify-txt-all` 里的
  /// 題材（theme）/ 地區（region）/ 狀態（status）/ 排序（ordering）四组。
  /// 排序项按标签里的 ↓ / ↑ 统一成 `-field`（倒序）/ `field`（正序）；
  /// 裸页面里活动排序项的链接指向「反方向」，所以默认排序固定取 `-datetime_updated`。
  static FilterCatalog parseFilterCatalog(String html) {
    final doc = _parse(html);
    if (doc == null) return const FilterCatalog();
    const labels = {
      'theme': '题材',
      'region': '分类',
      'status': '状态',
      'ordering': '排序',
    };
    final found = <String, List<FilterOption>>{};
    for (final dl in _qsa(doc, 'dl.classify-txt-all')) {
      final dt = cleanText(_qs(dl, 'dt')?.text);
      final String? key;
      if (dt.contains('題材') || dt.contains('题材')) {
        key = 'theme';
      } else if (dt.contains('地區') || dt.contains('地区')) {
        key = 'region';
      } else if (dt.contains('狀態') || dt.contains('状态')) {
        key = 'status';
      } else if (dt.contains('排序')) {
        key = 'ordering';
      } else {
        key = null;
      }
      if (key == null) continue;
      final options = <FilterOption>[];
      for (final a in _qsa(dl, 'a')) {
        final dd = _qs(a, 'dd');
        if (dd == null) continue;
        final label = cleanText(dd.text);
        final href = a.attributes['href'] ?? '';
        if (label.isEmpty || href.contains('/filter')) continue;
        Uri? uri;
        try {
          uri = Uri.tryParse(href);
        } catch (_) {
          uri = null;
        }
        var value = (uri?.queryParameters[key] ?? '').trim();
        if (key == 'ordering') {
          if (value.isEmpty) continue;
          final field = value.startsWith('-') ? value.substring(1) : value;
          final desc = label.contains('↓') || !label.contains('↑');
          value = desc ? '-$field' : field;
        }
        if (value.isEmpty) continue; // 「全部」项不带参数
        if (!options.any((o) => o.value == value)) {
          options.add(FilterOption(label: label, value: value));
        }
      }
      if (options.isNotEmpty) found[key] = options;
    }
    final groups = <FilterGroup>[];
    final defaults = <String, String>{};
    for (final key in const ['theme', 'region', 'status', 'ordering']) {
      final options = found[key];
      if (options == null || options.isEmpty) continue;
      groups.add(
        FilterGroup(
          key: key,
          label: labels[key]!,
          options: options,
          allowEmpty: key != 'ordering',
        ),
      );
      if (key == 'ordering') {
        final hasLatest = options.any((o) => o.value == '-datetime_updated');
        defaults['ordering'] = hasLatest
            ? '-datetime_updated'
            : options.first.value;
      }
    }
    return FilterCatalog(groups: groups, defaults: defaults);
  }

  /// 发现页「下一页」链接：`.page-all` 里的 `.next a` / `.next-all a`。
  static String parseNextPageUrl(String html, String baseUrl) {
    final doc = _parse(html);
    if (doc == null) return '';
    final pager = _qs(doc, '.page-all');
    if (pager == null) return '';
    for (final cls in const ['.next', '.next-all']) {
      final box = _qs(pager, cls);
      if (box == null) continue;
      dom.Element? a;
      if (box.localName == 'a' && box.attributes.containsKey('href')) {
        a = box;
      } else {
        final anchors = _qsa(
          box,
          'a',
        ).where((e) => e.attributes.containsKey('href'));
        if (anchors.isNotEmpty) a = anchors.first;
      }
      if (a != null) {
        return resolveUrl(a.attributes['href'] ?? '', baseUrl);
      }
    }
    return '';
  }

  // ---------------- DOM：详情页 / 阅读页 ----------------

  static SiteDetailPage parseDetailPage(
    String html,
    String baseUrl, [
    String fallbackSlug = '',
  ]) {
    final doc = _parse(html);
    var author = '';
    var status = '';
    var updatedAt = '';
    final tags = <String>[];
    final infoRows = _qsa(doc, '.comicParticulars-title-right li');
    for (final li in infoRows) {
      final spans = _qsa(li, 'span');
      final label = cleanText(spans.isEmpty ? '' : spans.first.text);
      final value = cleanText(_qs(li, '.comicParticulars-right-txt')?.text);
      if (label.startsWith('作者')) {
        final names = <String>[];
        for (final a in _qsa(li, 'a')) {
          final t = cleanText(a.text);
          if (t.isNotEmpty && !names.contains(t)) names.add(t);
        }
        author = names.join(' / ');
      } else if (label.startsWith('狀態') || label.startsWith('状态')) {
        status = value;
      } else if (label.contains('更新')) {
        updatedAt = value;
      } else if (label.startsWith('題材') || label.startsWith('题材')) {
        for (final a in _qsa(li, 'a')) {
          final t = cleanText(a.text).replaceFirst(
            RegExp(r'^[#＃]+\s*'),
            '',
          );
          if (t.isNotEmpty && !tags.contains(t)) tags.add(t);
        }
      }
    }
    var title = cleanText(_qs(doc, 'h6[title]')?.attributes['title']);
    if (title.isEmpty) title = cleanText(_qs(doc, 'h6')?.text);
    if (title.isEmpty) title = _docTitle(doc);
    if (title.isEmpty) title = fallbackSlug;

    final cover = _imgSrc(_qs(doc, '.comicParticulars-left-img img'), baseUrl);
    final summary = cleanText(_qs(doc, '.intro')?.text);
    var dnt = cleanText(_qs(doc, '#dnt')?.attributes['value']);
    if (dnt.isEmpty) dnt = extractElementValue(html, 'dnt');
    final ccz = extractAssignedString(html, 'ccz');
    return SiteDetailPage(
      title: title,
      cover: cover,
      author: author,
      summary: summary,
      dnt: dnt,
      ccz: ccz,
      status: status,
      updatedAt: updatedAt,
      tags: tags,
    );
  }

  /// 详情页 DOM 回退：`a[href*="/chapter/"]`，排除「開始閱讀」按钮，按 href 去重。
  static List<(String, String)> parseChapterLinks(String html, String baseUrl) {
    final doc = _parse(html);
    if (doc == null) return const [];
    final all = <String, (String, String)>{};
    final reading = <(String, String)>[];
    for (final a in _anchorsWith(doc, '/chapter/')) {
      final href = resolveUrl(a.attributes['href'] ?? '', baseUrl);
      final label = cleanText(a.text);
      if (href.isEmpty || label.isEmpty) continue;
      if (chapterIdFromHref(href).isEmpty) continue;
      final pair = (label, href);
      all.putIfAbsent(href, () => pair);
      if (_startReadingLabels.any(label.contains)) reading.add(pair);
    }
    final chapters = <(String, String)>[];
    final seenHref = <String>{};
    for (final e in all.entries) {
      final pair = e.value;
      if (_startReadingLabels.any(pair.$1.contains)) continue;
      if (seenHref.add(pair.$2)) chapters.add(pair);
    }
    if (chapters.isNotEmpty) return chapters;
    final seen = <String>{};
    return reading.where((p) => seen.add(p.$2)).toList();
  }

  /// 阅读页顶部 `h4.header`，形如「作品名 / 章节名」。
  static String parseHeaderText(String html) {
    final doc = _parse(html);
    return cleanText(_qs(doc, 'h4.header')?.text);
  }

  /// 阅读页 DOM 回退：只取 `.comicContent-list` 内的 img。
  static List<String> parseReaderDomImages(String html, String baseUrl) {
    final doc = _parse(html);
    if (doc == null) return const [];
    final out = <String>{};
    for (final img in _qsa(doc, '.comicContent-list img')) {
      final u = _imgSrc(img, baseUrl);
      if (u.isNotEmpty) out.add(u);
    }
    return out.toList();
  }

  static final RegExp _titleSuffix = RegExp(r'\s*-\s*拷[^-]*$');

  static String _docTitle(dom.Document? doc) {
    final raw = doc?.querySelector('title')?.text ?? '';
    return cleanText(raw.replaceFirst(_titleSuffix, ''));
  }
}

extension _StringExt2 on String {
  String ifEmpty(String Function() fallback) => isEmpty ? fallback() : this;
}
