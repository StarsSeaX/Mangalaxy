import 'dart:io';
import 'dart:ui' as ui;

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

class _LocalPagesSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_local',
    name: '本地页源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  final List<String> paths;
  _LocalPagesSource(this.paths);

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
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async =>
      const ChapterList(
        items: [Chapter(cid: 'ch1', name: '第1话')],
      );

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => [
    for (var i = 0; i < paths.length; i++)
      PageImage(index: i, url: '', localPath: paths[i]),
  ];
}

void main() {
  testWidgets('长条模式：不同高度的本地页也能正确定位与拖动进度条', (tester) async {
    final dir = Directory.systemTemp.createTempSync('manga_aspect_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final heights = [900, 1800, 600, 2400, 1200, 1500, 700, 2000, 1000, 1600];
    final paths = <String>[];
    await tester.runAsync(() async {
      for (var i = 0; i < heights.length; i++) {
        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec);
        canvas.drawRect(
          Rect.fromLTWH(0, 0, 400, heights[i].toDouble()),
          Paint()..color = Color(0xFF000000 + i * 0x080808),
        );
        final img = await rec.endRecording().toImage(400, heights[i]);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        final f = File('${dir.path}${Platform.pathSeparator}$i.img');
        f.writeAsBytesSync(data!.buffer.asUint8List());
        paths.add(f.path);
      }
    });

    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    SourceRegistry.instance.setTestSource(_LocalPagesSource(paths));
    addTearDown(SourceRegistry.instance.resetForTest);

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final store = LocalStore(MemoryKeyValueStore());
    store.updateReaderPrefs(
      (p) => p.copyWith(readingDirection: ReaderReadingDirection.topToBottom),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderPage(
          comic: const Comic(pw: 'c1', name: '测试漫画'),
          chapter: const Chapter(cid: 'ch1', name: '第1话'),
          chapterIndex: 0,
          chapters: const [Chapter(cid: 'ch1', name: '第1话')],
          startPage: 0,
          store: store,
        ),
      ),
    );
    // 等待真实图片解码与尺寸探测完成
    for (var k = 0; k < 30; k++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pumpAndSettle();

    final scroll = tester.widget<CustomScrollView>(
      find.byType(CustomScrollView),
    );
    final ctrl = scroll.controller!;

    // 拖进度条到第 8 页（索引 7）：按与布局相同的页高公式跳转，落在第 7 页
    final slider = find.byKey(const ValueKey('reader-page-slider'));
    tester.widget<Slider>(slider).onChanged!(7);
    await tester.pump();
    for (var k = 0; k < 10; k++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pumpAndSettle();
    final page7 = find.byKey(const ValueKey('reader-page-7'));
    expect(page7, findsOneWidget);
    expect(
      tester.getRect(page7).top,
      closeTo(0, 1),
      reason: '第 7 页应滚到视口顶部，且上方页面探测到真实高度后位置不被挤偏',
    );
    expect(tester.widget<Slider>(slider).value.round(), 7);
    expect(store.progress('c1')!.page, 7);

    // 继续往下拖到最后一页，页高探测会把上方已加载页更新为真实高度
    tester.widget<Slider>(slider).onChanged!(9);
    await tester.pump();
    for (var k = 0; k < 10; k++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-page-9')), findsOneWidget);
    expect(store.progress('c1')!.page, 9);

    // 从尾部大幅快速回翻：不会跳回漫画开头
    final before = ctrl.offset;
    expect(before, greaterThan(1000));
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 300),
      12000,
    );
    await tester.pumpAndSettle();
    expect(ctrl.offset, greaterThan(0));
    expect(before - ctrl.offset, lessThan(3500));

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
