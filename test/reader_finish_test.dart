import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/reader_prefs.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/data/source_registry.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/models.dart';
import 'package:mangaku/ui/reader_page.dart';

class _FinishSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_finish',
    name: '完结测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  List<Chapter> chapterList = const [
    Chapter(cid: 'ch1', name: '第1话'),
    Chapter(cid: 'ch2', name: '第2话'),
    Chapter(cid: 'ch3', name: '第3话'),
  ];
  int pageCount = 3;
  String group = '';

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
  Future<ComicDetail?> detail(Comic comic) async =>
      const ComicDetail(status: '连载中');

  @override
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async =>
      ChapterList(items: chapterList, activeGroup: 'all');

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => [
    for (var i = 0; i < pageCount; i++)
      PageImage(index: i, url: 'https://fake.test/p$i.png'),
  ];
}

LocalStore _storeWithNewChapter() {
  final store = LocalStore(MemoryKeyValueStore());
  store.toggleShelf(
    const Comic(
      pw: 'c1',
      name: '测试漫画',
      sourceId: 'fake_finish',
      sourceName: '完结测试源',
      latestChapterCid: 'ch1',
      latestChapterName: '第1话',
      latestChapterCount: 1,
    ),
  );
  // 「全部」更新到第3话：不在已见集合里 → 有新章节
  store.updateShelfComic(
    store.shelf.single.withLatestChapter(
      cid: 'ch3',
      chapterName: '第3话',
      chapterCount: 3,
    ),
    catalog: const [
      Chapter(cid: 'ch1', name: '第1话'),
      Chapter(cid: 'ch2', name: '第2话'),
      Chapter(cid: 'ch3', name: '第3话'),
    ],
  );
  expect(store.shelf.single.hasNewChapters, isTrue);
  return store;
}

