import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/data/source_registry.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/models.dart';
import 'package:mangaku/ui/detail_page.dart';
import 'package:mangaku/ui/shelf_page.dart';
import 'package:mangaku/ui/theme.dart';

class _FakeSwitchSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_shelf',
    name: '阅读测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  final List<Comic> searchResults;
  _FakeSwitchSource({this.searchResults = const []});

  @override
  SourceConfig get config => _cfg;

  @override
  Future<List<Comic>> discover(int offset, int limit, bool onlyChinese) async => const [];

  @override
  Future<List<Comic>> search(String query, int offset, int limit, {SearchType type = SearchType.title}) async =>
      searchResults;

  @override
  Future<List<RankItem>> ranking(RankBoard board, int limit) async => const [];

  @override
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async => const ChapterList(items: [
        Chapter(cid: 'new-ch1', name: '第1话'),
      ]);

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => const [
        PageImage(index: 0),
        PageImage(index: 1),
      ];
}

void main() {
  setUp(() {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
  });

  tearDown(() {
    SourceRegistry.instance.resetForTest();
  });

  group('数据源隔离存储', () {
    test('进度按数据源隔离：同 pw 的两个源互不覆盖，旧版无来源键可回退读取', () {
      final kv = MemoryKeyValueStore();
      final store = LocalStore(kv);
      store.saveProgress('same', sourceId: 'srcA', cid: 'a1', chapterName: 'A第1话', page: 2);
      store.saveProgress('same', sourceId: 'srcB', cid: 'b1', chapterName: 'B第1话', page: 6);

      expect(store.progress('same', sourceId: 'srcA')!.page, 2);
      expect(store.progress('same', sourceId: 'srcA')!.chapterName, 'A第1话');
      expect(store.progress('same', sourceId: 'srcB')!.page, 6);
      expect(store.progress('same', sourceId: 'srcC'), isNull);

      // 持久化后仍相互独立
      final reloaded = LocalStore(kv);
      expect(reloaded.progress('same', sourceId: 'srcA')!.page, 2);
      expect(reloaded.progress('same', sourceId: 'srcB')!.page, 6);

      // 旧版只按 pw 存的进度：任何来源在尚未保存新进度时都能兼容读到
      reloaded.saveProgress('legacy', cid: 'c1', chapterName: '旧第1话', page: 4);
      expect(reloaded.progress('legacy', sourceId: 'srcA')!.page, 4);
      // 新来源写入后，旧无来源键被清掉，避免别的源继续读到
      reloaded.saveProgress('legacy', sourceId: 'srcA', cid: 'c2', chapterName: '新第2话', page: 1);
      expect(reloaded.progress('legacy', sourceId: 'srcA')!.page, 1);
      expect(reloaded.progress('legacy', sourceId: 'srcB'), isNull);
    });

    test('旧数据启动迁移：无来源的书架 / 历史 / 进度归到当前源，已有来源保持不变', () {
      final kv = MemoryKeyValueStore();
      kv.setString(
        'shelf',
        jsonEncode([
          const Comic(pw: 'old', name: '旧书').toJson(),
          const Comic(pw: 'n', name: '新书', sourceId: 'other', sourceName: '别的源').toJson(),
        ]),
      );
      kv.setString(
        'progress',
        jsonEncode({
          'old': {'cid': 'c1', 'page': 3, 'chapterName': '第1话'},
          'other\u0001n': {'cid': 'n1', 'page': 1, 'chapterName': '第2话'},
        }),
      );
      kv.setString(
        'recent_history',
        jsonEncode([
          const RecentEntry(
            comic: Comic(pw: 'old', name: '旧书'),
            chapter: Chapter(cid: 'c1', name: '第1话'),
            page: 3,
            updatedAt: 100,
          ).toJson(),
        ]),
      );

      final store = LocalStore(kv);
      store.migrateLegacySources('srcNow', sourceName: '当前源');
      expect(store.shelf[0].sourceId, 'srcNow');
      expect(store.shelf[0].sourceName, '当前源');
      expect(store.shelf[1].sourceId, 'other');
      expect(store.shelf[1].sourceName, '别的源');
      expect(store.progress('old', sourceId: 'srcNow')!.page, 3);
      expect(store.progress('n', sourceId: 'other')!.page, 1);
      expect(store.recent.single.comic.sourceId, 'srcNow');

      // 已写入持久化，重新打开不重复迁移
      final reopened = LocalStore(kv);
      expect(reopened.shelf[0].sourceId, 'srcNow');
      expect(reopened.progress('old', sourceId: 'srcNow')!.page, 3);
      expect(reopened.recent.single.comic.sourceId, 'srcNow');
    });

    test('迁移作品到新数据源：保持书架位置、搬移进度、更新历史记录', () {
      final store = LocalStore(MemoryKeyValueStore());
      const oldComic = Comic(pw: 'p1', name: '作品一', sourceId: 'old', sourceName: '旧源');
      const other = Comic(pw: 'p2', name: '作品二', sourceId: 'old', sourceName: '旧源');
      store.toggleShelf(oldComic);
      store.toggleShelf(other);
      store.saveProgress('p1', sourceId: 'old', cid: 'c9', chapterName: '第9话', page: 5, comic: oldComic);

      const newComic = Comic(pw: 'p1', name: '作品一', sourceId: 'new', sourceName: '新源');
      expect(store.migrateComic(oldComic, newComic), isTrue);

      expect(store.shelf.map((c) => c.pw).toList(), ['p2', 'p1']);
      expect(store.shelf[1].sourceId, 'new');
      expect(store.shelf[1].sourceName, '新源');
      expect(store.inShelf('p1', sourceId: 'old'), isFalse);
      expect(store.inShelf('p1', sourceId: 'new'), isTrue);
      expect(store.progress('p1', sourceId: 'old'), isNull);
      expect(store.progress('p1', sourceId: 'new')!.page, 5);
      expect(store.recent.single.comic.sourceId, 'new');
      expect(store.recent.single.comic.sourceName, '新源');
      expect(store.recent.single.chapter.name, '第9话');
      expect(store.recent.single.chapter.cid, '');
      expect(store.recent.single.page, 5);

      // 不在书架里的作品迁移不改书架
      expect(
        store.migrateComic(const Comic(pw: 'zz', name: '作品', sourceId: 'old'), const Comic(pw: 'zz', name: '作品', sourceId: 'new')),
        isFalse,
      );
      expect(store.shelf.length, 2);
    });
  });

  testWidgets('书架跨源：仅非当前源显示来源角标，源被删除显示「源已删除」，同 pw 进度互不串', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _FakeSwitchSource();
    SourceRegistry.instance.setTestSource(fake);
    final reg = SourceRegistry.instance;
    final other = reg.entries.firstWhere((e) => e.config.id != fake.id);
    final otherId = other.config.id;
    final otherName = other.config.name;
    expect(otherName, isNot(fake.displayName));

    final store = LocalStore(MemoryKeyValueStore())..shelfView = 'grid';
    store.toggleShelf(const Comic(pw: 'shared', name: '当前源漫画', sourceId: 'fake_shelf', sourceName: '阅读测试源'));
    store.toggleShelf(Comic(pw: 'shared', name: '跨源漫画', sourceId: otherId, sourceName: otherName));
    store.toggleShelf(const Comic(pw: 'gone', name: '失联漫画', sourceId: 'deleted_src', sourceName: '已删除源'));
    store.saveProgress('shared', sourceId: 'fake_shelf', cid: 'c1', chapterName: '第1话', page: 0);
    store.saveProgress('shared', sourceId: otherId, cid: 'c5', chapterName: '第5话', page: 4);

    await tester.pumpWidget(MaterialApp(
      theme: buildMangaKuThemeFor(store.themeId),
      home: Scaffold(body: ShelfPage(store: store)),
    ));
    await tester.pump();

    expect(find.text('当前源漫画'), findsOneWidget);
    expect(find.text('跨源漫画'), findsOneWidget);
    expect(find.text('失联漫画'), findsOneWidget);
    // 同一 pw 在两个源下的进度各自显示
    expect(find.text('读到 第1话'), findsOneWidget);
    expect(find.text('读到 第5话'), findsOneWidget);
    // 跨源角标显示另一个源名；当前源的条目不显示角标
    expect(find.text(otherName), findsOneWidget);
    expect(find.text(fake.displayName), findsNothing);
    // 被删除的来源
    expect(find.text('源已删除'), findsOneWidget);
  });

  testWidgets('详情页：原数据源被删除时展示迁移页，可搜索同名作品迁移并保留进度', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _FakeSwitchSource(searchResults: const [
      Comic(pw: 'new-pw', name: '失联漫画', author: '作者甲'),
    ]);
    SourceRegistry.instance.setTestSource(fake);
    final store = LocalStore(MemoryKeyValueStore());
    const oldComic = Comic(pw: 'old-pw', name: '失联漫画', author: '作者甲', sourceId: 'deleted_src', sourceName: '已删除源');
    store.toggleShelf(oldComic);
    store.saveProgress('old-pw', sourceId: 'deleted_src', cid: 'old-ch1', chapterName: '第1话', page: 3, comic: oldComic);

    await tester.pumpWidget(MaterialApp(
      theme: buildMangaKuThemeFor(store.themeId),
      home: DetailPage(comic: oldComic, store: store),
    ));
    await tester.pumpAndSettle();

    expect(find.text('数据源已删除'), findsOneWidget);
    expect(find.byKey(const ValueKey('missing-source-search')), findsOneWidget);
    expect(find.byKey(const ValueKey('missing-source-same-id')), findsOneWidget);
    expect(find.byKey(const ValueKey('missing-source-remove')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('missing-source-search')));
    await tester.pumpAndSettle();
    expect(find.textContaining('迁移《失联漫画》'), findsOneWidget);
    expect(find.text('失联漫画'), findsWidgets);

    // 点击搜索结果 → 迁移书架条目与进度并打开新源详情
    await tester.tap(find.text('失联漫画').last);
    await tester.pumpAndSettle();

    expect(store.shelf.single.pw, 'new-pw');
    expect(store.shelf.single.sourceId, 'fake_shelf');
    expect(store.shelf.single.sourceName, '阅读测试源');
    expect(store.progress('old-pw', sourceId: 'deleted_src'), isNull);
    expect(store.progress('new-pw', sourceId: 'fake_shelf')!.page, 3);
    expect(store.progress('new-pw', sourceId: 'fake_shelf')!.chapterName, '第1话');
    expect(store.recent.single.comic.sourceId, 'fake_shelf');
    expect(store.recent.single.comic.pw, 'new-pw');
    expect(store.recent.single.chapter.name, '第1话');
    expect(find.text('第1话'), findsWidgets);
  });

  testWidgets('详情页：用相同作品 ID 重新关联到当前数据源并继续阅读', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _FakeSwitchSource();
    SourceRegistry.instance.setTestSource(fake);
    final store = LocalStore(MemoryKeyValueStore());
    const oldComic = Comic(pw: 'same-pw', name: '同 ID 作品', sourceId: 'deleted_src', sourceName: '已删除源');
    store.toggleShelf(oldComic);
    store.saveProgress('same-pw', sourceId: 'deleted_src', cid: 'old-ch1', chapterName: '第1话', page: 2, comic: oldComic);

    await tester.pumpWidget(MaterialApp(
      theme: buildMangaKuThemeFor(store.themeId),
      home: DetailPage(comic: oldComic, store: store),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('missing-source-same-id')));
    await tester.pumpAndSettle();

    expect(store.shelf.single.pw, 'same-pw');
    expect(store.shelf.single.sourceId, 'fake_shelf');
    expect(store.shelf.single.sourceName, '阅读测试源');
    expect(store.progress('same-pw', sourceId: 'fake_shelf')!.page, 2);
    expect(find.text('数据源已删除'), findsNothing);
    expect(find.text('第1话'), findsWidgets);
  });

  testWidgets('详情页：当前源收藏时记录来源，切源后书架条目仍按原源打开', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _FakeSwitchSource();
    SourceRegistry.instance.setTestSource(fake);
    final store = LocalStore(MemoryKeyValueStore());
    const comic = Comic(pw: 'c1', name: '来源记录测试');

    await tester.pumpWidget(MaterialApp(
      theme: buildMangaKuThemeFor(store.themeId),
      home: DetailPage(comic: comic, store: store),
    ));
    await tester.pumpAndSettle();
    expect(find.text('第1话'), findsOneWidget);

    await tester.tap(find.text('加入书架'));
    await tester.pumpAndSettle();
    expect(store.shelf.single.sourceId, 'fake_shelf');
    expect(store.shelf.single.sourceName, '阅读测试源');

    // 切到另一个数据源后，书架里仍保留来源信息且不显示错误
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    for (final c in store.shelf) {
      expect(c.sourceId, 'fake_shelf');
      expect(c.sourceName, '阅读测试源');
    }
  });
}
