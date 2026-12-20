import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/copymanga_source.dart';
import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/data/source_registry.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/models.dart';
import 'package:mangaku/ui/detail_page.dart';
import 'package:mangaku/ui/theme.dart';

class _AuthorFakeSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_author',
    name: '作者搜索测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  final List<String> authorQueries = [];
  final List<String> tagQueries = [];
  SearchType? lastSearchType;
  String? lastSearch;

  @override
  SourceConfig get config => _cfg;

  @override
  Future<List<Comic>> discover(int offset, int limit, bool onlyChinese) async => const [];

  @override
  Future<List<Comic>> search(String query, int offset, int limit, {SearchType type = SearchType.title}) async {
    lastSearch = query;
    lastSearchType = type;
    return [Comic(pw: 's1', name: '搜索作品：$query', author: query)];
  }

  @override
  Future<List<Comic>> searchAuthor(String author, int offset, int limit, {String authorKey = ''}) async {
    authorQueries.add('$author::$authorKey');
    if (offset > 0) return const [];
    return [
      Comic(pw: 'common', name: '共同作品', author: author, tags: const ['爱情', '校园']),
      Comic(pw: 'au-$author', name: '作者全部作品：$author', author: author, tags: const ['奇幻']),
    ];
  }

  @override
  Future<List<Comic>> searchTag(String tag, int offset, int limit) async {
    tagQueries.add(tag);
    if (offset > 0) return const [];
    return [
      const Comic(pw: 'common', name: '共同作品', tags: ['爱情', '校园']),
      Comic(pw: 'only-$tag', name: '仅$tag'),
    ];
  }

  @override
  Future<List<RankItem>> ranking(RankBoard board, int limit) async => const [];

  @override
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async => const ChapterList(items: [
        Chapter(cid: 'c1', name: '第1话'),
      ]);

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => const [];
}

