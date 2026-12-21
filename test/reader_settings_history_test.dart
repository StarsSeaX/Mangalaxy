import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/copymanga_source.dart';
import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/reader_prefs.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/data/source_registry.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/models.dart';
import 'package:mangaku/ui/detail_page.dart';
import 'package:mangaku/ui/discover_page.dart';
import 'package:mangaku/ui/history_page.dart';
import 'package:mangaku/ui/reader_page.dart';
import 'package:mangaku/ui/reader_settings_sheet.dart';
import 'package:mangaku/ui/source_editor_page.dart';
import 'package:mangaku/ui/theme.dart';

class _FakeReaderSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_reader',
    name: '阅读测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  @override
  SourceConfig get config => _cfg;

  @override
  Future<List<Comic>> discover(int offset, int limit, bool onlyChinese) async =>
      const [Comic(pw: 'c1', name: '测试漫画', author: '作者甲')];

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
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async =>
      const ChapterList(
        items: [
          Chapter(cid: 'ch1', name: '第1话'),
          Chapter(cid: 'ch2', name: '第2话'),
          Chapter(cid: 'ch3', name: '第3话'),
        ],
      );

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => const [
    PageImage(index: 0),
    PageImage(index: 1),
    PageImage(index: 2),
  ];
}

class _ManyTagsSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_tags',
    name: '多标签测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  @override
  SourceConfig get config => _cfg;

  @override
  Future<List<Comic>> discover(int offset, int limit, bool onlyChinese) async =>
      const [Comic(pw: 'hot1', name: '热门一')];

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
  Future<List<Comic>> recommend(int offset, int limit) async => const [
    Comic(pw: 'rec1', name: '推荐甲'),
  ];

  @override
  Future<FilterCatalog> filterCatalog() async => FilterCatalog(
    groups: [
      FilterGroup(
        key: 'theme',
        label: '题材',
        options: [
          for (var i = 0; i < 12; i++)
            FilterOption(label: '标签$i', value: 't$i'),
        ],
      ),
      const FilterGroup(
        key: 'top',
        label: '分类',
        options: [
          FilterOption(label: '日漫', value: 'japan'),
          FilterOption(label: '已完结', value: 'finish'),
        ],
      ),
      const FilterGroup(
        key: 'ordering',
        label: '排序',
        allowEmpty: false,
        options: [
          FilterOption(label: '热度', value: 'popular'),
          FilterOption(label: '更新时间', value: 'datetime_updated'),
        ],
      ),
    ],
    defaults: const {'ordering': 'popular'},
  );

  @override
  Future<List<Comic>> browse(
    Map<String, String> filter,
    int offset,
    int limit,
  ) async => const [Comic(pw: 'f1', name: '筛选结果')];

  @override
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async =>
      const ChapterList();

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => const [];
}

