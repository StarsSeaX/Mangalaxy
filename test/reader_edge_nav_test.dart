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

class _EdgeNavSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_edge',
    name: '边界翻话测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  final int pageCount;
  final bool withComments;
  _EdgeNavSource({this.pageCount = 3, this.withComments = false});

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
      const ChapterList(
        items: [
          Chapter(cid: 'ch1', name: '第1话'),
          Chapter(cid: 'ch2', name: '第2话'),
          Chapter(cid: 'ch3', name: '第3话'),
        ],
        activeGroup: 'all',
      );

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => [
    for (var i = 0; i < pageCount; i++)
      PageImage(index: i, url: 'https://fake.test/p$i.png'),
  ];

  @override
  Future<ChapterCommentFeed?> comments(
    Comic comic,
    Chapter chapter, {
    int offset = 0,
    int limit = 10,
  }) async {
    if (!withComments) return null;
    return const ChapterCommentFeed(
      total: 1,
      comments: [ChapterComment(id: 'c1', message: '好看')],
    );
  }
}

const _comic = Comic(pw: 'c1', name: '测试漫画');
const _chapters = [
  Chapter(cid: 'ch1', name: '第1话'),
  Chapter(cid: 'ch2', name: '第2话'),
  Chapter(cid: 'ch3', name: '第3话'),
];

