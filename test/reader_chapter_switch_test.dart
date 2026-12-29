import 'dart:async';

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

/// 可控制各话页数、评论与加载时序的测试源，用来复现切章后页码残留问题。
class _SwitchSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_switch',
    name: '切章测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  final Map<String, int> pagesByChapter;
  final Set<String> commentsOn;
  final Map<String, Completer<List<PageImage>>> _gates = {};

  _SwitchSource({
    this.pagesByChapter = const {'ch1': 3, 'ch2': 3, 'ch3': 3},
    this.commentsOn = const {},
  });

  /// 让指定章节的图片页加载挂起，直到调用 [release]。
  void hold(String cid) => _gates[cid] = Completer<List<PageImage>>();

  void release(String cid) {
    final gate = _gates.remove(cid);
    if (gate != null && !gate.isCompleted) gate.complete(_pagesFor(cid));
  }

  List<PageImage> _pagesFor(String cid) {
    final count = pagesByChapter[cid] ?? 3;
    return [
      for (var i = 0; i < count; i++)
        PageImage(index: i, url: 'https://fake.test/$cid/p$i.png'),
    ];
  }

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
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async {
    final gate = _gates[chapter.cid];
    if (gate != null) return gate.future;
    return _pagesFor(chapter.cid);
  }

  @override
  Future<ChapterCommentFeed?> comments(
    Comic comic,
    Chapter chapter, {
    int offset = 0,
    int limit = 10,
  }) async {
    if (!commentsOn.contains(chapter.cid)) return null;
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
  int startPage = 0,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  final store = LocalStore(MemoryKeyValueStore());
  store.updateReaderPrefs((p) => p.copyWith(readingDirection: direction));
  await tester.pumpWidget(
    MaterialApp(
      home: ReaderPage(
        key: ValueKey('switch-${_chapters[chapterIndex].cid}-$direction'),
        comic: _comic,
        chapter: _chapters[chapterIndex],
        chapterIndex: chapterIndex,
        chapters: _chapters,
        startPage: startPage,
        store: store,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

/// 分页模式当前实际停留的页（PageView 的真实页码，可能因越界被夹到末页）。
double? _pageOf(WidgetTester tester) =>
    tester.widget<PageView>(find.byType(PageView)).controller!.page;

void _expectFirstPage(WidgetTester tester, String reason) {
  expect(_pageOf(tester), 0, reason: reason);
  final slider = find.byKey(const ValueKey('reader-page-slider'));
  expect(tester.widget<Slider>(slider).value.round(), 0, reason: reason);
}

void main() {
  setUp(() {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    SourceRegistry.instance.setTestSource(_SwitchSource());
  });

  tearDown(() {
    SourceRegistry.instance.resetForTest();
  });

  testWidgets('左→右：停在末页用底部栏切下一话 / 上一话都从第一页开始', (tester) async {
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.leftToRight,
      chapterIndex: 1,
      startPage: 2,
    );
    expect(_pageOf(tester), 2);

    await tester.tap(find.byTooltip('下一话'));
    await tester.pumpAndSettle();
    expect(find.text('第 3 / 3 话'), findsOneWidget);
    _expectFirstPage(tester, '下一话应从第一页开始');

    // 跳到最后一页再切回上一话
    tester
        .widget<Slider>(find.byKey(const ValueKey('reader-page-slider')))
        .onChanged!(2);
    await tester.pumpAndSettle();
    expect(_pageOf(tester), 2);
    await tester.tap(find.byTooltip('上一话'));
    await tester.pumpAndSettle();
    expect(find.text('第 2 / 3 话'), findsOneWidget);
    _expectFirstPage(tester, '上一话应从第一页开始');
  });

  testWidgets('右→左：停在评论尾页用底部栏切下一话 / 上一话都从第一页开始', (tester) async {
    SourceRegistry.instance.setTestSource(
      _SwitchSource(
        pagesByChapter: const {'ch1': 21, 'ch2': 21, 'ch3': 21},
        commentsOn: const {'ch1', 'ch2'},
      ),
    );
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.rightToLeft,
      chapterIndex: 1,
      startPage: 20,
    );
    // 右→左：向右拖进入评论尾页
    await tester.drag(find.byType(PageView), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.text('读者评论'), findsOneWidget);
    expect(_pageOf(tester), 21);

    // 上一话
    await tester.tap(find.byTooltip('上一话'));
    await tester.pumpAndSettle();
    expect(find.text('第 1 / 3 话'), findsOneWidget);
    _expectFirstPage(tester, '上一话应从第一页开始');

    // 回到第 2 话并再次停在评论尾页，切下一话
    await tester.tap(find.byTooltip('下一话'));
    await tester.pumpAndSettle();
    expect(find.text('第 2 / 3 话'), findsOneWidget);
    _expectFirstPage(tester, '切回第 2 话也从第一页开始');
    tester
        .widget<Slider>(find.byKey(const ValueKey('reader-page-slider')))
        .onChanged!(20);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(PageView), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.text('读者评论'), findsOneWidget);
    expect(_pageOf(tester), 21, reason: '再次停在评论尾页');

    await tester.tap(find.byTooltip('下一话'));
    await tester.pumpAndSettle();
    expect(find.text('第 3 / 3 话'), findsOneWidget);
    _expectFirstPage(tester, '下一话应从第一页开始');
  });

  testWidgets('从书签中间页进入后切下一话，不继承 startPage', (tester) async {
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.leftToRight,
      chapterIndex: 1,
      startPage: 1,
    );
    expect(_pageOf(tester), 1);

    await tester.tap(find.byTooltip('下一话'));
    await tester.pumpAndSettle();
    expect(find.text('第 3 / 3 话'), findsOneWidget);
    _expectFirstPage(tester, '新话应从第一页开始，而不是沿用打开时的起始页');
  });

  testWidgets('下一话页数比当前话少：从评论尾页切换不会落在新话末页', (tester) async {
    SourceRegistry.instance.setTestSource(
      _SwitchSource(
        pagesByChapter: const {'ch1': 3, 'ch2': 21, 'ch3': 3},
        commentsOn: const {'ch2'},
      ),
    );
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.leftToRight,
      chapterIndex: 1,
      startPage: 20,
    );
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(_pageOf(tester), 21);

    await tester.tap(find.byTooltip('下一话'));
    await tester.pumpAndSettle();
    expect(find.text('第 3 / 3 话'), findsOneWidget);
    _expectFirstPage(tester, '旧页码 21 超过新话页数时仍应从第一页开始');
  });

  testWidgets('连续快速切章：上一话还在加载就切下一话，最终停在第 3 话第一页', (tester) async {
    final src = _SwitchSource();
    SourceRegistry.instance.setTestSource(src);
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.leftToRight,
      chapterIndex: 0,
    );
    src.hold('ch2');
    await tester.tap(find.byTooltip('下一话'));
    await tester.pump();
    // 第 2 话挂起期间再点下一话
    await tester.tap(find.byTooltip('下一话'));
    await tester.pumpAndSettle();
    expect(find.text('第 3 / 3 话'), findsOneWidget);
    _expectFirstPage(tester, '直接进入第 3 话应从第一页开始');

    // 放行迟到的第 2 话加载：不能覆盖当前第 3 话，也不能把页码带偏
    src.release('ch2');
    await tester.pumpAndSettle();
    expect(find.text('第 3 / 3 话'), findsOneWidget);
    _expectFirstPage(tester, '迟到的加载结果不应覆盖当前章节');
  });

  testWidgets('来回切章：第 2 话 → 第 3 话 → 第 2 话 → 第 3 话 每次都从第一页开始', (tester) async {
    await _pumpReader(
      tester,
      direction: ReaderReadingDirection.leftToRight,
      chapterIndex: 1,
      startPage: 2,
    );
    final next = find.byTooltip('下一话');
    final prev = find.byTooltip('上一话');
    for (var i = 0; i < 2; i++) {
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('第 3 / 3 话'), findsOneWidget);
      _expectFirstPage(tester, '第 ${i + 1} 次切到第 3 话');

      await tester.tap(prev);
      await tester.pumpAndSettle();
      expect(find.text('第 2 / 3 话'), findsOneWidget);
      _expectFirstPage(tester, '第 ${i + 1} 次切回第 2 话');
    }
  });
}
