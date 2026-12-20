import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/data/source_registry.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/models.dart';
import 'package:mangaku/ui/discover_page.dart';
import 'package:mangaku/ui/rank_page.dart';
import 'package:mangaku/ui/theme.dart';

class _UiFakeSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_ui',
    name: '界面测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  String? lastSearch;
  SearchType? lastSearchType;
  String? lastAuthorQuery;
  String? lastAuthorKey;
  List<String>? lastTags;
  Map<String, String>? lastBrowse;
  RankBoard? lastRankBoard;
  int? lastRecommendOffset;

  @override
  SourceConfig get config => _cfg;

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
  Future<List<Comic>> discover(int offset, int limit, bool onlyChinese) async => const [
        Comic(pw: 'hot1', name: '热门一', author: '作者一'),
        Comic(pw: 'hot2', name: '热门二', author: '作者二'),
      ];

  @override
  Future<List<Comic>> search(String query, int offset, int limit, {SearchType type = SearchType.title}) async {
    lastSearch = query;
    lastSearchType = type;
    if (type == SearchType.author) {
      return [Comic(pw: 'sa1', name: '作者作品：$query', author: query)];
    }
    return [Comic(pw: 's1', name: '搜索：$query')];
  }

  @override
  Future<List<Comic>> searchAuthor(String author, int offset, int limit, {String authorKey = ''}) async {
    lastAuthorQuery = author;
    lastAuthorKey = authorKey;
    return [Comic(pw: 'au1', name: '作者全部作品：$author', author: author)];
  }

  @override
  Future<List<Comic>> searchTags(List<String> tags, int offset, int limit) async {
    lastTags = List<String>.of(tags);
    return [Comic(pw: 'tg1', name: '标签结果：${tags.join('+')}')];
  }

  @override
  Future<List<RankItem>> ranking(RankBoard board, int limit) async {
    lastRankBoard = board;
    return [
      RankItem(
        comic: Comic(pw: 'r-${board.name}-1', name: '${board.label}作品一', author: '作者甲'),
        sort: 1,
        sortLast: 1,
        riseSort: 0,
        popular: 19037000,
      ),
      RankItem(
        comic: Comic(pw: 'r-${board.name}-2', name: '${board.label}作品二', author: '竹村洋平 / タカヒロ'),
        sort: 2,
        sortLast: 7,
        riseSort: 5,
        popular: 79962000,
      ),
      RankItem(
        comic: Comic(pw: 'r-${board.name}-3', name: '${board.label}作品三', author: '作者丙'),
        sort: 3,
        sortLast: 2,
        riseSort: -1,
        popular: 43692000,
      ),
    ];
  }

  @override
  Future<List<Comic>> recommend(int offset, int limit) async {
    lastRecommendOffset = offset;
    if (offset > 0) {
      return const [Comic(pw: 'rec3', name: '推荐丙')];
    }
    return const [
      Comic(pw: 'rec1', name: '推荐甲'),
      Comic(pw: 'rec2', name: '推荐乙'),
    ];
  }

  @override
  Future<FilterCatalog> filterCatalog() async => const FilterCatalog(
        groups: [
          FilterGroup(
            key: 'theme',
            label: '题材',
            options: [
              FilterOption(label: '恋爱', value: 'aiqing'),
              FilterOption(label: '奇幻', value: 'qihuan'),
            ],
          ),
          FilterGroup(
            key: 'ordering',
            label: '排序',
            allowEmpty: false,
            options: [
              FilterOption(label: '热度', value: 'popular'),
              FilterOption(label: '更新时间', value: 'datetime_updated'),
            ],
          ),
        ],
        defaults: {'ordering': 'popular'},
      );

  @override
  Future<List<Comic>> browse(Map<String, String> filter, int offset, int limit) async {
    lastBrowse = Map.of(filter);
    return [Comic(pw: 'f1', name: '筛选结果漫画 ${filter['theme'] ?? ''}')];
  }

  @override
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async => const ChapterList();

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => const [];
}