Future<LocalStore> _pumpReader(
  WidgetTester tester, {
  required ReaderReadingDirection direction,
  int chapterIndex = 0,
  int? startPage,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  final store = LocalStore(MemoryKeyValueStore());
  store.updateReaderPrefs((p) => p.copyWith(readingDirection: direction));
  await tester.pumpWidget(
    MaterialApp(
      home: ReaderPage(
        key: ValueKey('edge-${_chapters[chapterIndex].cid}-$direction'),
        comic: _comic,
        chapter: _chapters[chapterIndex],
        chapterIndex: chapterIndex,
        chapters: _chapters,
        startPage: startPage ?? 0,
        store: store,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

/// 让挂起的自动收起定时器跑完，避免测试结束时还有未触发的 Timer。
Future<void> _settleEdgeTimer(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpAndSettle();
}

/// 分页模式当前实际停留的页（PageView 的真实页码，可能因越界被夹到末页）。
double? _pageOf(WidgetTester tester) =>
    tester.widget<PageView>(find.byType(PageView)).controller!.page;

void main() {
  setUp(() {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    SourceRegistry.instance.setTestSource(_EdgeNavSource());
  });

  tearDown(() {
    SourceRegistry.instance.resetForTest();
  });

  testWidgets('长条模式：滚到最底部继续上滑弹出下一话卡片，点击进入下一话', (tester) async {
    await _pumpReader(tester, direction: ReaderReadingDirection.topToBottom);
    final scroll = tester.widget<CustomScrollView>(
      find.byType(CustomScrollView),
    );
    final ctrl = scroll.controller!;
    ctrl.jumpTo(ctrl.position.maxScrollExtent);
    await tester.pumpAndSettle();

    // 未到阈值：拖动过程中只露出一点，松手后缩回，不出现可点卡片
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -30));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-edge-next')), findsNothing);

    // 越过阈值：底部出现「前往下一话」卡片，标出下一话名称
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -90));
    await tester.pump();
    expect(find.byKey(const ValueKey('reader-edge-next')), findsOneWidget);
    expect(find.text('前往下一话'), findsOneWidget);
    expect(find.text('第2话'), findsOneWidget);

    // 点击卡片：切到第 2 话并从第 1 页开始，卡片收起
    await tester.tap(find.byKey(const ValueKey('reader-edge-next')));
    await tester.pumpAndSettle();
    expect(find.text('第 2 / 3 话'), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-edge-next')), findsNothing);
    expect(ctrl.offset, 0, reason: '新话应从长条顶部开始');
    final slider = find.byKey(const ValueKey('reader-page-slider'));
    expect(tester.widget<Slider>(slider).value.round(), 0);
  });

  testWidgets('长条模式：滚到最顶部继续下滑弹出上一话卡片，点击回到上一话', (tester) async {
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.topToBottom,
      chapterIndex: 1,
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 90));
    await tester.pump();
    expect(find.byKey(const ValueKey('reader-edge-prev')), findsOneWidget);
    expect(find.text('前往上一话'), findsOneWidget);
    expect(find.text('第1话'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('reader-edge-prev')));
    await tester.pumpAndSettle();
    expect(find.text('第 1 / 3 话'), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-edge-prev')), findsNothing);
    final ctrl = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    expect(ctrl.offset, 0, reason: '上一话应从长条顶部开始');
  });

  testWidgets('长条模式：卡片停 3 秒自动收起，反向滚动立即收起', (tester) async {
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.topToBottom,
      chapterIndex: 1,
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 90));
    await tester.pump();
    expect(find.byKey(const ValueKey('reader-edge-prev')), findsOneWidget);

    // 无操作 3 秒后自动收起
    await tester.pump(const Duration(seconds: 3, milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-edge-prev')), findsNothing);

    // 再次触发后往反方向滚动：立即收起
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 90));
    await tester.pump();
    expect(find.byKey(const ValueKey('reader-edge-prev')), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-edge-prev')), findsNothing);
  });

  testWidgets('长条模式：已是最后一话时只弹轻提示，约 2 秒后自动消失', (tester) async {
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.topToBottom,
      chapterIndex: 2,
    );
    final scroll = tester.widget<CustomScrollView>(
      find.byType(CustomScrollView),
    );
    final ctrl = scroll.controller!;
    ctrl.jumpTo(ctrl.position.maxScrollExtent);
    await tester.pumpAndSettle();

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -90));
    await tester.pump();
    expect(find.byKey(const ValueKey('reader-edge-next')), findsNothing);
    expect(find.byKey(const ValueKey('reader-edge-hint')), findsOneWidget);
    expect(find.text('已是最后一话'), findsOneWidget);

    // 2 秒后自动收起（卡片一般停 3 秒）
    await tester.pump(const Duration(milliseconds: 2100));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-edge-hint')), findsNothing);
  });

  testWidgets('分页模式：最后一页继续翻显示下一话，第一页往回翻显示上一话', (tester) async {
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.leftToRight,
      chapterIndex: 1,
      startPage: 2,
    );
    // 左→右：最后一页继续向左滑越界
    await tester.drag(find.byType(PageView), const Offset(-160, 0));
    await tester.pump();
    expect(find.byKey(const ValueKey('reader-edge-next')), findsOneWidget);
    expect(find.text('第3话'), findsOneWidget);

    // 点击进入第 3 话
    await tester.tap(find.byKey(const ValueKey('reader-edge-next')));
    await tester.pumpAndSettle();
    expect(find.text('第 3 / 3 话'), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-edge-next')), findsNothing);
    expect(_pageOf(tester), 0, reason: '新话应从第一页开始，而不是停在上/下一话之前所在的页');
    final slider = find.byKey(const ValueKey('reader-page-slider'));
    expect(tester.widget<Slider>(slider).value.round(), 0);
  });

  testWidgets('分页模式：第一页往回翻显示上一话，点击回到上一话', (tester) async {
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.leftToRight,
      chapterIndex: 1,
    );
    await tester.drag(find.byType(PageView), const Offset(160, 0));
    await tester.pump();
    expect(find.byKey(const ValueKey('reader-edge-prev')), findsOneWidget);
    expect(find.text('第1话'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('reader-edge-prev')));
    await tester.pumpAndSettle();
    expect(find.text('第 1 / 3 话'), findsOneWidget);
    expect(_pageOf(tester), 0, reason: '上一话应从第一页开始');
  });

  testWidgets('分页模式（右→左）：越界方向跟随阅读方向镜像', (tester) async {
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.rightToLeft,
      chapterIndex: 0,
    );
    // 右→左阅读：第一页继续按翻到上一页的方向拉越界 → 已是第一话
    await tester.drag(find.byType(PageView), const Offset(-160, 0));
    await tester.pump();
    expect(find.text('已是第一话'), findsOneWidget);
    await _settleEdgeTimer(tester);
    expect(find.byKey(const ValueKey('reader-edge-hint')), findsNothing);

    // 跳到最后一页，按阅读方向继续滑 → 下一话卡片
    final slider = find.byKey(const ValueKey('reader-page-slider'));
    tester.widget<Slider>(slider).onChanged!(2);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(PageView), const Offset(160, 0));
    await tester.pump();
    expect(find.byKey(const ValueKey('reader-edge-next')), findsOneWidget);
    expect(find.text('第2话'), findsOneWidget);
    await _settleEdgeTimer(tester);
  });

  testWidgets('回归：分页模式带评论时，在评论页点下一话卡片从新话第一页开始', (tester) async {
    SourceRegistry.instance.setTestSource(
      _EdgeNavSource(pageCount: 21, withComments: true),
    );
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.leftToRight,
      chapterIndex: 1,
      startPage: 20,
    );
    // 翻到评论尾页（旧代码会把页码停在 21，切章后沿用导致落到新话最后一页）
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('读者评论'), findsOneWidget);
    expect(_pageOf(tester), 21);

    // 评论页继续左滑越界，出现下一话卡片
    await tester.drag(find.byType(PageView), const Offset(-160, 0));
    await tester.pump();
    expect(find.byKey(const ValueKey('reader-edge-next')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('reader-edge-next')));
    await tester.pumpAndSettle();
    expect(find.text('第 3 / 3 话'), findsOneWidget);
    expect(_pageOf(tester), 0, reason: '新话应从第一页开始');
    final slider = find.byKey(const ValueKey('reader-page-slider'));
    expect(tester.widget<Slider>(slider).value.round(), 0);
  });

  testWidgets('回归：右→左分页带评论时，在评论页点下一话卡片同样从第一页开始', (tester) async {
    SourceRegistry.instance.setTestSource(
      _EdgeNavSource(pageCount: 21, withComments: true),
    );
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.rightToLeft,
      chapterIndex: 1,
      startPage: 20,
    );
    // 右→左：向右拖进入评论尾页，再继续向右拖越界
    await tester.drag(find.byType(PageView), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.text('读者评论'), findsOneWidget);
    expect(_pageOf(tester), 21);

    await tester.drag(find.byType(PageView), const Offset(160, 0));
    await tester.pump();
    expect(find.byKey(const ValueKey('reader-edge-next')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('reader-edge-next')));
    await tester.pumpAndSettle();
    expect(find.text('第 3 / 3 话'), findsOneWidget);
    expect(_pageOf(tester), 0, reason: '新话应从第一页开始');
  });

  testWidgets('回归：分页模式底部栏「上一话 / 下一话」按钮切章也从第一页开始', (tester) async {
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.leftToRight,
      chapterIndex: 1,
      startPage: 2,
    );
    // 停在最后一页直接点底部栏「下一话」
    await tester.tap(find.byTooltip('下一话'));
    await tester.pumpAndSettle();
    expect(find.text('第 3 / 3 话'), findsOneWidget);
    expect(_pageOf(tester), 0, reason: '下一话应从第一页开始');

    // 同样：停在非第一页点底部栏「上一话」
    await tester.tap(find.byTooltip('上一话'));
    await tester.pumpAndSettle();
    expect(find.text('第 2 / 3 话'), findsOneWidget);
    expect(_pageOf(tester), 0, reason: '上一话应从第一页开始');
  });
}
