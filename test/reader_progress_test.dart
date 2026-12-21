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

class _ManyPagesSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_progress',
    name: '进度条测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  final int pageCount;
  _ManyPagesSource(this.pageCount);

  @override
  SourceConfig get config => _cfg;

  @override
  Future<List<Comic>> discover(int offset, int limit, bool onlyChinese) async =>
      const [Comic(pw: 'c1', name: '测试漫画')];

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
        items: [Chapter(cid: 'ch1', name: '第1话')],
      );

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => [
    for (var i = 0; i < pageCount; i++)
      PageImage(index: i, url: 'https://fake.test/p$i.png'),
  ];
}

const _comic = Comic(pw: 'c1', name: '测试漫画', author: '作者');
const _chapter = Chapter(cid: 'ch1', name: '第1话');

Future<void> _pumpReader(
  WidgetTester tester, {
  required LocalStore store,
  required int pageCount,
  int startPage = 0,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  SourceRegistry.instance.setTestSource(_ManyPagesSource(pageCount));
  await tester.pumpWidget(
    MaterialApp(
      home: ReaderPage(
        comic: _comic,
        chapter: _chapter,
        chapterIndex: 0,
        chapters: const [_chapter],
        startPage: startPage,
        store: store,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
  });

  tearDown(() {
    SourceRegistry.instance.resetForTest();
  });

  testWidgets('长条模式：底部进度条可拖动跳页，并随书签按钮一起显示或隐藏', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    store.updateReaderPrefs(
      (p) => p.copyWith(readingDirection: ReaderReadingDirection.topToBottom),
    );
    await _pumpReader(tester, store: store, pageCount: 12);

    final sliderFinder = find.byKey(const ValueKey('reader-page-slider'));
    expect(sliderFinder, findsOneWidget);
    expect(find.byKey(const ValueKey('reader-add-bookmark')), findsOneWidget);
    expect(tester.widget<Slider>(sliderFinder).value, 0);

    // 拖动进度条：直接跳到对应页并记录进度
    await tester.drag(sliderFinder, const Offset(120, 0));
    await tester.pumpAndSettle();
    final afterDrag = tester.widget<Slider>(sliderFinder).value.round();
    expect(afterDrag, greaterThan(0));
    expect(find.text('${afterDrag + 1}/12'), findsOneWidget);
    expect(store.progress('c1')!.page, afterDrag);

    // 精确跳转：把滑块拉到最后一页
    tester.widget<Slider>(sliderFinder).onChanged!(11);
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(sliderFinder).value, 11);
    expect(find.text('12/12'), findsOneWidget);
    expect(store.progress('c1')!.page, 11);

    // 点击左侧区域隐藏界面：进度条与书签按钮一起隐藏，再点一次一起恢复
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    await tester.tapAt(Offset(size.width * 0.15, size.height * 0.5));
    await tester.pumpAndSettle();
    expect(sliderFinder, findsNothing);
    expect(find.byKey(const ValueKey('reader-add-bookmark')), findsNothing);

    await tester.tapAt(Offset(size.width * 0.15, size.height * 0.5));
    await tester.pumpAndSettle();
    expect(sliderFinder, findsOneWidget);
    expect(find.byKey(const ValueKey('reader-add-bookmark')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('三种阅读方向：拖动进度条都能跳到指定页', (tester) async {
    for (final dir in const [
      ReaderReadingDirection.leftToRight,
      ReaderReadingDirection.rightToLeft,
      ReaderReadingDirection.topToBottom,
    ]) {
      final store = LocalStore(MemoryKeyValueStore());
      store.updateReaderPrefs((p) => p.copyWith(readingDirection: dir));
      await _pumpReader(tester, store: store, pageCount: 12);

      final sliderFinder = find.byKey(const ValueKey('reader-page-slider'));
      expect(sliderFinder, findsOneWidget, reason: '$dir 应显示进度条');
      tester.widget<Slider>(sliderFinder).onChanged!(5);
      await tester.pumpAndSettle();

      expect(tester.widget<Slider>(sliderFinder).value, 5, reason: '$dir 滑块值');
      expect(find.text('6/12'), findsOneWidget, reason: '$dir 进度文字');
      expect(store.progress('c1')!.page, 5, reason: '$dir 保存的页码');

      if (dir.isPaged) {
        final pv = tester.widget<PageView>(find.byType(PageView));
        expect(
          pv.controller!.page,
          closeTo(5, 0.01),
          reason: '$dir PageView 页',
        );
      } else {
        final scroll = tester.widget<CustomScrollView>(
          find.byType(CustomScrollView),
        );
        expect(scroll.controller!.offset, greaterThan(0), reason: '长条应滚动到目标页');
      }

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    }
  });

  testWidgets('长条模式：从尾部大幅快速滑动回翻，不会直接跳回漫画开头', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    store.updateReaderPrefs(
      (p) => p.copyWith(readingDirection: ReaderReadingDirection.topToBottom),
    );
    await _pumpReader(tester, store: store, pageCount: 12);

    final scroll = tester.widget<CustomScrollView>(
      find.byType(CustomScrollView),
    );
    final ctrl = scroll.controller!;
    ctrl.jumpTo(ctrl.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final endOffset = ctrl.offset;
    expect(endOffset, greaterThan(3000));

    // 大幅度 + 高速度回翻：惯性被限速，只会后退有限的几屏，不会瞬间回到第 1 页
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 300),
      12000,
    );
    await tester.pumpAndSettle();
    expect(ctrl.offset, greaterThan(1500));
    expect(endOffset - ctrl.offset, lessThan(3500));
    final hud = tester.widget<Slider>(
      find.byKey(const ValueKey('reader-page-slider')),
    );
    expect(hud.value.round(), greaterThan(2));

    // 紧接着再快速滑一次，单次后退幅度仍然受限，不会一步到底
    final before = ctrl.offset;
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 300),
      12000,
    );
    await tester.pumpAndSettle();
    expect(before - ctrl.offset, lessThan(3500));
    expect(ctrl.offset, greaterThan(0));

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