void main() {
  test('拷贝榜单解析：名次/上期/升降/周期热度、作者与作者标识', () {
    final items = CopymangaSource.parseRankItems({
      'list': [
        {
          'sort': 1,
          'sort_last': 1,
          'rise_sort': 0,
          'rise_num': 38795,
          'popular': 19037375,
          'comic': {
            'name': '腦洞學生會',
            'path_word': 'naoodngxueshenghui',
            'cover': 'https://img.test/1.jpg',
            'popular': 19037486,
            'author': [
              {'name': 'むちまろ', 'path_word': 'mucimalo'},
            ],
          },
        },
        {
          'sort': 2,
          'sort_last': 7,
          'rise_sort': 5,
          'rise_num': 33198,
          'popular': 79962459,
          'comic': {
            'name': '魔都精兵的奴隸',
            'path_word': 'modujingbing',
            'cover': 'https://img.test/2.jpg',
            'author': [
              {'name': '竹村洋平', 'path_word': 'zcyp'},
              {'name': 'タカヒロ', 'path_word': 'takahiro'},
            ],
          },
        },
        {
          'sort': 3,
          'sort_last': 2,
          'rise_sort': -1,
          'rise_num': 100,
          'popular': 5000,
          'comic': {
            'name': '下降作品',
            'path_word': 'downwork',
            'author': [],
          },
        },
      ],
    });

    expect(items.length, 3);
    expect(items[0].sort, 1);
    expect(items[0].sortLast, 1);
    expect(items[0].riseSort, 0);
    expect(items[0].trend, RankTrend.flat);
    expect(items[0].comic.author, 'むちまろ');
    expect(items[0].comic.authorKeys, ['mucimalo']);
    expect(formatPopular(items[0].displayPopular), '1903.7W');

    expect(items[1].sort, 2);
    expect(items[1].sortLast, 7);
    expect(items[1].riseSort, 5);
    expect(items[1].trend, RankTrend.up);
    expect(items[1].comic.author, '竹村洋平 / タカヒロ');
    expect(items[1].comic.authorKeys, ['zcyp', 'takahiro']);
    expect(formatRankAuthor(items[1].comic.author), '竹村洋平 等2位');
    expect(formatPopular(items[1].displayPopular), '7996.2W');

    expect(items[2].trend, RankTrend.down);
    expect(items[2].comic.author, '');
    expect(formatRankAuthor(items[2].comic.author), '佚名');
    expect(formatPopular(items[2].displayPopular), '5000');
  });

  test('热度格式化与 Comic 序列化保留作者标识', () {
    expect(formatPopular(0), '');
    expect(formatPopular(9999), '9999');
    expect(formatPopular(10000), '1.0W');
    expect(formatPopular(123456789), '1.2亿');

    final c = const Comic(
      pw: 'p1',
      name: '作品',
      author: '作者A / 作者B',
      authorKeys: ['a', 'b'],
    );
    final restored = Comic.fromJson(c.toJson());
    expect(restored.authorKeys, ['a', 'b']);
    // 旧数据没有 authorKeys 字段也能正常读取
    final legacy = Comic.fromJson({'pw': 'p2', 'name': '旧作品', 'author': '作者C'});
    expect(legacy.authorKeys, isEmpty);
  });

  test('Copymanga / MangaDex / 网页源声明各自的榜单', () {
    final copy = CopymangaSource(const SourceConfig(
      id: 'c',
      name: '拷贝',
      engine: SourceEngine.copymanga,
      hosts: ['https://api.test'],
    ));
    expect(copy.rankBoards, const [
      RankBoard.maleDay,
      RankBoard.maleWeek,
      RankBoard.maleMonth,
      RankBoard.maleTotal,
      RankBoard.femaleDay,
      RankBoard.femaleWeek,
      RankBoard.femaleMonth,
      RankBoard.femaleTotal,
    ]);
    expect(RankBoard.maleDay.chipLabel, '日榜(上升最快)');
    expect(RankBoard.maleWeek.chipLabel, '周榜(最近7天)');
    expect(RankBoard.maleMonth.chipLabel, '月榜(最近30天)');
    expect(RankBoard.maleTotal.chipLabel, '总榜单');
    expect(RankBoard.femaleTotal.audience, RankAudience.female);
    expect(RankAudience.male.title, '漫画排行榜(男频)');
    expect(RankAudience.female.title, '漫画排行榜(女频)');
  });

  testWidgets('详情页选中作者后点搜索按钮，按作者搜索全部作品（带作者标识）', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _AuthorFakeSource();
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    SourceRegistry.instance.setTestSource(fake);
    addTearDown(SourceRegistry.instance.resetForTest);

    final store = LocalStore(MemoryKeyValueStore());
    await tester.pumpWidget(MaterialApp(
      theme: buildMangaKuTheme(dark: true),
      home: DetailPage(
        comic: const Comic(
          pw: 'x1',
          name: '作品',
          author: '作者甲 / 作者乙',
          authorKeys: ['k1', 'k2'],
        ),
        store: store,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('author-select-作者甲')), findsOneWidget);
    expect(find.byKey(const ValueKey('author-select-作者乙')), findsOneWidget);
    // 未选择任何作者 / 标签时搜索按钮禁用
    expect(
      tester.widget<FilledButton>(find.byKey(const ValueKey('detail-search-selected'))).onPressed,
      isNull,
    );

    // 点第一个作者只是选中，不立刻跳转；点搜索按钮才按该作者搜索
    await tester.tap(find.byKey(const ValueKey('author-select-作者甲')));
    await tester.pumpAndSettle();
    expect(fake.authorQueries, isEmpty);
    await tester.tap(find.byKey(const ValueKey('detail-search-selected')));
    await tester.pumpAndSettle();
    expect(fake.authorQueries, ['作者甲::k1']);
    expect(find.text('作者：作者甲'), findsOneWidget);
    expect(find.text('作者作品'), findsOneWidget);
    expect(find.text('作者全部作品：作者甲'), findsOneWidget);

    // 返回后选中第二个作者（先取消第一个）：用的是第二个作者标识
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('author-select-作者甲')));
    await tester.tap(find.byKey(const ValueKey('author-select-作者乙')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('detail-search-selected')));
    await tester.pumpAndSettle();
    expect(fake.authorQueries, ['作者甲::k1', '作者乙::k2']);
    expect(find.text('作者：作者乙'), findsOneWidget);
    expect(find.text('作者全部作品：作者乙'), findsOneWidget);
  });

  testWidgets('没有作者标识的作者退化为按作者名搜索', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _AuthorFakeSource();
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    SourceRegistry.instance.setTestSource(fake);
    addTearDown(SourceRegistry.instance.resetForTest);

    final store = LocalStore(MemoryKeyValueStore());
    await tester.pumpWidget(MaterialApp(
      theme: buildMangaKuTheme(dark: true),
      home: DetailPage(
        comic: const Comic(pw: 'x2', name: '作品', author: '只有名字的作者'),
        store: store,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('author-select-只有名字的作者')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('detail-search-selected')));
    await tester.pumpAndSettle();
    expect(fake.authorQueries, ['只有名字的作者::']);
    expect(find.text('作者全部作品：只有名字的作者'), findsOneWidget);
  });

  testWidgets('详情页标签可多选，点搜索按钮按多标签交集查找作品', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _AuthorFakeSource();
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    SourceRegistry.instance.setTestSource(fake);
    addTearDown(SourceRegistry.instance.resetForTest);

    final store = LocalStore(MemoryKeyValueStore());
    await tester.pumpWidget(MaterialApp(
      theme: buildMangaKuTheme(dark: true),
      home: DetailPage(
        comic: const Comic(
          pw: 'x3',
          name: '标签作品',
          author: '作者丙',
          tags: ['爱情', '校园', '奇幻'],
        ),
        store: store,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('detail-tag-爱情')), findsOneWidget);
    expect(find.byKey(const ValueKey('detail-tag-校园')), findsOneWidget);

    // 选两个标签：搜索时两个标签都参与（按交集匹配）
    await tester.tap(find.byKey(const ValueKey('detail-tag-爱情')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('detail-tag-校园')));
    await tester.pumpAndSettle();
    expect(
      find.text('已选：#爱情、#校园'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('detail-search-selected')));
    await tester.pumpAndSettle();
    expect(fake.tagQueries, ['爱情', '校园']);
    expect(fake.authorQueries, isEmpty);
    expect(find.text('标签：爱情、校园'), findsOneWidget);
    expect(find.text('多标签为交集匹配：作品需同时包含所有已选标签'), findsOneWidget);
    // 只有一个作品同时命中两个标签
    expect(find.text('共同作品'), findsOneWidget);
    expect(find.text('仅爱情'), findsNothing);
    expect(find.text('仅校园'), findsNothing);
  });

  testWidgets('详情页同时选中作者和标签，点搜索按钮按组合条件查找', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _AuthorFakeSource();
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    SourceRegistry.instance.setTestSource(fake);
    addTearDown(SourceRegistry.instance.resetForTest);

    final store = LocalStore(MemoryKeyValueStore());
    await tester.pumpWidget(MaterialApp(
      theme: buildMangaKuTheme(dark: true),
      home: DetailPage(
        comic: const Comic(
          pw: 'x4',
          name: '组合作品',
          author: '作者丙',
          authorKeys: ['k3'],
          tags: ['奇幻'],
        ),
        store: store,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('author-select-作者丙')));
    await tester.tap(find.byKey(const ValueKey('detail-tag-奇幻')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('detail-search-selected')));
    await tester.pumpAndSettle();

    expect(fake.authorQueries, ['作者丙::k3']);
    // 同时选了作者与标签：先缩小到作者作品，再按作品标签筛选，不再去翻标签列表
    expect(fake.tagQueries, isEmpty);
    expect(find.text('组合搜索：作者丙、奇幻'), findsOneWidget);
    expect(find.text('搜索结果'), findsOneWidget);
    expect(find.text('作者全部作品：作者丙'), findsOneWidget);
    expect(find.text('共同作品'), findsNothing);
    expect(find.text('仅奇幻'), findsNothing);
  });
}
