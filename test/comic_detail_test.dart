import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/copymanga_source.dart';
import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/site/site_html.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/data/source_registry.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/models.dart';
import 'package:mangaku/ui/detail_page.dart';
import 'package:mangaku/ui/theme.dart';

class _DetailFakeSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_detail',
    name: '详情测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  static const _groups = [
    ChapterGroup(key: 'default', name: '全部', count: 2),
    ChapterGroup(key: 'tankobon', name: '单行本', count: 1),
    ChapterGroup(key: 'other', name: '其它汉化版', count: 1),
  ];

  final List<String> requestedGroups = [];
  final bool multiGroup;

  _DetailFakeSource({this.multiGroup = true});

  @override
  SourceConfig get config => _cfg;

  @override
  Future<List<Comic>> discover(int offset, int limit, bool onlyChinese) async =>
      const [];

  @override
  Future<List<Comic>> search(
    String query,
    int offset,
    int limit, {
    SearchType type = SearchType.title,
  }) async => const [];

  @override
  Future<List<RankItem>> ranking(RankBoard board, int limit) async => const [];

  @override
  Future<ComicDetail?> detail(Comic comic) async => const ComicDetail(
    status: '連載中',
    updatedAt: '2026-12-20',
    brief: '我的同桌是個傳說中被稱為地雷系的女孩子',
    tags: ['校园'],
  );

  @override
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async {
    requestedGroups.add(group);
    if (!multiGroup) {
      return const ChapterList(
        items: [Chapter(cid: 'c1', name: '第01话'), Chapter(cid: 'c2', name: '第02话')],
      );
    }
    switch (group) {
      case 'tankobon':
        return const ChapterList(
          items: [Chapter(cid: 't1', name: '单行本 第1卷')],
          groups: _groups,
          activeGroup: 'tankobon',
        );
      case 'other':
        return const ChapterList(
          items: [Chapter(cid: 'o1', name: '其他汉化 第01话')],
          groups: _groups,
          activeGroup: 'other',
        );
      default:
        return const ChapterList(
          items: [Chapter(cid: 'c1', name: '第01话'), Chapter(cid: 'c2', name: '第02话')],
          groups: _groups,
          activeGroup: 'default',
        );
    }
  }

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => const [];
}