void main() {
  late _UiFakeSource fake;

  setUp(() {
    fake = _UiFakeSource();
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    SourceRegistry.instance.setTestSource(fake);
  });

  tearDown(() {
    SourceRegistry.instance.resetForTest();
  });

  testWidgets('发现页：搜索模式切换、搜索历史默认折叠与展开、推荐换一批、标签筛选与重置', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = LocalStore(MemoryKeyValueStore());
    store.addSearchHistory('海贼王');

    await tester.pumpWidget(MaterialApp(
      theme: buildMangaKuTheme(dark: true),
      home: Scaffold(body: DiscoverPage(store: store)),
    ));
    await tester.pumpAndSettle();

    // 推荐 + 筛选 + 热门列表
    expect(find.text('推荐'), findsOneWidget);
    expect(find.text('换一批'), findsOneWidget);
    expect(find.text('推荐甲'), findsOneWidget);
    expect(find.text('推荐乙'), findsOneWidget);
    expect(find.text('筛选'), findsOneWidget);
    expect(find.text('恋爱'), findsOneWidget);
    expect(find.text('热度'), findsOneWidget);
    expect(find.text('中文热门'), findsOneWidget);
    expect(find.text('热门一'), findsOneWidget);

    // 搜索类型切换按钮：默认作品名
    expect(find.byKey(const ValueKey('search-type-title')), findsOneWidget);
    expect(find.byKey(const ValueKey('search-type-author')), findsOneWidget);
    expect(find.text('作品名'), findsOneWidget);
    expect(find.text('作者名'), findsOneWidget);

    // 搜索历史默认折叠：只有标题与「展开」，不显示历史词
    expect(find.text('搜索历史'), findsOneWidget);
    expect(find.text('展开'), findsOneWidget);
    expect(find.text('海贼王'), findsNothing);

    // 展开后显示历史词，按钮变「收起」
    await tester.tap(find.byKey(const ValueKey('search-history-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('海贼王'), findsOneWidget);
    expect(find.text('收起'), findsOneWidget);
    expect(find.text('展开'), findsNothing);

    // 收起后历史词再次隐藏
    await tester.tap(find.byKey(const ValueKey('search-history-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('海贼王'), findsNothing);
    expect(find.text('展开'), findsOneWidget);

    // 换一批 → 拉下一页推荐并替换当前推荐
    await tester.tap(find.text('换一批'));
    await tester.pumpAndSettle();
    expect(fake.lastRecommendOffset, 12);
    expect(find.text('推荐丙'), findsOneWidget);
    expect(find.text('推荐甲'), findsNothing);

    // 展开历史并点击历史词发起「作品名」搜索
    await tester.tap(find.byKey(const ValueKey('search-history-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('海贼王'));
    await tester.pumpAndSettle();
    expect(fake.lastSearch, '海贼王');
    expect(fake.lastSearchType, SearchType.title);
    expect(find.text('搜索结果'), findsOneWidget);
    expect(find.text('搜索：海贼王'), findsOneWidget);
    expect(store.searchHistory.first, '海贼王');
    expect(find.text('搜索历史'), findsNothing);

    // 清除搜索回到发现
    await tester.tap(find.text('清除搜索'));
    await tester.pumpAndSettle();
    expect(find.text('中文热门'), findsOneWidget);
    expect(find.text('搜索历史'), findsOneWidget);

    // 切到「作者名」搜索：输入框提示变化，提交按作者搜索
    await tester.tap(find.byKey(const ValueKey('search-type-author')));
    await tester.pumpAndSettle();
    expect(find.text('搜索作者名'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '作者甲');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(fake.lastSearch, '作者甲');
    expect(fake.lastSearchType, SearchType.author);
    expect(find.text('作者搜索结果'), findsOneWidget);
    expect(find.text('作者作品：作者甲'), findsOneWidget);
    expect(store.searchHistory.first, '作者甲');

    // 已有搜索词时切回「作品名」立刻按作品名重搜
    await tester.tap(find.byKey(const ValueKey('search-type-title')));
    await tester.pumpAndSettle();
    expect(fake.lastSearch, '作者甲');
    expect(fake.lastSearchType, SearchType.title);
    expect(find.text('搜索结果'), findsOneWidget);
    expect(find.text('搜索：作者甲'), findsOneWidget);

    await tester.tap(find.text('清除搜索'));
    await tester.pumpAndSettle();

    // 新搜索词（作品名）写入历史
    await tester.enterText(find.byType(TextField), '新搜索词');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(fake.lastSearch, '新搜索词');
    expect(fake.lastSearchType, SearchType.title);
    expect(store.searchHistory.first, '新搜索词');
    await tester.tap(find.text('清除搜索'));
    await tester.pumpAndSettle();
    // 之前已展开过历史，返回发现页直接能看到历史词
    expect(find.text('新搜索词'), findsOneWidget);

    // 点标签触发筛选浏览，推荐区与搜索历史隐藏
    await tester.tap(find.byKey(const ValueKey('filter-theme-aiqing')));
    await tester.pumpAndSettle();
    expect(fake.lastBrowse, {'ordering': 'popular', 'theme': 'aiqing'});
    expect(find.text('筛选结果'), findsOneWidget);
    expect(find.text('筛选结果漫画 aiqing'), findsOneWidget);
    expect(find.text('换一批'), findsNothing);
    expect(find.text('重置'), findsOneWidget);

    // 重置筛选恢复热门与推荐
    await tester.tap(find.text('重置'));
    await tester.pumpAndSettle();
    expect(find.text('中文热门'), findsOneWidget);
    expect(find.text('热门一'), findsOneWidget);
    expect(find.text('换一批'), findsOneWidget);
  });

  testWidgets('排行页：男频/女频 × 日/周/月/总面板、竖排列表与升降标识', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = LocalStore(MemoryKeyValueStore());
    await tester.pumpWidget(MaterialApp(
      theme: buildMangaKuTheme(dark: true),
      home: Scaffold(body: RankPage(store: store)),
    ));
    await tester.pumpAndSettle();

    // 顶部面板：受众分栏 + 四种周期榜单
    expect(find.text('漫画排行榜(男频)'), findsOneWidget);
    expect(find.text('漫画排行榜(女频)'), findsOneWidget);
    expect(find.text('日榜(上升最快)'), findsOneWidget);
    expect(find.text('周榜(最近7天)'), findsOneWidget);
    expect(find.text('月榜(最近30天)'), findsOneWidget);
    expect(find.text('总榜单'), findsOneWidget);
    expect(find.text('榜单列表'), findsOneWidget);

    // 默认男频日榜；竖排列表展示名次/作者/热度/升降
    expect(fake.lastRankBoard, RankBoard.maleDay);
    expect(find.text('日榜作品一'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('作者：作者甲'), findsOneWidget);
    expect(find.text('作者：竹村洋平 等2位'), findsOneWidget);
    expect(find.text('1903.7W'), findsOneWidget);
    expect(find.text('7996.2W'), findsOneWidget);
    expect(find.text('上升'), findsOneWidget);
    expect(find.text('下降'), findsOneWidget);
    expect(find.text('持平'), findsOneWidget);

    // 切换周期：男频周榜
    await tester.tap(find.byKey(const ValueKey('rank-board-maleWeek')));
    await tester.pumpAndSettle();
    expect(fake.lastRankBoard, RankBoard.maleWeek);
    expect(find.text('周榜作品一'), findsOneWidget);

    // 切换受众：保持周榜 → 女频周榜
    await tester.tap(find.byKey(const ValueKey('rank-audience-female')));
    await tester.pumpAndSettle();
    expect(fake.lastRankBoard, RankBoard.femaleWeek);
    expect(find.text('周榜作品一'), findsOneWidget);

    // 女频总榜单
    await tester.tap(find.byKey(const ValueKey('rank-board-femaleTotal')));
    await tester.pumpAndSettle();
    expect(fake.lastRankBoard, RankBoard.femaleTotal);
    expect(find.text('总榜单作品一'), findsOneWidget);

    // 切回男频：保持总榜单 → 男频总榜单
    await tester.tap(find.byKey(const ValueKey('rank-audience-male')));
    await tester.pumpAndSettle();
    expect(fake.lastRankBoard, RankBoard.maleTotal);
    expect(find.text('总榜单作品一'), findsOneWidget);
  });

  testWidgets('发现页：标签搜索支持多选标签并提交组合搜索', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = LocalStore(MemoryKeyValueStore());
    await tester.pumpWidget(MaterialApp(
      theme: buildMangaKuTheme(dark: true),
      home: Scaffold(body: DiscoverPage(store: store)),
    ));
    await tester.pumpAndSettle();

    // 搜索方式新增「标签」
    expect(find.byKey(const ValueKey('search-type-tag')), findsOneWidget);
    expect(find.text('标签'), findsOneWidget);

    // 切到标签搜索：主搜索框隐藏，显示可多选的标签面板与手动输入标签框
    await tester.tap(find.byKey(const ValueKey('search-type-tag')));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byKey(const ValueKey('tag-search-input')), findsOneWidget);
    expect(find.text('标签搜索（可多选，取交集）'), findsOneWidget);
    expect(find.byKey(const ValueKey('tag-search-aiqing')), findsOneWidget);
    expect(find.byKey(const ValueKey('tag-search-qihuan')), findsOneWidget);
    // 未选标签且未输入时搜索按钮禁用
    expect(
      tester.widget<FilledButton>(find.byKey(const ValueKey('tag-search-submit'))).onPressed,
      isNull,
    );

    // 选两个标签 → 摘要显示已选，搜索按钮可用
    await tester.tap(find.byKey(const ValueKey('tag-search-aiqing')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tag-search-qihuan')));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 个标签：恋爱、奇幻'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tag-search-submit')));
    await tester.pumpAndSettle();
    expect(fake.lastTags, ['恋爱', '奇幻']);
    expect(find.text('标签搜索结果'), findsOneWidget);
    expect(find.text('标签结果：恋爱+奇幻'), findsOneWidget);
    // 搜索时隐藏推荐与筛选
    expect(find.text('换一批'), findsNothing);
    expect(find.text('筛选'), findsNothing);

    // 清除搜索：回到发现页并清空已选标签
    await tester.tap(find.text('清除搜索'));
    await tester.pumpAndSettle();
    expect(find.text('中文热门'), findsOneWidget);
    expect(find.text('推荐'), findsOneWidget);
    expect(find.text('选择 1 个或多个标签，也可手动输入标签，点右侧按钮精准搜索'), findsOneWidget);
  });

  testWidgets('发现页：标签搜索支持手动输入标签并与已选标签一起取交集', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = LocalStore(MemoryKeyValueStore());
    await tester.pumpWidget(MaterialApp(
      theme: buildMangaKuTheme(dark: true),
      home: Scaffold(body: DiscoverPage(store: store)),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('search-type-tag')));
    await tester.pumpAndSettle();

    // 只输入文字、尚未添加标签时，搜索按钮已可用
    await tester.enterText(find.byKey(const ValueKey('tag-search-input')), '冒险 校园');
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byKey(const ValueKey('tag-search-submit'))).onPressed,
      isNotNull,
    );

    // 点「添加」把输入按空格拆成两个标签，并显示为手动输入的标签
    await tester.tap(find.byKey(const ValueKey('tag-search-add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tag-search-manual-冒险')), findsOneWidget);
    expect(find.byKey(const ValueKey('tag-search-manual-校园')), findsOneWidget);
    expect(find.text('已选 2 个标签：冒险、校园'), findsOneWidget);

    // 点手动标签可单独移除
    await tester.tap(find.byKey(const ValueKey('tag-search-manual-校园')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tag-search-manual-校园')), findsNothing);
    expect(find.text('已选 1 个标签：冒险'), findsOneWidget);

    // 选择已提供的标签「恋爱」，与手动输入的标签共存
    await tester.tap(find.byKey(const ValueKey('tag-search-aiqing')));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 个标签：冒险、恋爱'), findsOneWidget);

    // 输入繁体 / 逗号分隔的标签并回车：命中已提供标签时按标准名合并去重，
    // 新标签加入手动输入列表
    await tester.enterText(
      find.byKey(const ValueKey('tag-search-input')),
      '戀愛，奇幻,aiqing 校园',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('已选 4 个标签：冒险、恋爱、奇幻、校园'), findsOneWidget);
    expect(find.byKey(const ValueKey('tag-search-manual-恋爱')), findsNothing);
    expect(find.byKey(const ValueKey('tag-search-manual-奇幻')), findsNothing);
    expect(find.byKey(const ValueKey('tag-search-manual-校园')), findsOneWidget);

    // 提交：选中的标签与手动输入的标签一起按交集搜索
    await tester.tap(find.byKey(const ValueKey('tag-search-submit')));
    await tester.pumpAndSettle();
    expect(fake.lastTags, ['冒险', '恋爱', '奇幻', '校园']);
    expect(find.text('标签结果：冒险+恋爱+奇幻+校园'), findsOneWidget);

    // 「清空已选」同时清空选择与手动输入内容
    await tester.enterText(find.byKey(const ValueKey('tag-search-input')), '热血');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tag-search-clear')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tag-search-clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tag-search-manual-冒险')), findsNothing);
    expect(find.text('选择 1 个或多个标签，也可手动输入标签，点右侧按钮精准搜索'), findsOneWidget);
  });
}
