import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/data/source_registry.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/models.dart';
import 'package:mangaku/ui/detail_page.dart';
import 'package:mangaku/ui/shelf_3d.dart';
import 'package:mangaku/ui/shelf_page.dart';
import 'package:mangaku/ui/theme.dart';

class _NewChapterSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_new',
    name: '新章节测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  final Map<String, List<Chapter>> chapterMap = {};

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
      ChapterList(items: chapterMap[comic.pw] ?? const []);

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => const [];
}

void main() {
  late _NewChapterSource fake;

  setUp(() {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    fake = _NewChapterSource();
    SourceRegistry.instance.setTestSource(fake);
  });

  tearDown(() {
    SourceRegistry.instance.resetForTest();
  });

  group('Comic 加入基准与「有新章节」判定', () {
    test('加入书架时的最新话作为基准，之后出现新章节才算且读掉最新话后消失', () {
      const base = Comic(pw: 'p1', name: '作品');
      expect(base.hasNewChapters(null), isFalse);

      // 加入书架时最新话为第3话：基准 = 第3话
      final c = base
          .withLatestChapter(cid: 'c3', chapterName: '第3话')
          .withAddedLatest(cid: 'c3', chapterName: '第3话');
      expect(c.hasLatestChapter, isTrue);
      expect(c.hasAddedLatest, isTrue);
      expect(c.toJson()['latestChapterCid'], 'c3');
      expect(c.toJson()['latestChapterName'], '第3话');
      expect(c.toJson()['addedLatestCid'], 'c3');
      expect(c.toJson()['addedLatestName'], '第3话');
      final restored = Comic.fromJson(c.toJson());
      expect(restored.latestChapterCid, 'c3');
      expect(restored.latestChapterName, '第3话');
      expect(restored.addedLatestCid, 'c3');
      expect(restored.addedLatestName, '第3话');

      // 最新话仍是加入时的第3话（哪怕没读过）：不算有新章节
      expect(c.hasNewChapters(null), isFalse);
      expect(
        c.hasNewChapters(
          const Progress(cid: 'c1', page: 0, chapterName: '第1话'),
        ),
        isFalse,
      );

      // 加入后更新到第4话：没读过 → 有新章节
      final updated = c.withLatestChapter(cid: 'c4', chapterName: '第4话');
      expect(updated.hasNewChapters(null), isTrue);
      expect(
        updated.hasNewChapters(
          const Progress(cid: 'c1', page: 0, chapterName: '第1话'),
        ),
        isTrue,
      );
      expect(
        updated.hasNewChapters(
          const Progress(cid: 'c3', page: 0, chapterName: '第3话'),
        ),
        isTrue,
      );
      // 读到最新第4话（按 cid）：消失
      expect(
        updated.hasNewChapters(
          const Progress(cid: 'c4', page: 2, chapterName: '第4话'),
        ),
        isFalse,
      );
      // 数据源迁移后 cid 变了：按章节名兜底也视为读过最新话
      expect(
        updated.hasNewChapters(
          const Progress(cid: 'old', page: 0, chapterName: '第4话'),
        ),
        isFalse,
      );
      // 再更新第5话：重新出现
      expect(
        updated
            .withLatestChapter(cid: 'c5', chapterName: '第5话')
            .hasNewChapters(
              const Progress(cid: 'c4', page: 0, chapterName: '第4话'),
            ),
        isTrue,
      );
      // 迁移后章节 id 变了但名称仍是加入时的基准：不算新章节
      expect(
        c
            .withLatestChapter(cid: 'c3-new', chapterName: '第3话')
            .hasNewChapters(null),
        isFalse,
      );

      // 内容相同返回自身
      expect(
        identical(c.withLatestChapter(cid: 'c3', chapterName: '第3话'), c),
        isTrue,
      );
      expect(
        identical(c.withAddedLatest(cid: 'c3', chapterName: '第3话'), c),
        isTrue,
      );

      // withDetail / withSource 保留最新话与加入基准
      final withDetail = c.withDetail(
        const ComicDetail(status: '连载中', tags: ['校园']),
      );
      expect(withDetail.latestChapterCid, 'c3');
      expect(withDetail.addedLatestCid, 'c3');
      expect(withDetail.withSource('s2').latestChapterName, '第3话');
      expect(withDetail.withSource('s2').addedLatestName, '第3话');
    });

    test('toggleShelf 以加入时的最新话为基准，updateShelfComic 保留基准并持久化', () {
      final kv = MemoryKeyValueStore();
      final store = LocalStore(kv);
      final added = const Comic(
        pw: 'p1',
        name: '作品',
        sourceId: 's1',
        latestChapterCid: 'c2',
        latestChapterName: '第2话',
      );
      store.toggleShelf(added);
      // 加入即写入基准，未读过也不算「有新章节」
      expect(store.shelf.single.addedLatestCid, 'c2');
      expect(store.shelf.single.addedLatestName, '第2话');
      expect(store.shelf.single.hasNewChapters(null), isFalse);

      // 加入后目录刷新出第3话：基准保持第2话，出现新章节
      final latest = store.shelf.single.withLatestChapter(
        cid: 'c3',
        chapterName: '第3话',
      );
      expect(store.updateShelfComic(latest), isTrue);
      expect(store.shelf.single.latestChapterCid, 'c3');
      expect(store.shelf.single.latestChapterName, '第3话');
      expect(store.shelf.single.addedLatestName, '第2话');
      expect(store.shelf.single.hasNewChapters(null), isTrue);

      // 重启后基准与最新话仍在
      final reopened = LocalStore(kv);
      expect(reopened.shelf.single.latestChapterName, '第3话');
      expect(reopened.shelf.single.addedLatestName, '第2话');

      // 不带最新话的更新（如补连载状态）不会清掉已记录的最新话或基准
      expect(
        store.updateShelfComic(
          const Comic(pw: 'p1', name: '作品', sourceId: 's1', status: '连载中'),
        ),
        isTrue,
      );
      expect(store.shelf.single.latestChapterCid, 'c3');
      expect(store.shelf.single.addedLatestCid, 'c2');
      expect(store.shelf.single.status, '连载中');
      // 内容不变时不再通知
      expect(store.updateShelfComic(store.shelf.single), isFalse);
    });

    test('旧书架数据没有基准时，首次同步最新话补写基准，不误报新章节', () {
      final kv = MemoryKeyValueStore();
      // 模拟升级前保存的书架：只有最新话快照，没有加入基准
      kv.setString(
        'shelf',
        '[{"pw":"p1","name":"作品","sourceId":"s1","latestChapterCid":"c2","latestChapterName":"第2话"}]',
      );
      final store = LocalStore(kv);
      expect(store.shelf.single.hasAddedLatest, isFalse);
      expect(store.shelf.single.hasNewChapters(null), isFalse);

      // 状态更新不携带最新话：用已有最新话补基准
      expect(
        store.updateShelfComic(
          const Comic(pw: 'p1', name: '作品', sourceId: 's1', status: '连载中'),
        ),
        isTrue,
      );
      expect(store.shelf.single.addedLatestCid, 'c2');
      expect(store.shelf.single.addedLatestName, '第2话');
      expect(store.shelf.single.hasNewChapters(null), isFalse);

      // 之后再更新到第3话才算有新章节
      expect(
        store.updateShelfComic(
          store.shelf.single.withLatestChapter(cid: 'c3', chapterName: '第3话'),
        ),
        isTrue,
      );
      expect(store.shelf.single.hasNewChapters(null), isTrue);
    });
  });

  testWidgets('书架「有新章节」筛选：加入后更新的章节才显示，读最新话后消失', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    // 倒序加入让书架顺序为 甲、乙、丙（toggleShelf 头插）
    // 甲加入时最新话为第2话（基准），之后更新了第3话 → 有新章节
    store.toggleShelf(
      const Comic(
        pw: 'a',
        name: '甲作品',
        sourceId: 'fake_new',
        sourceName: '新章节测试源',
        latestChapterCid: 'a2',
        latestChapterName: '第2话',
      ),
    );
    // 乙加入时最新话就是第2话，没有更新 → 不算有新章节
    store.toggleShelf(
      const Comic(
        pw: 'b',
        name: '乙作品',
        sourceId: 'fake_new',
        sourceName: '新章节测试源',
        latestChapterCid: 'b2',
        latestChapterName: '第2话',
      ),
    );
    // 丙加入时还没有最新话快照：首次同步记录基准，不算有新章节
    store.toggleShelf(
      const Comic(
        pw: 'c',
        name: '丙作品',
        sourceId: 'fake_new',
        sourceName: '新章节测试源',
      ),
    );
    fake.chapterMap['a'] = const [
      Chapter(cid: 'a1', name: '第1话'),
      Chapter(cid: 'a2', name: '第2话'),
      Chapter(cid: 'a3', name: '第3话'),
    ];
    fake.chapterMap['b'] = const [
      Chapter(cid: 'b1', name: '第1话'),
      Chapter(cid: 'b2', name: '第2话'),
    ];
    fake.chapterMap['c'] = const [Chapter(cid: 'c1', name: '第1话')];
    // 甲读到第1话；乙已读到最新第2话；丙未读
    store.saveProgress(
      'a',
      sourceId: 'fake_new',
      cid: 'a1',
      chapterName: '第1话',
      page: 0,
    );
    store.saveProgress(
      'b',
      sourceId: 'fake_new',
      cid: 'b2',
      chapterName: '第2话',
      page: 0,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: Scaffold(body: ShelfPage(store: store)),
      ),
    );
    await tester.pumpAndSettle();

    // 进入书架后自动刷新每个作品的最新话快照
    String latestOf(String pw) =>
        store.shelf.firstWhere((c) => c.pw == pw).latestChapterName;
    expect(latestOf('a'), '第3话');
    expect(latestOf('b'), '第2话');
    expect(latestOf('c'), '第1话');
    // 丙首次同步补写基准，不算新章节
    expect(store.shelf.firstWhere((c) => c.pw == 'c').addedLatestName, '第1话');

    // 「有新章节」按钮插在「在读」和「连载中」之间
    final readingX = tester
        .getTopLeft(find.byKey(const ValueKey('shelf-filter-reading')))
        .dx;
    final newX = tester
        .getTopLeft(find.byKey(const ValueKey('shelf-filter-new')))
        .dx;
    final ongoingX = tester
        .getTopLeft(find.byKey(const ValueKey('shelf-filter-ongoing')))
        .dx;
    expect(readingX < newX && newX < ongoingX, isTrue);
    expect(find.text('有新章节 (1)'), findsOneWidget);

    // 点击后只显示加入后更新过章节的作品（甲）
    await tester.tap(find.byKey(const ValueKey('shelf-filter-new')));
    await tester.pumpAndSettle();
    final stage = tester.widget<Shelf3dStage>(find.byType(Shelf3dStage));
    expect(stage.items.map((b) => b.comic.pw).toList(), ['a']);

    // 切到列表视图：只列出甲，且甲带角标，乙 / 丙没有
    await tester.tap(find.byKey(const ValueKey('shelf-view-list')));
    await tester.pumpAndSettle();
    expect(find.textContaining('甲作品'), findsOneWidget);
    expect(find.textContaining('乙作品'), findsNothing);
    expect(find.textContaining('丙作品'), findsNothing);
    expect(find.byKey(const ValueKey('shelf-new-badge-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('shelf-new-badge-b')), findsNothing);
    expect(find.byKey(const ValueKey('shelf-new-badge-c')), findsNothing);
    expect(find.text('有新章节'), findsWidgets);

    // 甲读了第2话（还不是最新话）：仍算有新章节
    store.saveProgress(
      'a',
      sourceId: 'fake_new',
      cid: 'a2',
      chapterName: '第2话',
      page: 0,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('甲作品'), findsOneWidget);
    expect(find.text('有新章节 (1)'), findsOneWidget);

    // 甲读了最新第3话：有新章节消失，空态提示
    store.saveProgress(
      'a',
      sourceId: 'fake_new',
      cid: 'a3',
      chapterName: '第3话',
      page: 1,
    );
    await tester.pumpAndSettle();
    expect(find.text('有新章节'), findsOneWidget);
    expect(find.textContaining('甲作品'), findsNothing);
    expect(find.byKey(const ValueKey('shelf-new-badge-a')), findsNothing);
    expect(find.textContaining('没有符合「有新章节」条件'), findsOneWidget);
  });

  testWidgets('详情页显示最新章节，加入书架时一并保存并同步', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    fake.chapterMap['x1'] = const [
      Chapter(cid: 'x1', name: '第01话'),
      Chapter(cid: 'x2', name: '第02话'),
      Chapter(cid: 'x3', name: '第03话'),
    ];
    final store = LocalStore(MemoryKeyValueStore());

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: DetailPage(
          comic: const Comic(pw: 'x1', name: '测试作品'),
          store: store,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 详情页头部显示最新章节（目录最后一话）
    expect(find.byKey(const ValueKey('detail-latest-chapter')), findsOneWidget);
    expect(find.text('最新章节：第03话'), findsOneWidget);
    // 章节列表仍完整展示
    expect(find.text('第01话'), findsOneWidget);
    expect(find.text('第02话'), findsOneWidget);
    expect(find.text('第03话'), findsOneWidget);

    // 加入书架：以当时的最新话（第03话）为基准，此时还不算有新章节
    await tester.tap(find.text('加入书架'));
    await tester.pumpAndSettle();
    final saved = store.shelf.single;
    expect(saved.latestChapterCid, 'x3');
    expect(saved.latestChapterName, '第03话');
    expect(saved.addedLatestCid, 'x3');
    expect(saved.addedLatestName, '第03话');
    expect(saved.hasNewChapters(null), isFalse);

    // 已在书架的作品再次打开详情：最新章节同步回书架记录
    fake.chapterMap['x1'] = const [
      Chapter(cid: 'x1', name: '第01话'),
      Chapter(cid: 'x2', name: '第02话'),
      Chapter(cid: 'x3', name: '第03话'),
      Chapter(cid: 'x4', name: '第04话'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: DetailPage(
          key: const ValueKey('detail-reopen'),
          comic: saved,
          store: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('最新章节：第04话'), findsOneWidget);
    expect(store.shelf.single.latestChapterCid, 'x4');
    expect(store.shelf.single.latestChapterName, '第04话');
    // 加入后更新了新章节：基准仍是加入时的第03话 → 有新章节
    expect(store.shelf.single.addedLatestName, '第03话');
    expect(store.shelf.single.hasNewChapters(null), isTrue);
  });
}