void main() {
  group('normalizeStatusText', () {
    test('繁体与英文状态统一为简体中文', () {
      expect(normalizeStatusText('連載中'), '连载中');
      expect(normalizeStatusText('已完結'), '已完结');
      expect(normalizeStatusText('ongoing'), '连载中');
      expect(normalizeStatusText('completed'), '已完结');
      expect(normalizeStatusText('休刊'), '休刊');
      expect(normalizeStatusText('  已完结 '), '已完结');
      expect(normalizeStatusText(''), '');
      expect(normalizeStatusText(null), '');
    });
  });

  group('CopymangaSource.parseComic2', () {
    test('解析状态 / 最后更新时间 / 简介 / 标签与版本分组', () {
      final parsed = CopymangaSource.parseComic2({
        'comic': {
          'name': '電鋸人',
          'status': {'value': 1, 'display': '已完結'},
          'datetime_updated': '2026-03-26',
          'brief': '简介第一行\n第二行',
          'theme': [
            {'name': '格鬥'},
            {'name': '奇幻'},
            {'name': '格鬥'},
          ],
        },
        'groups': {
          'default': {'name': '默認', 'path_word': 'default', 'count': 258},
          'tankobon': {'name': '单行本', 'path_word': 'tankobon', 'count': 22},
          'karapeji': {'name': '全彩版', 'path_word': 'karapeji', 'count': 40},
        },
      });
      expect(parsed.detail.status, '已完结');
      expect(parsed.detail.updatedAt, '2026-03-26');
      expect(parsed.detail.brief, '简介第一行\n第二行');
      expect(parsed.detail.tags, ['格鬥', '奇幻']);
      expect(
        parsed.groups.map((g) => '${g.key}:${g.name}:${g.count}').toList(),
        ['default:全部:258', 'karapeji:全彩版:40', 'tankobon:单行本:22'],
      );
    });

    test('状态兼容纯文本 / 缺失字段，默认组显示为全部', () {
      final parsed = CopymangaSource.parseComic2({
        'comic': {'status': '連載中'},
        'groups': {
          'default': {'name': '默認', 'path_word': 'tankobon', 'count': 2},
        },
      });
      expect(parsed.detail.status, '连载中');
      expect(parsed.detail.updatedAt, '');
      expect(parsed.detail.brief, '');
      expect(parsed.detail.tags, isEmpty);
      expect(parsed.groups.single.name, '全部');
      expect(parsed.groups.single.key, 'tankobon');

      final empty = CopymangaSource.parseComic2(const {});
      expect(empty.detail.isEmpty, isTrue);
      expect(empty.groups, isEmpty);
    });
  });

  group('SiteHtml.parseDetailPage 状态 / 更新时间 / 标签', () {
    test('从详情页信息栏读取状态、最後更新与題材', () {
      const html = '''
<html><body>
  <h6 title="怪獸的花束">怪獸的花束</h6>
  <ul class="comicParticulars-title-right">
    <li><span>作者：</span><span class="comicParticulars-right-txt"><a href="/author/k1/comics">雨花深衣</a></span></li>
    <li><span class="comicParticulars-sigezi">最後更新：</span><span class="comicParticulars-right-txt">2026-11-25</span></li>
    <li><span>狀態：</span><span class="comicParticulars-right-txt">連載中</span></li>
    <li><span>題材：</span><span class="comicParticulars-left-theme-all comicParticulars-tag">
      <a href="/comics?theme=aiqing">#愛情</a>
      <a href="/comics?theme=xiaoyuan">#校园</a>
    </span></li>
  </ul>
  <p class="intro">这是简介。</p>
</body></html>
''';
      final d = SiteHtml.parseDetailPage(html, 'https://site.test/comic/abc');
      expect(d.author, '雨花深衣');
      expect(d.status, '連載中');
      expect(d.updatedAt, '2026-11-25');
      expect(d.tags, ['愛情', '校园']);
      expect(d.summary, '这是简介。');
    });
  });

  group('DetailPage 详情补充与版本切换', () {
    Future<_DetailFakeSource> pumpDetail(
      WidgetTester tester, {
      bool multiGroup = true,
    }) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fake = _DetailFakeSource(multiGroup: multiGroup);
      SourceRegistry.instance.resetForTest();
      SourceRegistry.instance.init(MemoryKeyValueStore());
      SourceRegistry.instance.setTestSource(fake);
      addTearDown(SourceRegistry.instance.resetForTest);

      final store = LocalStore(MemoryKeyValueStore());
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMangaKuTheme(dark: true),
          home: DetailPage(
            comic: const Comic(
              pw: 'x1',
              name: '你是地雷吗？地原同学',
              author: 'りょん',
            ),
            store: store,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return fake;
    }

    testWidgets('显示连载状态与更新时间、简介和标签', (tester) async {
      final fake = await pumpDetail(tester, multiGroup: false);
      expect(fake.requestedGroups, ['']);

      expect(find.text('连载中 · 更新 2026-12-20'), findsOneWidget);
      expect(find.text('我的同桌是個傳說中被稱為地雷系的女孩子'), findsOneWidget);
      expect(find.text('校园'), findsOneWidget);
      expect(find.text('第01话'), findsOneWidget);
      // 只有一个版本时不显示版本选项
      expect(find.byKey(const ValueKey('chapter-group-default')), findsNothing);
    });

    testWidgets('多个版本时显示全部 / 单行本 / 其它汉化版，点击切换目录', (tester) async {
      final fake = await pumpDetail(tester);

      expect(find.byKey(const ValueKey('chapter-group-default')), findsOneWidget);
      expect(find.byKey(const ValueKey('chapter-group-tankobon')), findsOneWidget);
      expect(find.byKey(const ValueKey('chapter-group-other')), findsOneWidget);
      expect(find.text('全部'), findsOneWidget);
      expect(find.text('单行本'), findsOneWidget);
      expect(find.text('其它汉化版'), findsOneWidget);
      expect(find.text('第01话'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('chapter-group-tankobon')));
      await tester.pumpAndSettle();
      expect(fake.requestedGroups, ['', 'tankobon']);
      expect(find.text('单行本 第1卷'), findsOneWidget);
      expect(find.text('第01话'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('chapter-group-other')));
      await tester.pumpAndSettle();
      expect(fake.requestedGroups, ['', 'tankobon', 'other']);
      expect(find.text('其他汉化 第01话'), findsOneWidget);
    });
  });
}
