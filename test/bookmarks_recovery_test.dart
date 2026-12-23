import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/data/source_registry.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/models.dart';
import 'package:mangaku/ui/bookmarks_page.dart';
import 'package:mangaku/ui/detail_page.dart';
import 'package:mangaku/ui/reader_page.dart';
import 'package:mangaku/ui/theme.dart';

class _RecoverySource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_recover',
    name: '书签找回测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  List<Chapter> defaultChapters = const [
    Chapter(cid: 'ch1', name: '第1话'),
    Chapter(cid: 'ch2', name: '第2话'),
    Chapter(cid: 'ch3', name: '第3话'),
  ];
  final Map<String, List<Chapter>> groupChapters = {};
  final Map<String, String> groupNames = {};
  int pageCount = 3;
  bool failDefault = false;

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
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async {
    final key = group.trim();
    if (key.isEmpty || key == 'all') {
      if (failDefault) throw const SourceException('网络错误');
      return ChapterList(
        items: defaultChapters,
        groups: [
          ChapterGroup(key: 'all', name: '全部', count: defaultChapters.length),
          for (final e in groupChapters.entries)
            ChapterGroup(
              key: e.key,
              name: groupNames[e.key] ?? e.key,
              count: e.value.length,
            ),
        ],
        activeGroup: 'all',
      );
    }
    return ChapterList(
      items: groupChapters[key] ?? const [],
      groups: [
        ChapterGroup(key: 'all', name: '全部', count: defaultChapters.length),
        for (final e in groupChapters.entries)
          ChapterGroup(
            key: e.key,
            name: groupNames[e.key] ?? e.key,
            count: e.value.length,
          ),
      ],
      activeGroup: key,
    );
  }

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => [
    for (var i = 0; i < pageCount; i++) PageImage(index: i, url: ''),
  ];
}

const _comic = Comic(
  pw: 'c1',
  name: '测试漫画',
  author: '作者甲',
  sourceId: 'fake_recover',
  sourceName: '书签找回测试源',
);

