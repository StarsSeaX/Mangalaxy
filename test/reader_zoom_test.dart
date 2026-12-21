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

class _ZoomTestSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_zoom',
    name: '缩放测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  final int pageCount;
  _ZoomTestSource(this.pageCount);

  @override
  SourceConfig get config => _cfg;

  @override
  Future<List<Comic>> discover(int offset, int limit, bool onlyChinese) async =>
      const [Comic(pw: 'c1', name: '缩放漫画')];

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
      PageImage(index: i, url: 'https://fake.test/z$i.png'),
  ];
}

const _comic = Comic(pw: 'c1', name: '缩放漫画', author: '作者');
const _chapter = Chapter(cid: 'ch1', name: '第1话');
const _zoomKey = ValueKey('reader-zoom-transform');

Future<LocalStore> _pumpReader(
  WidgetTester tester, {
  required ReaderReadingDirection direction,
  int pageCount = 6,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  final store = LocalStore(MemoryKeyValueStore());
  store.updateReaderPrefs((p) => p.copyWith(readingDirection: direction));
  SourceRegistry.instance.setTestSource(_ZoomTestSource(pageCount));
  await tester.pumpWidget(
    MaterialApp(
      home: ReaderPage(
        comic: _comic,
        chapter: _chapter,
        chapterIndex: 0,
        chapters: const [_chapter],
        startPage: 0,
        store: store,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

Matrix4 _zoomMatrix(WidgetTester tester) =>
    tester.widget<Transform>(find.byKey(_zoomKey)).transform;

bool _absorbing(WidgetTester tester) => tester
    .widget<AbsorbPointer>(find.byKey(const ValueKey('reader-zoom-absorb')))
    .absorbing;

Size _screen(WidgetTester tester) =>
    tester.view.physicalSize / tester.view.devicePixelRatio;

/// 模拟双指居中张开 / 捻合：从 [fromGap] 指距变化到 [toGap] 指距。
Future<void> _pinch(
  WidgetTester tester,
  Offset center,
  double fromGap,
  double toGap, {
  int steps = 10,
}) async {
  final g1 = await tester.createGesture(pointer: 71);
  final g2 = await tester.createGesture(pointer: 72);
  await g1.down(center - Offset(fromGap / 2, 0));
  await g2.down(center + Offset(fromGap / 2, 0));
  await tester.pump();
  for (var i = 1; i <= steps; i++) {
    final gap = fromGap + (toGap - fromGap) * i / steps;
    await g1.moveTo(center - Offset(gap / 2, 0));
    await g2.moveTo(center + Offset(gap / 2, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await g1.up();
  await g2.up();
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

  testWidgets('分页模式：双指张开放大手指所在位置，单指拖动平移，捻合缩回原始大小', (tester) async {
    final store = await _pumpReader(
      tester,
      direction: ReaderReadingDirection.leftToRight,
    );
    final size = _screen(tester);
    // 故意选偏离屏幕中心的焦点，验证放大的是手指所在处
    final focal = Offset(size.width * 0.7, size.height * 0.4);

    // 初始为原始大小（单位矩阵）且不拦截底层手势
    expect(_zoomMatrix(tester).getTranslation().x, 0);
    expect(_zoomMatrix(tester).entry(0, 0), 1.0);
    expect(_absorbing(tester), isFalse);

    // 两指从 80 张开到 200：放大 2.5 倍，焦点下的内容保持不动
    await _pinch(tester, focal, 80, 200);
    final m = _zoomMatrix(tester);
    expect(m.entry(0, 0), closeTo(2.5, 0.05));
    expect(m.entry(1, 1), closeTo(2.5, 0.05));
    final anchor = MatrixUtils.transformPoint(m, focal);
    expect(anchor.dx, closeTo(focal.dx, 1.5));
    expect(anchor.dy, closeTo(focal.dy, 1.5));
    expect(_absorbing(tester), isTrue);
    // 缩放不会翻页，也不拦截缩放倍率之外的内容
    expect(store.progress('c1')?.page ?? 0, 0);

    // 放大后单指拖动：平移放大区域，不翻页
    final beforePan = _zoomMatrix(tester).getTranslation();
    await tester.dragFrom(
      Offset(size.width * 0.5, size.height * 0.5),
      const Offset(-120, -60),
    );
    await tester.pumpAndSettle();
    final afterPan = _zoomMatrix(tester).getTranslation();
    expect(afterPan.x, lessThan(beforePan.x));
    expect(afterPan.y, lessThan(beforePan.y));
    expect(store.progress('c1')?.page ?? 0, 0);

    // 缩放中点击不会触发翻页 / 打开设置
    await tester.tapAt(Offset(size.width * 0.15, size.height * 0.5));
    await tester.pumpAndSettle();
    expect(store.progress('c1')?.page ?? 0, 0);

    // 两指捻合回到原始大小：缩放下限为 1.0，偏移归零并解除锁定
    await _pinch(tester, focal, 200, 30);
    final reset = _zoomMatrix(tester);
    expect(reset.entry(0, 0), 1.0);
    expect(reset.entry(1, 1), 1.0);
    expect(reset.getTranslation().x, 0);
    expect(reset.getTranslation().y, 0);
    expect(_absorbing(tester), isFalse);

    // 原始大小下继续捻合也不会小于原始大小
    await _pinch(tester, focal, 160, 60);
    expect(_zoomMatrix(tester).entry(0, 0), 1.0);
    expect(_zoomMatrix(tester).entry(1, 1), 1.0);
    expect(_zoomMatrix(tester).getTranslation().x, 0);
    expect(_zoomMatrix(tester).getTranslation().y, 0);

    // 解除锁定后恢复正常翻页
    await tester.drag(find.byType(PageView), Offset(-size.width * 0.7, 0));
    await tester.pumpAndSettle();
    final pv = tester.widget<PageView>(find.byType(PageView));
    expect(pv.controller!.page, closeTo(1, 0.05));
    expect(store.progress('c1')!.page, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('分页模式：单指刚拖动就落下第二指，缩放接管且不会停在两页之间', (tester) async {
    final store = await _pumpReader(
      tester,
      direction: ReaderReadingDirection.leftToRight,
    );
    final size = _screen(tester);
    final pv = tester.widget<PageView>(find.byType(PageView));
    final ctrl = pv.controller!;

    final g1 = await tester.createGesture(pointer: 81);
    final g2 = await tester.createGesture(pointer: 82);
    final center = Offset(size.width * 0.5, size.height * 0.5);
    await g1.down(center + const Offset(40, 0));
    await tester.pump();
    // 单指先滑过触摸阈值，PageView 已被带动
    await g1.moveBy(const Offset(-50, 0));
    await tester.pump(const Duration(milliseconds: 16));
    // 第二指落下并张开
    await g2.down(center - const Offset(40, 0));
    await tester.pump();
    for (var i = 1; i <= 8; i++) {
      await g1.moveBy(const Offset(10, 0));
      await g2.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g1.up();
    await g2.up();
    await tester.pumpAndSettle();

    // 已进入放大状态，PageView 回到当前页而不是停在半路或误翻页
    expect(_zoomMatrix(tester).entry(0, 0), greaterThan(1.0));
    expect(ctrl.page, closeTo(0, 0.01));
    expect(store.progress('c1')?.page ?? 0, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('分页模式：放大上限为 4 倍，跳页后缩放自动复位', (tester) async {
    await _pumpReader(tester, direction: ReaderReadingDirection.rightToLeft);
    final size = _screen(tester);
    final focal = Offset(size.width * 0.3, size.height * 0.6);

    // 极大张开：上限 4 倍
    await _pinch(tester, focal, 40, 400);
    expect(_zoomMatrix(tester).entry(0, 0), closeTo(4.0, 0.01));

    // 拖动底部进度条跳到第 4 页：缩放复位并恢复原始显示
    final slider = find.byKey(const ValueKey('reader-page-slider'));
    tester.widget<Slider>(slider).onChanged!(3);
    await tester.pumpAndSettle();
    expect(_zoomMatrix(tester).entry(0, 0), 1.0);
    expect(_zoomMatrix(tester).getTranslation().x, 0);
    expect(_absorbing(tester), isFalse);
    expect(find.text('4/6'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('长条模式：双指缩放以手指位置为中心，缩放时不平移列表，缩回后可继续滚动', (tester) async {
    await _pumpReader(tester, direction: ReaderReadingDirection.topToBottom);
    final size = _screen(tester);
    final scroll = tester.widget<CustomScrollView>(
      find.byType(CustomScrollView),
    );
    final ctrl = scroll.controller!;
    final focal = Offset(size.width * 0.5, size.height * 0.35);

    await _pinch(tester, focal, 100, 180);
    final m = _zoomMatrix(tester);
    expect(m.entry(0, 0), closeTo(1.8, 0.05));
    expect(m.entry(1, 1), closeTo(1.8, 0.05));
    // 放大焦点处的内容
    final anchor = MatrixUtils.transformPoint(m, focal);
    expect(anchor.dx, closeTo(focal.dx, 1.5));
    expect(anchor.dy, closeTo(focal.dy, 1.5));
    expect(_absorbing(tester), isTrue);
    expect(ctrl.offset, 0);

    // 放大后单指上滑：平移放大区域，列表本身不滚动
    await tester.dragFrom(
      Offset(size.width * 0.5, size.height * 0.5),
      const Offset(0, -150),
    );
    await tester.pumpAndSettle();
    expect(ctrl.offset, 0);
    expect(_zoomMatrix(tester).getTranslation().y, lessThan(0));

    // 缩回原始大小：解除锁定，列表恢复正常滚动
    await _pinch(tester, focal, 180, 60);
    expect(_zoomMatrix(tester).entry(0, 0), 1.0);
    expect(_zoomMatrix(tester).getTranslation().y, 0);
    expect(_absorbing(tester), isFalse);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(ctrl.offset, greaterThan(0));

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