Future<void> _pumpReader(
  WidgetTester tester, {
  required LocalStore store,
  required Chapter chapter,
  required List<Chapter> chapters,
  required ReaderReadingDirection direction,
  bool defaultGroup = true,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  store.updateReaderPrefs((p) => p.copyWith(readingDirection: direction));
  await tester.pumpWidget(
    MaterialApp(
      home: ReaderPage(
        key: ValueKey('reader-${chapter.cid}-${defaultGroup ? 'all' : 'sub'}'),
        comic: store.shelf.single,
        chapter: chapter,
        chapterIndex: chapters.indexWhere((c) => c.cid == chapter.cid),
        chapters: chapters,
        startPage: 0,
        store: store,
        defaultGroup: defaultGroup,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _seekLastPage(WidgetTester tester, int pageCount) async {
  final slider = find.byKey(const ValueKey('reader-page-slider'));
  expect(slider, findsOneWidget);
  tester.widget<Slider>(slider).onChanged!((pageCount - 1).toDouble());
  await tester.pumpAndSettle();
}

void main() {
  late _FinishSource fake;

  setUp(() {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    fake = _FinishSource();
    SourceRegistry.instance.setTestSource(fake);
  });

  tearDown(() {
    SourceRegistry.instance.resetForTest();
  });

  testWidgets('分页模式：读完旧章 / 只到中间不清除，看到最新话最后一页才清除', (tester) async {
    final store = _storeWithNewChapter();
    const chapters = [
      Chapter(cid: 'ch1', name: '第1话'),
      Chapter(cid: 'ch2', name: '第2话'),
      Chapter(cid: 'ch3', name: '第3话'),
    ];

    // 打开旧章第2话并翻到最后一页：不清除提醒
    await _pumpReader(
      tester,
      store: store,
      chapter: chapters[1],
      chapters: chapters,
      direction: ReaderReadingDirection.leftToRight,
    );
    await _seekLastPage(tester, 3);
    expect(store.shelf.single.hasNewChapters, isTrue);

    // 打开最新第3话：停在第一页 / 中间页都不清除
    await _pumpReader(
      tester,
      store: store,
      chapter: chapters[2],
      chapters: chapters,
      direction: ReaderReadingDirection.leftToRight,
    );
    expect(store.shelf.single.hasNewChapters, isTrue);
    final slider = find.byKey(const ValueKey('reader-page-slider'));
    tester.widget<Slider>(slider).onChanged!(1);
    await tester.pumpAndSettle();
    expect(store.shelf.single.hasNewChapters, isTrue);

    // 翻到最后一页（第3/3页）：记入已见集合，提醒消失
    tester.widget<Slider>(slider).onChanged!(2);
    await tester.pumpAndSettle();
    expect(store.shelf.single.hasNewChapters, isFalse);
    expect(store.shelf.single.seenChapters.any((s) => s.cid == 'ch3'), isTrue);

    // 回看旧章第1话：提醒不会重新出现
    await _pumpReader(
      tester,
      store: store,
      chapter: chapters[0],
      chapters: chapters,
      direction: ReaderReadingDirection.leftToRight,
    );
    await _seekLastPage(tester, 3);
    expect(store.shelf.single.hasNewChapters, isFalse);
  });

  testWidgets('从上到下模式：滚动到最后一页底部才清除；进度条跳到最后一页也算到达', (tester) async {
    // 滚到底部
    var store = _storeWithNewChapter();
    const chapters = [
      Chapter(cid: 'ch1', name: '第1话'),
      Chapter(cid: 'ch2', name: '第2话'),
      Chapter(cid: 'ch3', name: '第3话'),
    ];
    await _pumpReader(
      tester,
      store: store,
      chapter: chapters[2],
      chapters: chapters,
      direction: ReaderReadingDirection.topToBottom,
    );
    expect(store.shelf.single.hasNewChapters, isTrue);
    final scroll = tester.widget<CustomScrollView>(
      find.byType(CustomScrollView),
    );
    final ctrl = scroll.controller!;
    expect(ctrl.position.maxScrollExtent, greaterThan(0));
    ctrl.jumpTo(ctrl.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(store.shelf.single.hasNewChapters, isFalse);

    // 进度条直接跳到最后一页也算到达
    store = _storeWithNewChapter();
    await _pumpReader(
      tester,
      store: store,
      chapter: chapters[2],
      chapters: chapters,
      direction: ReaderReadingDirection.topToBottom,
    );
    expect(store.shelf.single.hasNewChapters, isTrue);
    await _seekLastPage(tester, 3);
    expect(store.shelf.single.hasNewChapters, isFalse);
  });

  testWidgets('只有一页的最新话：打开看到这一页即算看完', (tester) async {
    fake.pageCount = 1;
    final store = _storeWithNewChapter();
    await _pumpReader(
      tester,
      store: store,
      chapter: const Chapter(cid: 'ch3', name: '第3话'),
      chapters: const [
        Chapter(cid: 'ch1', name: '第1话'),
        Chapter(cid: 'ch2', name: '第2话'),
        Chapter(cid: 'ch3', name: '第3话'),
      ],
      direction: ReaderReadingDirection.leftToRight,
    );
    expect(store.shelf.single.hasNewChapters, isFalse);
  });

  testWidgets('其他分组阅读不清除提醒、不刷新书架最新话快照', (tester) async {
    fake.pageCount = 1;
    final store = _storeWithNewChapter();
    // 子分组目录里还有第4话：阅读子分组不应改写书架快照
    const subChapters = [
      Chapter(cid: 's1', name: '单行本 第1卷'),
      Chapter(cid: 's2', name: '单行本 第2卷'),
    ];
    await _pumpReader(
      tester,
      store: store,
      chapter: subChapters.last,
      chapters: subChapters,
      direction: ReaderReadingDirection.leftToRight,
      defaultGroup: false,
    );
    expect(store.shelf.single.latestChapterCid, 'ch3');
    expect(store.shelf.single.latestChapterCount, 3);
    expect(store.shelf.single.hasNewChapters, isTrue);
  });

  testWidgets('阅读途中「全部」又更新：看完旧最新话不清除，必须看完新最新话', (tester) async {
    final store = _storeWithNewChapter();
    const chapters4 = [
      Chapter(cid: 'ch1', name: '第1话'),
      Chapter(cid: 'ch2', name: '第2话'),
      Chapter(cid: 'ch3', name: '第3话'),
      Chapter(cid: 'ch4', name: '第4话'),
    ];
    fake.chapterList = chapters4;
    // 打开第3话时目录已经是第4话：阅读器先刷新书架快照为第4话
    await _pumpReader(
      tester,
      store: store,
      chapter: chapters4[2],
      chapters: chapters4,
      direction: ReaderReadingDirection.leftToRight,
    );
    expect(store.shelf.single.latestChapterCid, 'ch4');
    await _seekLastPage(tester, 3);
    // 看完第3话不能清除第4话的提醒
    expect(store.shelf.single.hasNewChapters, isTrue);

    // 打开第4话并看到最后一页：清除
    await _pumpReader(
      tester,
      store: store,
      chapter: chapters4[3],
      chapters: chapters4,
      direction: ReaderReadingDirection.leftToRight,
    );
    await _seekLastPage(tester, 3);
    expect(store.shelf.single.hasNewChapters, isFalse);
  });
}
