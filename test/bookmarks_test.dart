import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/reader_prefs.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/data/source_registry.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/models.dart';
import 'package:mangaku/ui/bookmarks_page.dart';
import 'package:mangaku/ui/detail_page.dart';
import 'package:mangaku/ui/me_page.dart';
import 'package:mangaku/ui/reader_page.dart';
import 'package:mangaku/ui/shelf_3d.dart';
import 'package:mangaku/ui/shelf_3d_geometry.dart';
import 'package:mangaku/ui/shelf_page.dart';
import 'package:mangaku/ui/theme.dart';
import 'package:mangaku/ui/widgets.dart';

class _BookmarkSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_bm',
    name: '书签测试源',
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
  Future<ComicDetail?> detail(Comic comic) async =>
      const ComicDetail(status: '连载中');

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

const _comic = Comic(
  pw: 'c1',
  name: '测试漫画',
  author: '作者甲',
  cover: 'https://fake.test/cover.jpg',
  sourceId: 'fake_bm',
  sourceName: '书签测试源',
);

const _ch2 = Chapter(cid: 'ch2', name: '第2话');

void main() {
  setUp(() {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
  });

  tearDown(() {
    SourceRegistry.instance.resetForTest();
  });

  group('Bookmark 模型与 LocalStore 持久化', () {
    test('新增书签：名字去空白、空名字回退章节名、新书签在最前并持久化', () {
      final kv = MemoryKeyValueStore();
      final store = LocalStore(kv);

      final b1 = store.addBookmark(
        name: ' 名场面 ',
        comic: _comic,
        chapter: _ch2,
        page: 4,
      );
      final b2 = store.addBookmark(
        name: '   ',
        comic: _comic,
        chapter: _ch2,
        page: 1,
      );

      expect(b1.name, '名场面');
      expect(b2.name, '第2话');
      expect(b1.id, isNot(b2.id));
      expect(store.bookmarks.length, 2);
      expect(store.bookmarks.first.id, b2.id);

      final reopened = LocalStore(kv);
      expect(reopened.bookmarks.length, 2);
      final saved = reopened.bookmarks.last;
      expect(saved.id, b1.id);
      expect(saved.name, '名场面');
      expect(saved.page, 4);
      expect(saved.chapter.cid, 'ch2');
      expect(saved.chapter.name, '第2话');
      expect(saved.comic.name, '测试漫画');
      expect(saved.comic.author, '作者甲');
      expect(saved.comic.cover, 'https://fake.test/cover.jpg');
      expect(saved.comic.sourceId, 'fake_bm');
      expect(saved.createdAt, greaterThan(0));

      store.removeBookmark(b1.id);
      expect(store.bookmarks.single.id, b2.id);
      expect(LocalStore(kv).bookmarks.single.id, b2.id);

      // 删除不存在的 id 不报错也不改数据
      store.removeBookmark('missing');
      expect(store.bookmarks.length, 1);
    });

    test('损坏 / 旧版书签 JSON 容错读取', () {
      expect(Bookmark.fromJson(null), isNull);
      expect(
        Bookmark.fromJson({
          'comic': {'name': '缺 pw'},
        }),
        isNull,
      );
      final legacy = Bookmark.fromJson({
        'name': '  ',
        'comic': {'pw': 'p1', 'name': '旧漫画'},
        'chapter': {'cid': 'c1', 'name': ''},
        'page': -3,
      });
      expect(legacy, isNotNull);
      expect(legacy!.name, '书签');
      expect(legacy.page, 0);
      expect(legacy.id, isNotEmpty);

      final kv = MemoryKeyValueStore();
      kv.setString('bookmarks', 'not-json');
      expect(LocalStore(kv).bookmarks, isEmpty);
      kv.setString(
        'bookmarks',
        '[{"comic":{"pw":"p1","name":"甲"},"name":"坏数据中的好条目","page":2}]',
      );
      final store = LocalStore(kv);
      expect(store.bookmarks.single.name, '坏数据中的好条目');
      expect(store.bookmarks.single.comic.pw, 'p1');
    });

    test('旧书签无来源标记时跟随当前源；换源迁移同步更新书签里的作品快照', () {
      final kv = MemoryKeyValueStore();
      final store = LocalStore(kv);
      final b = store.addBookmark(
        name: '旧书签',
        comic: const Comic(pw: 'p1', name: '作品'),
        chapter: const Chapter(cid: 'c1', name: '第1话'),
        page: 0,
      );

      store.migrateLegacySources('src1', sourceName: '源一');
      expect(store.bookmarks.single.comic.sourceId, 'src1');
      expect(store.bookmarks.single.comic.sourceName, '源一');
      expect(store.bookmarks.single.id, b.id);

      final from = store.bookmarks.single.comic;
      const to = Comic(
        pw: 'p2',
        name: '作品',
        sourceId: 'src2',
        sourceName: '源二',
      );
      expect(store.migrateComic(from, to), isTrue);
      expect(store.bookmarks.single.comic.pw, 'p2');
      expect(store.bookmarks.single.comic.sourceId, 'src2');
      expect(store.bookmarks.single.name, '旧书签');
      expect(store.bookmarks.single.chapter.name, '第1话');

      final reopened = LocalStore(kv);
      expect(reopened.bookmarks.single.comic.sourceId, 'src2');
      expect(reopened.bookmarks.single.comic.pw, 'p2');
    });
  });

  group('阅读页添加书签', () {
    for (final dir in [
      ReaderReadingDirection.rightToLeft,
      ReaderReadingDirection.leftToRight,
      ReaderReadingDirection.topToBottom,
    ]) {
      testWidgets('${dir.name} 阅读方向：弹窗居中、可输入名字、记住当前页', (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SourceRegistry.instance.setTestSource(_BookmarkSource());
        final store = LocalStore(MemoryKeyValueStore());
        store.updateReaderPrefs((p) => p.copyWith(readingDirection: dir));

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMangaKuThemeFor(store.themeId),
            home: ReaderPage(
              comic: _comic,
              chapter: _ch2,
              chapterIndex: 1,
              chapters: const [
                Chapter(cid: 'ch1', name: '第1话'),
                Chapter(cid: 'ch2', name: '第2话'),
                Chapter(cid: 'ch3', name: '第3话'),
              ],
              startPage: 1,
              store: store,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 所有阅读方向底部栏都提供书签按钮
        expect(
          find.byKey(const ValueKey('reader-add-bookmark')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('reader-add-bookmark')));
        await tester.pumpAndSettle();

        // 屏幕中心弹出小窗，询问是否在此处添加书签，有取消 / 确定
        final dialog = find.byKey(const ValueKey('reader-bookmark-dialog'));
        expect(dialog, findsOneWidget);
        expect(find.text('是否在此处添加书签？'), findsOneWidget);
        expect(find.text('取消'), findsOneWidget);
        expect(find.text('确定'), findsOneWidget);
        final viewSize =
            tester.view.physicalSize / tester.view.devicePixelRatio;
        final dialogCenter = tester.getCenter(dialog);
        expect(dialogCenter.dx, closeTo(viewSize.width / 2, 1.5));
        expect(dialogCenter.dy, closeTo(viewSize.height / 2, 1.5));

        // 默认名字 = 当前章节 + 当前页，用户可改成任意名字
        final field = tester.widget<TextField>(
          find.byKey(const ValueKey('reader-bookmark-name')),
        );
        expect(field.controller!.text, '第2话 · 第 2 页');
        await tester.enterText(
          find.byKey(const ValueKey('reader-bookmark-name')),
          '名场面',
        );
        await tester.tap(find.byKey(const ValueKey('reader-bookmark-confirm')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('reader-bookmark-dialog')),
          findsNothing,
        );
        expect(store.bookmarks.length, 1);
        final b = store.bookmarks.single;
        expect(b.name, '名场面');
        expect(b.page, 1);
        expect(b.chapter.cid, 'ch2');
        expect(b.chapter.name, '第2话');
        expect(b.comic.pw, 'c1');
        expect(b.comic.sourceId, 'fake_bm');
        expect(b.comic.sourceName, '书签测试源');
        expect(find.textContaining('已添加书签「名场面」'), findsOneWidget);

        // 关闭阅读页
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      });
    }

    testWidgets('取消不写入书签；清空名字时按默认名字保存', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SourceRegistry.instance.setTestSource(_BookmarkSource());
      final store = LocalStore(MemoryKeyValueStore());
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMangaKuThemeFor(store.themeId),
          home: ReaderPage(
            comic: _comic,
            chapter: const Chapter(cid: 'ch1', name: '第1话'),
            chapterIndex: 0,
            chapters: const [],
            startPage: 0,
            store: store,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 点取消：不写入书签
      await tester.tap(find.byKey(const ValueKey('reader-add-bookmark')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('reader-bookmark-name')),
        '不要了',
      );
      await tester.tap(find.byKey(const ValueKey('reader-bookmark-cancel')));
      await tester.pumpAndSettle();
      expect(store.bookmarks, isEmpty);

      // 清空名字后确定：回退到默认名字（章节 + 页码）
      await tester.tap(find.byKey(const ValueKey('reader-add-bookmark')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('reader-bookmark-name')),
        '   ',
      );
      await tester.tap(find.byKey(const ValueKey('reader-bookmark-confirm')));
      await tester.pumpAndSettle();
      expect(store.bookmarks.single.name, '第1话 · 第 1 页');
      expect(store.bookmarks.single.page, 0);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });

  group('书签列表页与「我的」入口', () {
    testWidgets('「我的」显示书签入口，列表展示书签名字 / 封面 / 漫画名 / 作者 / 话数，移除前居中确认', (
      tester,
    ) async {
      SourceRegistry.instance.setTestSource(_BookmarkSource());
      final store = LocalStore(MemoryKeyValueStore());
      final b = store.addBookmark(
        name: '名场面',
        comic: _comic,
        chapter: _ch2,
        page: 2,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMangaKuTheme(dark: true),
          home: Scaffold(body: MePage(store: store)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('me-bookmarks')), findsOneWidget);
      expect(find.text('书签'), findsOneWidget);
      expect(find.text('1 个书签'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('me-bookmarks')));
      await tester.pumpAndSettle();

      expect(find.byType(BookmarksPage), findsOneWidget);
      expect(find.text('名场面'), findsOneWidget);
      expect(find.text('测试漫画'), findsOneWidget);
      expect(find.text('作者甲'), findsOneWidget);
      expect(find.text('第2话 · 第 3 页'), findsOneWidget);
      expect(find.byType(Cover), findsOneWidget);

      // 点 × 移除书签：屏幕中心弹出确认小窗，上面有书签名字和取消 / 确认
      await tester.tap(find.byKey(ValueKey('bookmark-remove-${b.id}')));
      await tester.pumpAndSettle();
      final dialog = find.byKey(const ValueKey('bookmark-remove-dialog'));
      expect(dialog, findsOneWidget);
      expect(find.text('确定要移除这个书签吗？'), findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text('名场面')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('取消')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('确认')),
        findsOneWidget,
      );
      final viewSize = tester.view.physicalSize / tester.view.devicePixelRatio;
      final center = tester.getCenter(dialog);
      expect(center.dx, closeTo(viewSize.width / 2, 1.5));
      expect(center.dy, closeTo(viewSize.height / 2, 1.5));

      // 取消：书签保留
      await tester.tap(find.byKey(const ValueKey('bookmark-remove-cancel')));
      await tester.pumpAndSettle();
      expect(store.bookmarks.length, 1);
      expect(find.text('名场面'), findsOneWidget);

      // 确认：书签移除并显示空态
      await tester.tap(find.byKey(ValueKey('bookmark-remove-${b.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('bookmark-remove-confirm')));
      await tester.pumpAndSettle();
      expect(store.bookmarks, isEmpty);
      expect(find.textContaining('还没有书签'), findsOneWidget);
    });

    testWidgets('点击书签跳回对应章节与页码', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SourceRegistry.instance.setTestSource(_BookmarkSource());
      final store = LocalStore(MemoryKeyValueStore());
      store.addBookmark(name: '跳到第二话', comic: _comic, chapter: _ch2, page: 2);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMangaKuTheme(dark: true),
          home: BookmarksPage(store: store),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('跳到第二话'));
      await tester.pumpAndSettle();

      expect(find.byType(ReaderPage), findsOneWidget);
      final p = store.progress('c1', sourceId: 'fake_bm');
      expect(p, isNotNull);
      expect(p!.chapterName, '第2话');
      expect(p.page, 2);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });

  group('移出书架确认小窗', () {
    testWidgets('书架列表：移除前居中确认，显示封面 / 名字 / 作者，取消保留、确认移除', (tester) async {
      SourceRegistry.instance.setTestSource(_BookmarkSource());
      final store = LocalStore(MemoryKeyValueStore());
      store.shelfView = 'list';
      store.toggleShelf(_comic);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMangaKuTheme(dark: true),
          home: Scaffold(body: ShelfPage(store: store)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('shelf-list-remove-c1')));
      await tester.pumpAndSettle();

      final dialog = find.byKey(const ValueKey('shelf-remove-dialog'));
      expect(dialog, findsOneWidget);
      expect(find.text('确定要把这本漫画移出书架吗？'), findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text('测试漫画')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('作者甲')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.byType(Cover)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('取消')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('确认')),
        findsOneWidget,
      );
      final viewSize = tester.view.physicalSize / tester.view.devicePixelRatio;
      final center = tester.getCenter(dialog);
      expect(center.dx, closeTo(viewSize.width / 2, 1.5));
      expect(center.dy, closeTo(viewSize.height / 2, 1.5));

      // 取消：仍在书架
      await tester.tap(find.byKey(const ValueKey('shelf-remove-cancel')));
      await tester.pumpAndSettle();
      expect(store.shelf.length, 1);

      // 确认：移出书架
      await tester.tap(find.byKey(const ValueKey('shelf-list-remove-c1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shelf-remove-confirm')));
      await tester.pumpAndSettle();
      expect(store.shelf, isEmpty);
      expect(find.textContaining('已把《测试漫画》移出书架'), findsOneWidget);
    });

    testWidgets('详情页移出书架：同样弹出确认小窗', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SourceRegistry.instance.setTestSource(_BookmarkSource());
      final store = LocalStore(MemoryKeyValueStore());
      store.toggleShelf(_comic);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMangaKuTheme(dark: true),
          home: DetailPage(comic: _comic, store: store),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('已在书架'), findsOneWidget);
      await tester.tap(find.text('已在书架'));
      await tester.pumpAndSettle();
      final dialog = find.byKey(const ValueKey('shelf-remove-dialog'));
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text('作者甲')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('shelf-remove-cancel')));
      await tester.pumpAndSettle();
      expect(store.shelf.length, 1);

      await tester.tap(find.text('已在书架'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shelf-remove-confirm')));
      await tester.pumpAndSettle();
      expect(store.shelf, isEmpty);
      expect(find.text('加入书架'), findsOneWidget);
    });
  });

  group('3D 书架书顶圆角', () {
    test('圆角路径把左右两个锐角倒圆，不再延伸到原平行四边形顶点', () {
      final metrics = Shelf3dGeometry.computeMetrics(393, 420);
      final pose = Shelf3dGeometry.computePose(
        index: 0,
        focus: 0,
        metrics: metrics,
      );
      final quad = pose.topCapQuad;
      final raw = Path()
        ..moveTo(quad[0].dx, quad[0].dy)
        ..lineTo(quad[1].dx, quad[1].dy)
        ..lineTo(quad[2].dx, quad[2].dy)
        ..lineTo(quad[3].dx, quad[3].dy)
        ..close();
      final rawBounds = raw.getBounds();
      // Path.getBounds 对二次贝塞尔取的是控制点包围盒，这里沿路径采样求真实边界
      Rect tightBounds(Path path) {
        final metric = path.computeMetrics().first;
        double minX = double.infinity, minY = double.infinity;
        double maxX = -double.infinity, maxY = -double.infinity;
        for (var i = 0; i <= 240; i++) {
          final p = metric
              .getTangentForOffset(metric.length * i / 240)!
              .position;
          if (p.dx < minX) minX = p.dx;
          if (p.dx > maxX) maxX = p.dx;
          if (p.dy < minY) minY = p.dy;
          if (p.dy > maxY) maxY = p.dy;
        }
        return Rect.fromLTRB(minX, minY, maxX, maxY);
      }

      final rounded = tightBounds(roundedQuadPath(quad, 8.0));

      // 原四边形的左右最远点就是两个锐角顶点 p0 / p2
      expect(rawBounds.left, closeTo(quad[0].dx, 0.01));
      expect(rawBounds.right, closeTo(quad[2].dx, 0.01));
      // 圆角后左右两端都向内收，尖角被切掉
      expect(rounded.left, greaterThan(rawBounds.left + 2.5));
      expect(rounded.right, lessThan(rawBounds.right - 2.5));
      // 书顶主体仍然完整
      expect(rounded.width, greaterThan(rawBounds.width * 0.7));
      expect(rounded.height, greaterThan(rawBounds.height * 0.7));
    });

    test('非四边形 / 退化输入不会抛异常', () {
      expect(
        roundedQuadPath(const [
          Offset.zero,
          Offset(1, 0),
        ], 3).getBounds().isEmpty,
        isTrue,
      );
      final degenerate = roundedQuadPath(const [
        Offset.zero,
        Offset.zero,
        Offset(10, 0),
        Offset(0, 10),
      ], 3);
      expect(degenerate.getBounds().isEmpty, isFalse);
    });
  });
}