void main() {
  setUp(() {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
  });

  tearDown(() {
    SourceRegistry.instance.resetForTest();
  });

  Future<void> pumpReader(
    WidgetTester tester, {
    required LocalStore store,
    required Comic comic,
    required Chapter chapter,
    List<Chapter> chapters = const [],
    int startPage = 0,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuThemeFor(store.themeId),
        home: ReaderPage(
          comic: comic,
          chapter: chapter,
          chapterIndex: 0,
          chapters: chapters,
          startPage: startPage,
          store: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('阅读页：点屏幕中心弹出设置面板并自动保存，加载后记录浏览历史', (tester) async {
    final fake = _FakeReaderSource();
    SourceRegistry.instance.setTestSource(fake);
    final kv = MemoryKeyValueStore();
    final store = LocalStore(kv);
    const comic = Comic(pw: 'c1', name: '测试漫画', author: '作者甲');
    const chapter = Chapter(cid: 'ch1', name: '第1话');

    await pumpReader(
      tester,
      store: store,
      comic: comic,
      chapter: chapter,
      chapters: const [
        Chapter(cid: 'ch1', name: '第1话'),
        Chapter(cid: 'ch2', name: '第2话'),
      ],
    );

    // 加载出页面内容后才记录浏览历史
    expect(store.recent.length, 1);
    expect(store.recent.first.comic.pw, 'c1');
    expect(store.recent.first.chapter.name, '第1话');
    expect(store.recent.first.page, 0);

    // 点击屏幕中心 → 弹出图片相关设置面板
    final center = tester.getCenter(find.byType(ReaderPage));
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(find.byType(ReaderSettingsSheet), findsOneWidget);
    expect(find.text('屏幕方向'), findsOneWidget);
    expect(find.text('阅读方向'), findsOneWidget);
    expect(find.text('页面缩放'), findsOneWidget);
    expect(find.text('开页位置'), findsOneWidget);

    // 修改设置立即落盘（无需确认）
    expect(store.readerPrefs.showClock, isFalse);
    await tester.tap(find.byKey(const ValueKey('reader-setting-clock')));
    await tester.pump();
    expect(store.readerPrefs.showClock, isTrue);

    await tester.tap(find.byKey(const ValueKey('reader-setting-volume-keys')));
    await tester.pump();
    expect(store.readerPrefs.useVolumeKeysForPaging, isTrue);

    // 关闭面板后 HUD 显示时钟与进度
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderSettingsSheet), findsNothing);
    expect(find.textContaining('1/3'), findsOneWidget);

    // 新开一个 Store 也能读到刚保存的设置
    final reopened = LocalStore(kv);
    expect(reopened.readerPrefs.showClock, isTrue);
    expect(reopened.readerPrefs.useVolumeKeysForPaging, isTrue);
    expect(
      reopened.readerPrefs.readingDirection,
      ReaderReadingDirection.rightToLeft,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('阅读页设置：切换阅读方向、页面缩放与开页位置并持久化', (tester) async {
    SourceRegistry.instance.setTestSource(_FakeReaderSource());
    final kv = MemoryKeyValueStore();
    final store = LocalStore(kv);
    const comic = Comic(pw: 'c1', name: '测试漫画');
    const chapter = Chapter(cid: 'ch1', name: '第1话');

    await pumpReader(tester, store: store, comic: comic, chapter: chapter);

    // 底部栏设置按钮也能打开设置面板
    await tester.tap(find.byKey(const ValueKey('reader-open-settings')));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderSettingsSheet), findsOneWidget);

    // 阅读方向：从右到左 → 从上到下（长条）
    await tester.tap(find.byKey(const ValueKey('reader-setting-direction')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('从上到下').last);
    await tester.pumpAndSettle();
    expect(
      store.readerPrefs.readingDirection,
      ReaderReadingDirection.topToBottom,
    );

    // 页面缩放：匹配宽度 → 适应屏幕
    await tester.tap(find.byKey(const ValueKey('reader-setting-fit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('适应屏幕').last);
    await tester.pumpAndSettle();
    expect(store.readerPrefs.pageFit, ReaderPageFit.fitScreen);

    // 开页位置：中心 → 顶部
    await tester.tap(find.byKey(const ValueKey('reader-setting-opening')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('顶部').last);
    await tester.pumpAndSettle();
    expect(store.readerPrefs.openingPosition, ReaderOpeningPosition.top);

    // 屏幕方向：竖屏 → 横屏
    await tester.tap(find.byKey(const ValueKey('reader-setting-orientation')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('横屏').last);
    await tester.pumpAndSettle();
    expect(
      store.readerPrefs.screenOrientation,
      ReaderScreenOrientation.landscape,
    );

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    // 长条模式：内容为纵向可滚动列表
    expect(find.byType(CustomScrollView), findsOneWidget);

    final reopened = LocalStore(kv);
    expect(
      reopened.readerPrefs.readingDirection,
      ReaderReadingDirection.topToBottom,
    );
    expect(reopened.readerPrefs.pageFit, ReaderPageFit.fitScreen);
    expect(reopened.readerPrefs.openingPosition, ReaderOpeningPosition.top);
    expect(
      reopened.readerPrefs.screenOrientation,
      ReaderScreenOrientation.landscape,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('浏览历史：只记阅读器加载，记录到章节页码，可点击跳转', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _FakeReaderSource();
    SourceRegistry.instance.setTestSource(fake);
    final store = LocalStore(MemoryKeyValueStore());
    const comic = Comic(pw: 'c1', name: '测试漫画', author: '作者甲');

    // 仅保存进度（如详情页只点进介绍页）不记录浏览历史
    store.saveProgress('c1', cid: 'ch2', chapterName: '第2话', page: 4);
    expect(store.recent, isEmpty);

    // 只进详情页不记录
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuThemeFor(store.themeId),
        home: DetailPage(comic: comic, store: store),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.recent, isEmpty);

    // 阅读器加载出内容后记录：具体到第几话第几页
    store.saveProgress(
      'c1',
      cid: 'ch2',
      chapterName: '第2话',
      page: 4,
      comic: comic,
    );
    expect(store.recent.length, 1);
    expect(store.recent.first.chapter.name, '第2话');
    expect(store.recent.first.page, 4);

    // 浏览历史页展示并支持点击跳转回阅读页
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuThemeFor(store.themeId),
        home: HistoryPage(store: store),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('浏览历史'), findsOneWidget);
    expect(find.text('测试漫画'), findsOneWidget);
    expect(find.text('第2话 · 第 5 页'), findsOneWidget);

    await tester.tap(find.text('测试漫画'));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderPage), findsOneWidget);
    expect(store.recent.first.chapter.name, '第2话');
    // 共 3 页，起始页 4 越界后收敛到最后一页（索引 2）
    expect(store.progress('c1')!.page, 2);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  test('浏览历史最多保留最近 100 本并按 pw 去重', () {
    final store = LocalStore(MemoryKeyValueStore());
    for (var i = 0; i < 105; i++) {
      store.saveProgress(
        'p$i',
        cid: 'c$i',
        chapterName: '第$i话',
        page: 0,
        comic: Comic(pw: 'p$i', name: '漫画$i'),
      );
    }
    expect(store.recent.length, 100);
    expect(store.recent.first.comic.pw, 'p104');
    expect(store.recent.last.comic.pw, 'p5');
    expect(store.recentOf('p5'), isNotNull);
    expect(store.recentOf('p0'), isNull);

    // 再次阅读旧漫画 → 去重并提到最前
    store.saveProgress(
      'p50',
      cid: 'c50',
      chapterName: '第99话',
      page: 7,
      comic: const Comic(pw: 'p50', name: '漫画50'),
    );
    expect(store.recent.length, 100);
    expect(store.recent.first.comic.pw, 'p50');
    expect(store.recent.first.page, 7);
    expect(store.recent.where((e) => e.comic.pw == 'p50').length, 1);
  });

  testWidgets('发现页筛选：标签齐全，折叠时末尾「展开全部」，展开后「收起」', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SourceRegistry.instance.setTestSource(_ManyTagsSource());
    final store = LocalStore(MemoryKeyValueStore());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuThemeFor(store.themeId),
        home: Scaffold(body: DiscoverPage(store: store)),
      ),
    );
    await tester.pumpAndSettle();

    // 折叠状态：只展示前 8 个标签，末尾是「展开全部」
    expect(find.text('题材'), findsOneWidget);
    expect(find.text('分类'), findsOneWidget);
    expect(find.text('排序'), findsOneWidget);
    expect(find.text('标签0'), findsOneWidget);
    expect(find.text('标签7'), findsOneWidget);
    expect(find.text('标签8'), findsNothing);
    expect(find.text('展开全部'), findsOneWidget);
    expect(find.text('收起'), findsNothing);

    // 展开后显示全部标签，按钮变为「收起」
    await tester.tap(find.byKey(const ValueKey('filter-toggle-theme')));
    await tester.pumpAndSettle();
    expect(find.text('收起'), findsOneWidget);
    expect(find.text('标签8'), findsOneWidget);
    expect(find.text('标签11'), findsOneWidget);

    // 收起回到折叠状态
    await tester.tap(find.byKey(const ValueKey('filter-toggle-theme')));
    await tester.pumpAndSettle();
    expect(find.text('展开全部'), findsOneWidget);
    expect(find.text('标签8'), findsNothing);
  });

  group('拷贝 v3 全量题材', () {
    test('parseThemeOptions 解析 results.list 并去重', () {
      final opts = CopymangaSource.parseThemeOptions({
        'results': {
          'total': 4,
          'list': [
            {'name': '愛情', 'path_word': 'aiqing'},
            {'name': '', 'path_word': 'bad'},
            {'name': '冒險', 'path_word': 'maoxian'},
            {'name': '冒險重复', 'path_word': 'maoxian'},
          ],
        },
      });
      expect(opts.map((e) => e.value).toList(), ['aiqing', 'maoxian']);
      expect(opts.first.label, '愛情');
      expect(CopymangaSource.parseThemeOptions(const {}), isEmpty);
      // 真实调用 _get 已解包 results 的形态
      final unwrapped = CopymangaSource.parseThemeOptions({
        'list': [
          {'name': '治愈', 'path_word': 'zhiyu'},
        ],
        'total': 1,
      });
      expect(unwrapped.single.value, 'zhiyu');
    });

    test('全量题材覆盖 h5 热门题材，并补齐遗漏项', () {
      final catalog = CopymangaSource.parseFilterCatalog(
        {
          'theme': [
            {'name': '愛情', 'path_word': 'aiqing'},
            {'name': '遺漏', 'path_word': 'yilou'},
          ],
          'top': [
            {'name': '日漫', 'path_word': 'japan'},
          ],
          'ordering': [
            {'name': '更新時間', 'path_word': 'datetime_updated'},
            {'name': '熱度', 'path_word': 'popular'},
          ],
        },
        allThemes: const [
          FilterOption(label: '愛情', value: 'aiqing'),
          FilterOption(label: '冒險', value: 'maoxian'),
        ],
      );
      final theme = catalog.groups.firstWhere((g) => g.key == 'theme');
      expect(theme.options.map((e) => e.value).toList(), [
        'aiqing',
        'maoxian',
        'yilou',
      ]);
      expect(catalog.groups.map((g) => g.key).toList(), [
        'theme',
        'top',
        'ordering',
      ]);
      expect(catalog.defaults, {'ordering': 'popular'});
    });
  });

  testWidgets('添加数据源时可选择站点地址或接口地址', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuThemeFor('dark'),
        home: const SourceEditorPage(),
      ),
    );
    await tester.pumpAndSettle();

    // 类型只保留「站点地址」「接口地址」两种
    expect(find.byType(ChoiceChip), findsNWidgets(2));
    expect(find.text('站点地址'), findsOneWidget);
    expect(find.text('接口地址'), findsNWidgets(2)); // 胶囊 + 输入框标签
    expect(find.textContaining('拷贝漫画 ·'), findsNothing);
    expect(find.textContaining('MangaDex ·'), findsNothing);
    // 默认选中接口地址
    expect(find.textContaining('填漫画接口地址'), findsOneWidget);

    // 切到站点地址：输入框标签与说明随之变化
    await tester.tap(find.byKey(const ValueKey('source-engine-copymanga_web')));
    await tester.pump();
    expect(find.text('站点地址'), findsNWidgets(2)); // 胶囊 + 输入框标签
    expect(find.textContaining('填漫画站点地址'), findsOneWidget);

    // 切回接口地址
    await tester.tap(find.byKey(const ValueKey('source-engine-copymanga')));
    await tester.pump();
    expect(find.text('接口地址'), findsNWidgets(2));
    expect(find.textContaining('填漫画接口地址'), findsOneWidget);
  });

  test('ReaderPrefs JSON 往返与旧 rtl 键兼容', () {
    final kv = MemoryKeyValueStore();
    kv.setString('rtl', 'false');
    final legacy = LocalStore(kv);
    expect(
      legacy.readerPrefs.readingDirection,
      ReaderReadingDirection.leftToRight,
    );

    legacy.updateReaderPrefs(
      (p) => p.copyWith(
        readingDirection: ReaderReadingDirection.topToBottom,
        pageFit: ReaderPageFit.fitScreen,
        autoPageTurnSeconds: 5,
        showClock: true,
        keepScreenOn: true,
      ),
    );
    final restored = LocalStore(kv);
    expect(
      restored.readerPrefs.readingDirection,
      ReaderReadingDirection.topToBottom,
    );
    expect(restored.readerPrefs.pageFit, ReaderPageFit.fitScreen);
    expect(restored.readerPrefs.autoPageTurnSeconds, 5);
    expect(restored.readerPrefs.showClock, isTrue);
    expect(restored.readerPrefs.keepScreenOn, isTrue);
    expect(restored.rtl, isFalse);
  });
}
