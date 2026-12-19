import 'package:flutter_test/flutter_test.dart';
import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/copymanga_site_source.dart';
import 'package:mangaku/data/site/site_html.dart';
import 'package:mangaku/data/site/site_parsing.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/models.dart';

void main() {
  group('SiteHtml', () {
    test('parseSearchSuffix 提取 searchc{x} 后缀', () {
      const html =
          '<script>const countApi = "/api/kb/web/searchc7/comics";</script>';
      expect(SiteHtml.parseSearchSuffix(html), '7');
      expect(SiteHtml.parseSearchSuffix('<html></html>'), '');
    });

    test('extractAssignedString 支持 var/let/const 与 window. 赋值及转义', () {
      expect(
        SiteHtml.extractAssignedString(
          "<script>var ccz = 'k3y_abc';</script>",
          'ccz',
        ),
        'k3y_abc',
      );
      expect(
        SiteHtml.extractAssignedString(
          '<script>window.cct = "x\\u0041y";</script>',
          'cct',
        ),
        'xAy',
      );
      expect(
        SiteHtml.extractAssignedString(
          '<script>let contentKey = "it\\\'s";</script>',
          'contentKey',
        ),
        "it's",
      );
      expect(
        SiteHtml.extractAssignedString(
          '<script>const other = "no";</script>',
          'ccz',
        ),
        '',
      );
    });

    test('looksLikeChallenge 识别 Cloudflare 挑战页', () {
      expect(
        SiteHtml.looksLikeChallenge(
          '<html><title>Just a moment...</title></html>',
        ),
        isTrue,
      );
      expect(
        SiteHtml.looksLikeChallenge(
          '<html><body>normal comic page</body></html>',
        ),
        isFalse,
      );
    });

    test('parseDiscoverCards 解析 DOM 卡片（标题/封面/作者）', () {
      const html = '''
<html><body>
  <div class="exemptComic-box">
    <div class="exemptComic_Item">
      <a href="/comic/one-piece">
        <img data-src="https://img.example/1.jpg">
        <p class="edit-txt">航海王</p>
      </a>
      <a href="/author/oda">尾田荣一郎</a>
    </div>
  </div>
</body></html>
''';
      final cards = SiteHtml.parseDiscoverCards(html, 'https://site.test/');
      final card = cards.firstWhere((c) => c.slug == 'one-piece');
      expect(card.title, '航海王');
      expect(card.cover, 'https://img.example/1.jpg');
      expect(card.author, '尾田荣一郎');
    });

    test('parseAuthorCards 解析作者主页的作品卡片', () {
      const html = '''
<html><body>
  <div class="correlationList">
    <div class="col-auto correlationItem">
      <div class="correlationItem-img">
        <a href="/comic/zongzhijiushihenkeai">
          <img data-src="https://img.example/a.jpg">
        </a>
      </div>
      <div class="correlationItem-txt">
        <a href="/comic/zongzhijiushihenkeai">
          <p class="twoLines" title="總之就是很可愛">總之就是很可愛</p>
        </a>
        <span class="correlationItem-txt-span">作者： <a disabled>畑健二郎</a></span>
      </div>
    </div>
    <div class="col-auto correlationItem">
      <div class="correlationItem-img">
        <a href="/comic/another"><img data-src="/b.jpg"></a>
      </div>
      <div class="correlationItem-txt">
        <p class="twoLines">另一部作品</p>
      </div>
    </div>
  </div>
</body></html>
''';
      final cards = SiteHtml.parseAuthorCards(
        html,
        'https://site.test/author/tianjianerlang/comics',
      );
      expect(cards.length, 2);
      expect(cards[0].slug, 'zongzhijiushihenkeai');
      expect(cards[0].title, '總之就是很可愛');
      expect(cards[0].cover, 'https://img.example/a.jpg');
      expect(cards[0].author, '畑健二郎');
      expect(cards[1].slug, 'another');
      expect(cards[1].title, '另一部作品');
      expect(cards[1].cover, 'https://site.test/b.jpg');
    });

    test('parseChapterLinks 排除「開始閱讀」，保留真实章节', () {
      const html = '''
<html><body>
  <a href="/comic/abc/chapter/start">開始閱讀</a>
  <a href="/comic/abc/chapter/c1">第1话</a>
  <a href="/comic/abc/chapter/c2">第2话</a>
</body></html>
''';
      final links = SiteHtml.parseChapterLinks(
        html,
        'https://site.test/comic/abc',
      );
      expect(links.map((e) => e.$1).toList(), ['第1话', '第2话']);
      expect(links.first.$2, contains('/comic/abc/chapter/c1'));
    });

    test('parseDetailPage 从页面取 dnt / ccz / 简介', () {
      const html = '''
<html><body>
  <input type="hidden" id="dnt" value="abc123">
  <h6 title="测试作品">测试作品</h6>
  <p class="intro">这是简介。</p>
  <script>var ccz = "key0123456789abc";</script>
</body></html>
''';
      final d = SiteHtml.parseDetailPage(html, 'https://site.test/comic/abc');
      expect(d.dnt, 'abc123');
      expect(d.ccz, 'key0123456789abc');
      expect(d.title, '测试作品');
      expect(d.summary, '这是简介。');
    });
  });

  group('SiteParsing', () {
    test('normalizeGroupName 归一默认组', () {
      expect(SiteParsing.normalizeGroupName('', 'pw', 'slug'), '全部');
      expect(SiteParsing.normalizeGroupName('默認', 'pw', 'slug'), '全部');
      expect(SiteParsing.normalizeGroupName('默认', 'pw', 'slug'), '全部');
      expect(SiteParsing.normalizeGroupName('default', 'pw', 'slug'), '全部');
      expect(SiteParsing.normalizeGroupName('pw', 'pw', 'slug'), '全部');
      expect(SiteParsing.normalizeGroupName('slug', 'pw', 'slug'), '全部');
      expect(SiteParsing.normalizeGroupName('单行本', 'pw', 'slug'), '单行本');
    });

    test('parseChapterPayload 支持 groups 数组、默认 type 标签与去重', () {
      final payload = {
        'build': {
          'path_word': 'slug',
          'type': [
            {'id': '1', 'name': '话'},
            {'id': '2', 'name': '卷'},
          ],
        },
        'groups': [
          {
            'name': '',
            'path_word': 'slug',
            'chapters': [
              {'id': 'c1', 'name': '第1话', 'type': '1'},
              {'id': 'c2', 'name': '', 'type': '2'},
              {'id': 'c1', 'name': '重复', 'type': '1'},
            ],
          },
          {
            'name': '番外',
            'path_word': 'extra',
            'chapters': [
              {'id': 'c3', 'name': '特别篇', 'type': '3'},
            ],
          },
        ],
      };
      final list = SiteParsing.parseChapterPayload(payload, 'slug');
      expect(list.length, 3);
      expect(list[0].id, 'c1');
      expect(list[0].name, '第1话');
      expect(list[0].group, '全部');
      expect(list[1].id, 'c2');
      expect(list[1].name, '卷');
      expect(list[2].group, '番外');
    });

    test('parseChapterPayload 支持 groups 对象，空目录抛明确异常', () {
      final payload = {
        'groups': {
          'g1': {
            'name': '默认',
            'path_word': 'default',
            'chapters': [
              {'id': 'a', 'name': '第1话', 'type': '1'},
            ],
          },
        },
      };
      final list = SiteParsing.parseChapterPayload(payload, 'slug');
      expect(list.single.group, '全部');
      expect(
        () => SiteParsing.parseChapterPayload({'groups': []}, 'slug'),
        throwsA(
          isA<SourceException>().having(
            (e) => e.message,
            'message',
            contains('章节目录为空'),
          ),
        ),
      );
    });

    test('parseReaderImages 支持字符串与 {url}，相对地址补全', () {
      final urls = SiteParsing.parseReaderImages([
        'https://img.example/1.jpg',
        {'url': '/img/2.jpg'},
      ], 'https://site.test/comic/abc/chapter/c1');
      expect(urls, [
        'https://img.example/1.jpg',
        'https://site.test/img/2.jpg',
      ]);
      expect(
        SiteParsing.parseReaderImages('not a list', 'https://site.test/'),
        isEmpty,
      );
    });

    test('parseSearchItems 解析作者列表里的 path_word', () {
      final list = SiteParsing.parseSearchItems({
        'results': {
          'list': [
            {
              'path_word': 'fly',
              'name': '總之就是很可愛',
              'cover': 'https://img/c.jpg',
              'author': [
                {'name': '畑健二郎', 'path_word': 'tianjianerlang'},
                {'name': '助手', 'path_word': 'zhushou'},
              ],
            },
          ],
        },
      }, 'https://site.test');
      expect(list, isNotNull);
      expect(list!.single.author, '畑健二郎 / 助手');
      expect(list.single.authorKeys, ['tianjianerlang', 'zhushou']);
    });

    test('parseSearchItems 解析并补全封面，结构不对返回 null', () {
      final list = SiteParsing.parseSearchItems({
        'results': {
          'list': [
            {
              'path_word': 'abc',
              'name': '作品',
              'cover': '/c.jpg',
              'author': ['甲', '乙'],
            },
          ],
        },
      }, 'https://site.test');
      expect(list, isNotNull);
      expect(list!.single.slug, 'abc');
      expect(list.single.cover, 'https://site.test/c.jpg');
      expect(list.single.author, '甲 / 乙');
      expect(
        SiteParsing.parseSearchItems({
          'results': {'list': 'bad'},
        }, 'https://site.test'),
        isNull,
      );
    });
  });
  group('网页版筛选菜单与榜单', () {
    const catalogHtml = '''
<html><body>
  <dl class="classify-txt-all">
    <dt>題材：</dt>
    <div class="classify-right">
      <a href="/comics?ordering=-datetime_updated"><dd class="active">全部</dd></a>
      <a href="/comics?theme=aiqing&amp;ordering=-datetime_updated"><dd>愛情</dd></a>
      <a href="/comics?theme=maoxian&amp;ordering=-datetime_updated"><dd>冒險</dd></a>
      <a href="/filter?point=0"><dd>查看全部分類</dd></a>
    </div>
  </dl>
  <dl class="classify-txt-all">
    <dt>地區：</dt>
    <div class="classify-right">
      <a href="/comics?ordering=-datetime_updated"><dd class="active">全部</dd></a>
      <a href="/comics?region=0&amp;ordering=-datetime_updated"><dd>日漫</dd></a>
      <a href="/comics?region=1&amp;ordering=-datetime_updated"><dd>韓漫</dd></a>
    </div>
  </dl>
  <dl class="classify-txt-all">
    <dt>狀態：</dt>
    <div class="classify-right">
      <a href="/comics?ordering=-datetime_updated"><dd class="active">全部</dd></a>
      <a href="/comics?status=0&amp;ordering=-datetime_updated"><dd>連載中</dd></a>
      <a href="/comics?status=1&amp;ordering=-datetime_updated"><dd>已完結</dd></a>
    </div>
  </dl>
  <dl class="classify-txt-all">
    <dt>排序：</dt>
    <div class="classify-right">
      <a href="/comics?ordering=datetime_updated"><dd class="active">更新時間↓</dd></a>
      <a href="/comics?ordering=-popular"><dd>熱門↓</dd></a>
    </div>
  </dl>
</body></html>
''';

    test('parseFilterCatalog 解析题材/分类/状态/排序，排序统一成 -field 且默认更新时间倒序', () {
      final cat = SiteHtml.parseFilterCatalog(catalogHtml);
      expect(cat.groups.map((g) => g.key).toList(), [
        'theme',
        'region',
        'status',
        'ordering',
      ]);
      expect(cat.groups.map((g) => g.label).toList(), ['题材', '分类', '状态', '排序']);
      final theme = cat.groups.first;
      expect(theme.allowEmpty, isTrue);
      expect(theme.options.map((o) => '${o.label}:${o.value}').toList(), [
        '愛情:aiqing',
        '冒險:maoxian',
      ]);
      expect(cat.groups[1].options.map((o) => o.value).toList(), ['0', '1']);
      expect(cat.groups[2].options.map((o) => o.label).toList(), [
        '連載中',
        '已完結',
      ]);
      final ordering = cat.groups.last;
      expect(ordering.allowEmpty, isFalse);
      expect(ordering.options.map((o) => '${o.label}:${o.value}').toList(), [
        '更新時間↓:-datetime_updated',
        '熱門↓:-popular',
      ]);
      expect(cat.defaults, {'ordering': '-datetime_updated'});
      expect(cat.isEmpty, isFalse);
      expect(SiteHtml.parseFilterCatalog('<html></html>').isEmpty, isTrue);
    });

    test('parseCompactNumber 解析 W / 亿 / 千分位', () {
      expect(SiteHtml.parseCompactNumber('1903.7W'), 19037000);
      expect(SiteHtml.parseCompactNumber('18.7W'), 187000);
      expect(SiteHtml.parseCompactNumber('1.2亿'), 120000000);
      expect(SiteHtml.parseCompactNumber('3,456'), 3456);
      expect(SiteHtml.parseCompactNumber(''), 0);
    });

    test('parseRankEntries 解析名次/作者等N位/热度/升降（up/end/ping/NEW）', () {
      const html = '''
<html><body>
  <div class="ranking-all-box">
    <div class="ranking-all-icon ">1</div>
    <a href="/comic/naodong"><img data-src="https://img.test/a.jpg"></a>
    <a href="/comic/naodong"><p class="threeLines" title="腦洞學生會">腦洞學生會</p></a>
    <span class="oneLines">作者：
      <a href="/author/mucimalo/comics">むちまろ</a>&nbsp;等2位</span>
    <div class="update"><span>1903.7W</span><div class="update-icon ping allIcon"></div></div>
  </div>
  <div class="ranking-all-box">
    <div class="ranking-all-icon ">2</div>
    <a href="/comic/guichu"><img data-src="https://img.test/b.jpg"></a>
    <a href="/comic/guichu"><p class="threeLines" title="鬼畜英雄">鬼畜英雄</p></a>
    <span class="oneLines">作者：<a href="/author/yoniki/comics">よのき</a></span>
    <div class="update"><span>4369.2W</span><div class="update-icon end allIcon"></div></div>
  </div>
  <div class="ranking-all-box">
    <div class="ranking-all-icon ">3</div>
    <a href="/comic/xin"><img data-src="https://img.test/c.jpg"></a>
    <a href="/comic/xin"><p class="threeLines" title="新作">新作</p></a>
    <span class="oneLines">作者：<a href="/author/xin/comics">新作者</a></span>
    <div class="update"><span>18.7W</span><div class="update-icon allIcon"></div></div>
  </div>
</body></html>
''';
      final list = SiteHtml.parseRankEntries(html, 'https://site.test/');
      expect(list.length, 3);
      expect(list[0].rank, 1);
      expect(list[0].card.slug, 'naodong');
      expect(list[0].card.title, '腦洞學生會');
      expect(list[0].card.cover, 'https://img.test/a.jpg');
      expect(list[0].card.author, 'むちまろ');
      expect(list[0].authorCount, 2);
      expect(list[0].authorKeys, ['mucimalo']);
      expect(list[0].popular, 19037000);
      expect(list[0].trend, RankTrend.flat);
      expect(list[1].rank, 2);
      expect(list[1].trend, RankTrend.down);
      expect(list[1].popular, 43692000);
      expect(list[2].trend, RankTrend.up);
      // 旧接口仍然可用
      expect(SiteHtml.parseRankCards(html, 'https://site.test/').length, 3);
    });

    test('parseDiscoverCards 优先使用内嵌 list，不被侧栏 DOM 卡片混入', () {
      const html = '''
<html><body>
  <div class="exemptComic-box" list="[{&#x27;path_word&#x27;: &#x27;abc&#x27;, &#x27;name&#x27;: &#x27;嵌入作品&#x27;, &#x27;cover&#x27;: &#x27;https://img.test/c.jpg&#x27;, &#x27;status&#x27;: 0, &#x27;author&#x27;: [{&#x27;name&#x27;: &#x27;作者甲&#x27;}]}]"></div>
  <div class="carousel-item"><a href="/comic/noise"><p class="threeLines">侧栏噪声</p></a></div>
</body></html>
''';
      final cards = SiteHtml.parseDiscoverCards(html, 'https://site.test/');
      expect(cards.map((c) => c.slug).toList(), ['abc']);
      expect(cards.single.title, '嵌入作品');
      expect(cards.single.author, '作者甲');
    });

    test('CopymangaSiteSource 声明男女频 8 个榜单', () {
      final src = CopymangaSiteSource(BuiltInSources.copymangaWeb);
      expect(src.rankBoards, [
        RankBoard.maleDay,
        RankBoard.maleWeek,
        RankBoard.maleMonth,
        RankBoard.maleTotal,
        RankBoard.femaleDay,
        RankBoard.femaleWeek,
        RankBoard.femaleMonth,
        RankBoard.femaleTotal,
      ]);
    });
  });

  group('网页版作者搜索过滤', () {
    test('authorMatches 只认完全一致的作者名，过滤名字相近的其它作者', () {
      expect(CopymangaSiteSource.authorMatches('畑健二郎', '畑健二郎'), isTrue);
      expect(CopymangaSiteSource.authorMatches('畑健二郎 / 助手', '畑健二郎'), isTrue);
      expect(CopymangaSiteSource.authorMatches('茶茶畑', '畑健二郎'), isFalse);
      expect(CopymangaSiteSource.authorMatches('外薗健', '畑健二郎'), isFalse);
      expect(CopymangaSiteSource.authorMatches('山崎健', '畑健二郎'), isFalse);
      expect(CopymangaSiteSource.authorMatches(' 畑健二郎 ', '畑健二郎'), isTrue);
      expect(CopymangaSiteSource.authorMatches('', '畑健二郎'), isFalse);
      expect(CopymangaSiteSource.authorMatches('someone', '  '), isFalse);
    });
  });
}