Future<void> _pumpBookmarks(WidgetTester tester, LocalStore store) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildMangaKuTheme(dark: true),
      home: BookmarksPage(store: store),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  late _RecoverySource fake;

  setUp(() {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    fake = _RecoverySource();
    SourceRegistry.instance.setTestSource(fake);
  });

  tearDown(() {
    SourceRegistry.instance.resetForTest();
  });

  group('Bookmark 失效标记与改绑', () {
    test('失效标记与改绑持久化，重新打开书签页后保留', () {
      final kv = MemoryKeyValueStore();
      final store = LocalStore(kv);
      final b = store.addBookmark(
        name: '名场面',
        comic: _comic,
        chapter: const Chapter(cid: 'old2', name: '第2话'),
        page: 3,
      );
      expect(b.invalid, isFalse);
      expect(Bookmark.fromJson(b.toJson())!.invalid, isFalse);

      expect(store.setBookmarkInvalid(b.id, true), isTrue);
      expect(store.bookmarks.single.invalid, isTrue);
      expect(LocalStore(kv).bookmarks.single.invalid, isTrue);
      // 重复设置不通知
      expect(store.setBookmarkInvalid(b.id, true), isFalse);

      // 改绑章节 / 页码并清除失效标记
      expect(
        store.rebindBookmark(
          b.id,
          chapter: const Chapter(cid: 'new2', name: '第2话'),
          page: 1,
        ),
        isTrue,
      );
      final bound = LocalStore(kv).bookmarks.single;
      expect(bound.chapter.cid, 'new2');
      expect(bound.page, 1);
      expect(bound.invalid, isFalse);
      // 内容没变化时返回 false
      expect(
        store.rebindBookmark(
          b.id,
          chapter: const Chapter(cid: 'new2', name: '第2话'),
          page: 1,
        ),
        isFalse,
      );
    });
  });

  group('书签打开时找回章节', () {
    testWidgets('「全部」目录按 cid 命中：正常打开并清除失效标记', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = LocalStore(MemoryKeyValueStore());
      final b = store.addBookmark(
        name: '第二话',
        comic: _comic,
        chapter: const Chapter(cid: 'ch2', name: '第2话'),
        page: 1,
      );
      store.setBookmarkInvalid(b.id, true);
      await _pumpBookmarks(tester, store);
      expect(
        find.byKey(ValueKey('bookmark-invalid-tag-${b.id}')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(ValueKey('bookmark-item-${b.id}')));
      await tester.pumpAndSettle();
      expect(find.byType(ReaderPage), findsOneWidget);
      expect(store.bookmarks.single.invalid, isFalse);
      expect(store.bookmarks.single.chapter.cid, 'ch2');
      expect(store.progress('c1', sourceId: 'fake_recover')!.page, 1);

      // 返回书签页：失效标签消失
      await _pumpBookmarks(tester, store);
      expect(
        find.byKey(ValueKey('bookmark-invalid-tag-${b.id}')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('cid 找不到按名称唯一匹配改绑章节，并把超出页数截到最后一页', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // 第2话下架后重新上架，cid 变了但名称相同，页数变为 2 页
      fake.defaultChapters = const [
        Chapter(cid: 'ch1', name: '第1话'),
        Chapter(cid: 'ch2-new', name: '第2话', pages: 2),
        Chapter(cid: 'ch3', name: '第3话'),
      ];
      fake.pageCount = 2;
      final store = LocalStore(MemoryKeyValueStore());
      final b = store.addBookmark(
        name: '旧位置',
        comic: _comic,
        chapter: const Chapter(cid: 'ch2-old', name: '第2话'),
        page: 5,
      );
      await _pumpBookmarks(tester, store);
      await tester.tap(find.byKey(ValueKey('bookmark-item-${b.id}')));
      await tester.pumpAndSettle();

      expect(find.byType(ReaderPage), findsOneWidget);
      final bound = store.bookmarks.single;
      expect(bound.chapter.cid, 'ch2-new');
      expect(bound.chapter.name, '第2话');
      expect(bound.page, 1);
      expect(bound.invalid, isFalse);
      expect(store.progress('c1', sourceId: 'fake_recover')!.page, 1);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('章节被挪到其他分组：在其他分组找回并打开，不清除「全部」提醒', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      fake.pageCount = 1;
      fake.defaultChapters = const [
        Chapter(cid: 'ch1', name: '第1话'),
        Chapter(cid: 'ch2', name: '第2话'),
        Chapter(cid: 'ch3', name: '第3话'),
      ];
      fake.groupNames['tankobon'] = '单行本';
      fake.groupChapters['tankobon'] = const [
        Chapter(cid: 'sub1', name: '单行本 第1卷'),
        Chapter(cid: 'sub2', name: '单行本 第2卷'),
      ];
      final store = LocalStore(MemoryKeyValueStore());
      // 书架：加入时第1话，全部更新到第3话 → 有新章节
      store.toggleShelf(
        const Comic(
          pw: 'c1',
          name: '测试漫画',
          author: '作者甲',
          sourceId: 'fake_recover',
          sourceName: '书签找回测试源',
          latestChapterCid: 'ch1',
          latestChapterName: '第1话',
          latestChapterCount: 1,
        ),
      );
      store.updateShelfComic(
        store.shelf.single.withLatestChapter(
          cid: 'ch3',
          chapterName: '第3话',
          chapterCount: 3,
        ),
        catalog: fake.defaultChapters,
      );
      expect(store.shelf.single.hasNewChapters, isTrue);

      final b = store.addBookmark(
        name: '单行本第二卷',
        comic: _comic,
        chapter: const Chapter(cid: 'sub2', name: '单行本 第2卷'),
        page: 0,
      );
      await _pumpBookmarks(tester, store);
      await tester.tap(find.byKey(ValueKey('bookmark-item-${b.id}')));
      await tester.pumpAndSettle();

      expect(find.byType(ReaderPage), findsOneWidget);
      expect(store.bookmarks.single.chapter.cid, 'sub2');
      expect(store.bookmarks.single.invalid, isFalse);
      // 子分组阅读不清除「全部」提醒，也不改写书架快照
      expect(store.shelf.single.latestChapterCid, 'ch3');
      expect(store.shelf.single.hasNewChapters, isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('确实找不回：弹出居中小窗并标记失效，取消后列表显示「章节已下架」', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      fake.defaultChapters = const [Chapter(cid: 'ch1', name: '第1话')];
      final store = LocalStore(MemoryKeyValueStore());
      final b = store.addBookmark(
        name: '已下架章节',
        comic: _comic,
        chapter: const Chapter(cid: 'gone', name: '第9话'),
        page: 0,
      );
      await _pumpBookmarks(tester, store);
      await tester.tap(find.byKey(ValueKey('bookmark-item-${b.id}')));
      await tester.pumpAndSettle();

      final dialog = find.byKey(const ValueKey('bookmark-invalid-dialog'));
      expect(dialog, findsOneWidget);
      expect(find.text('该章节可能已下架或暂不可用'), findsOneWidget);
      expect(find.text('去详情页'), findsOneWidget);
      expect(find.text('移除书签'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      expect(store.bookmarks.single.invalid, isTrue);
      // 居中显示
      final viewSize = tester.view.physicalSize / tester.view.devicePixelRatio;
      final center = tester.getCenter(dialog);
      expect(center.dx, closeTo(viewSize.width / 2, 1.5));
      expect(center.dy, closeTo(viewSize.height / 2, 1.5));

      // 取消：书签保留、目标不变、标记失效
      await tester.tap(find.byKey(const ValueKey('bookmark-invalid-cancel')));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(store.bookmarks.single.id, b.id);
      expect(store.bookmarks.single.invalid, isTrue);
      expect(
        find.byKey(ValueKey('bookmark-invalid-tag-${b.id}')),
        findsOneWidget,
      );
      expect(find.text('章节已下架'), findsOneWidget);

      // 再点一次选「去详情页」：跳到详情页，书签仍保留
      await tester.tap(find.byKey(ValueKey('bookmark-item-${b.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('bookmark-invalid-detail')));
      await tester.pumpAndSettle();
      expect(find.byType(DetailPage), findsOneWidget);
      expect(store.bookmarks.single.invalid, isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('找不到时可从弹窗移除书签；网络失败只提示不标记失效', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      fake.defaultChapters = const [Chapter(cid: 'ch1', name: '第1话')];
      final store = LocalStore(MemoryKeyValueStore());
      final b = store.addBookmark(
        name: '待移除',
        comic: _comic,
        chapter: const Chapter(cid: 'gone', name: '第9话'),
        page: 0,
      );
      await _pumpBookmarks(tester, store);
      await tester.tap(find.byKey(ValueKey('bookmark-item-${b.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('bookmark-invalid-remove')));
      await tester.pumpAndSettle();
      expect(store.bookmarks, isEmpty);
      expect(find.textContaining('还没有书签'), findsOneWidget);

      // 网络失败：不标记失效，只提示加载失败
      fake.failDefault = true;
      final b2 = store.addBookmark(
        name: '网络书签',
        comic: _comic,
        chapter: const Chapter(cid: 'ch1', name: '第1话'),
        page: 0,
      );
      await _pumpBookmarks(tester, store);
      await tester.tap(find.byKey(ValueKey('bookmark-item-${b2.id}')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('bookmark-invalid-dialog')),
        findsNothing,
      );
      expect(store.bookmarks.single.invalid, isFalse);
      expect(find.textContaining('加载目录失败'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
}
