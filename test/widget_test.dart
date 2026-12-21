import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangaku/app_info.dart';
import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/source_registry.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/models.dart';
import 'package:mangaku/ui/me_page.dart';
import 'package:mangaku/ui/shelf_3d.dart';
import 'package:mangaku/ui/shelf_page.dart';
import 'package:mangaku/ui/theme.dart';

void main() {
  setUp(() {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
  });

  tearDown(() {
    SourceRegistry.instance.resetForTest();
  });

  testWidgets('「我的」页展示当前数据源、主题配色与浏览历史入口', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = LocalStore(MemoryKeyValueStore());
    expect(store.dark, isTrue);
    expect(store.themeId, 'dark');

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: Scaffold(body: MePage(store: store)),
      ),
    );
    await tester.pump();

    expect(find.text('我的'), findsOneWidget);
    expect(find.text('数据源'), findsOneWidget);
    expect(find.text('当前：拷贝漫画'), findsOneWidget);
    // 旧开关已移到阅读页中心设置面板
    expect(find.text('深色主题'), findsNothing);
    expect(find.text('右→左阅读'), findsNothing);
    expect(find.text('主题配色'), findsOneWidget);
    expect(find.text('浏览历史'), findsOneWidget);
    expect(find.text('还没有浏览记录'), findsOneWidget);
    expect(find.text('GitHub 仓库'), findsOneWidget);
    expect(find.text('检查新版本'), findsOneWidget);
    expect(find.text('版本 $appVersion'), findsOneWidget);

    // 主题配色面板提供多套配色，点击立即生效并保存
    await tester.tap(find.text('主题配色'));
    await tester.pumpAndSettle();
    expect(find.text('纯白'), findsOneWidget);
    expect(find.text('豆沙绿'), findsOneWidget);
    expect(find.text('纯黑'), findsOneWidget);
    await tester.tap(find.text('纯白'));
    await tester.pumpAndSettle();
    expect(store.themeId, 'pureWhite');
    expect(store.dark, isFalse);
    expect(find.text('纯白'), findsOneWidget);
  });

  testWidgets('书架空态与收藏后展示', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: Scaffold(body: ShelfPage(store: store)),
      ),
    );
    await tester.pump();
    expect(find.textContaining('书架还是空的'), findsOneWidget);

    store.toggleShelf(const Comic(pw: 'abc', name: '测试漫画', author: '作者甲'));
    store.saveProgress('abc', cid: 'c1', chapterName: '第1话', page: 2);
    await tester.pump();
    expect(find.text('测试漫画'), findsOneWidget);
    expect(find.textContaining('读到 第1话'), findsOneWidget);

    store.removeFromShelf('abc');
    await tester.pump();
    expect(find.textContaining('书架还是空的'), findsOneWidget);
  });

  testWidgets('3D 书架：计数、最近阅读排序、上下本、筛选与三种视图切换', (tester) async {
    // 搜索栏加入后整体内容变高，用更高的视口保证底部翻页按钮在屏幕内
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = LocalStore(MemoryKeyValueStore());
    store.toggleShelf(
      const Comic(pw: 'b', name: '甲漫画', author: '作者A', status: '连载中'),
    );
    store.toggleShelf(
      const Comic(pw: 'a', name: '乙漫画', author: '作者B', status: '已完结'),
    );
    // 书架顺序：乙 (#001) 在前、甲 (#002) 在后；给乙保存阅读进度
    store.saveProgress('a', cid: 'c2', chapterName: '第2话', page: 1);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: Scaffold(body: ShelfPage(store: store)),
      ),
    );
    await tester.pump();

    expect(find.text('我的书架 (2)'), findsOneWidget);
    expect(find.text('01 / 02'), findsOneWidget);
    expect(find.text('乙漫画'), findsOneWidget);
    expect(find.textContaining('读到 第2话'), findsOneWidget);

    // 下一本
    await tester.tap(find.byKey(const ValueKey('shelf-next')));
    await tester.pumpAndSettle();
    expect(find.text('02 / 02'), findsOneWidget);
    expect(find.text('甲漫画'), findsOneWidget);

    // 上一本
    await tester.tap(find.byKey(const ValueKey('shelf-prev')));
    await tester.pumpAndSettle();
    expect(find.text('01 / 02'), findsOneWidget);
    expect(find.text('乙漫画'), findsOneWidget);

    // 筛选「已完结」只剩乙
    await tester.tap(find.byKey(const ValueKey('shelf-filter-completed')));
    await tester.pumpAndSettle();
    expect(find.text('01 / 01'), findsOneWidget);
    expect(find.text('甲漫画'), findsNothing);

    // 筛选「在读」保留有进度的乙
    await tester.tap(find.byKey(const ValueKey('shelf-filter-reading')));
    await tester.pumpAndSettle();
    expect(find.text('01 / 01'), findsOneWidget);

    // 筛选「连载中」只剩甲
    await tester.tap(find.byKey(const ValueKey('shelf-filter-ongoing')));
    await tester.pumpAndSettle();
    expect(find.text('甲漫画'), findsOneWidget);
    expect(find.text('乙漫画'), findsNothing);

    // 回到全部
    await tester.tap(find.byKey(const ValueKey('shelf-filter-all')));
    await tester.pumpAndSettle();
    expect(find.text('01 / 02'), findsOneWidget);

    // 切到网格视图
    await tester.tap(find.byKey(const ValueKey('shelf-view-grid')));
    await tester.pumpAndSettle();
    expect(store.shelfView, 'grid');
    expect(find.text('甲漫画'), findsOneWidget);
    expect(find.text('乙漫画'), findsOneWidget);
    expect(find.text('01 / 02'), findsNothing);

    // 切到列表视图
    await tester.tap(find.byKey(const ValueKey('shelf-view-list')));
    await tester.pumpAndSettle();
    expect(find.text('#001 · 乙漫画'), findsOneWidget);
    expect(find.text('#002 · 甲漫画'), findsOneWidget);

    // 切回 3D 书架
    await tester.tap(find.byKey(const ValueKey('shelf-view-shelf')));
    await tester.pumpAndSettle();
    expect(store.shelfView, 'shelf');
    expect(find.text('01 / 02'), findsOneWidget);
  });

  testWidgets('3D 书架：最近在读前 8 本绿色并提到最前，其余久未读保持黑色', (tester) async {
    final kv = MemoryKeyValueStore();
    // 11 本都有进度：最近阅读时间越靠后越大；p0 最久（排第 11），p10 最近
    final progress = <String, Object>{};
    for (var i = 0; i < 11; i++) {
      progress['p$i'] = {
        'cid': 'c$i',
        'page': 0,
        'chapterName': '第$i话',
        'at': 1000 + i,
      };
    }
    kv.setString('progress', jsonEncode(progress));
    final store = LocalStore(kv);
    // toggleShelf 头插：倒序加入让书架顺序为 p0, p1, ..., p10
    for (var i = 10; i >= 0; i--) {
      store.toggleShelf(
        Comic(pw: 'p$i', name: '漫画$i', author: '作者$i', status: '连载中'),
      );
    }
    // 用「书架顺序」排序验证：绿色书仍会被提到最前（build3dShelfEntries）
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: Scaffold(body: ShelfPage(store: store)),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('shelf-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加入书架顺序'));
    await tester.pumpAndSettle();

    final stage = tester.widget<Shelf3dStage>(find.byType(Shelf3dStage));
    // 最近在读 = p10..p3（8 本），按最近阅读时间倒序在最前；其余 p0,p1,p2 保持原顺序在后
    expect(
      stage.items
          .where((b) => b.isContinueReading)
          .map((b) => b.comic.pw)
          .toList(),
      ['p10', 'p9', 'p8', 'p7', 'p6', 'p5', 'p4', 'p3'],
    );
    expect(stage.items.map((b) => b.comic.pw).toList(), [
      'p10',
      'p9',
      'p8',
      'p7',
      'p6',
      'p5',
      'p4',
      'p3',
      'p0',
      'p1',
      'p2',
    ]);
    // 原始书架序号不变（绿色只改颜色和排序，不重编号）
    expect(stage.items.first.orderNumber, 11);
    expect(stage.items[3].orderNumber, 8);
    expect(stage.items.last.orderNumber, 3);
    expect(find.text('最近在读'), findsOneWidget);
  });

  testWidgets('书架搜索栏：只在书架内按名字 / 作者筛选，可清除', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    store.toggleShelf(
      const Comic(pw: 'a', name: '甲漫画', author: '作者A', status: '连载中'),
    );
    store.toggleShelf(
      const Comic(pw: 'b', name: '乙漫画', author: '作者B', status: '已完结'),
    );
    store.toggleShelf(
      const Comic(pw: 'c', name: '魔法少女', author: '作者C', status: '连载中'),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: Scaffold(body: ShelfPage(store: store)),
      ),
    );
    await tester.pumpAndSettle();

    // 搜索栏位于视图切换 / 排序行下方、筛选胶囊上方
    final field = find.byKey(const ValueKey('shelf-search-field'));
    expect(field, findsOneWidget);
    final toggleY = tester
        .getTopLeft(find.byKey(const ValueKey('shelf-view-grid')))
        .dy;
    final fieldY = tester.getTopLeft(field).dy;
    final filterY = tester
        .getTopLeft(find.byKey(const ValueKey('shelf-filter-all')))
        .dy;
    expect(toggleY < fieldY && fieldY < filterY, isTrue);

    // 列表视图方便核对结果
    await tester.tap(find.byKey(const ValueKey('shelf-view-list')));
    await tester.pumpAndSettle();
    expect(find.textContaining('甲漫画'), findsOneWidget);
    expect(find.textContaining('乙漫画'), findsOneWidget);
    expect(find.textContaining('魔法少女'), findsOneWidget);

    // 按作品名搜索
    await tester.enterText(field, '甲');
    await tester.pumpAndSettle();
    expect(find.textContaining('甲漫画'), findsOneWidget);
    expect(find.textContaining('乙漫画'), findsNothing);
    expect(find.textContaining('魔法少女'), findsNothing);
    // 标题总数保持全书架数量，搜索不删除收藏
    expect(find.text('我的书架 (3)'), findsOneWidget);
    expect(store.shelf.length, 3);

    // 切换到作者名模式：只按作者搜索
    await tester.tap(find.byKey(const ValueKey('shelf-search-type-author')));
    await tester.pumpAndSettle();
    await tester.enterText(field, '作者b');
    await tester.pumpAndSettle();
    expect(find.textContaining('乙漫画'), findsOneWidget);
    expect(find.textContaining('甲漫画'), findsNothing);
    expect(find.textContaining('魔法少女'), findsNothing);

    // 作品名模式下多关键词取交集，且可与筛选叠加
    await tester.tap(find.byKey(const ValueKey('shelf-search-type-title')));
    await tester.pumpAndSettle();
    await tester.enterText(field, '漫画 甲');
    await tester.pumpAndSettle();
    expect(find.textContaining('甲漫画'), findsOneWidget);
    expect(find.textContaining('乙漫画'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('shelf-filter-completed')));
    await tester.pumpAndSettle();
    expect(find.textContaining('甲漫画'), findsNothing);
    expect(find.textContaining('没有符合「已完结」条件与搜索「漫画 甲」的作品'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shelf-filter-all')));
    await tester.pumpAndSettle();
    expect(find.textContaining('甲漫画'), findsOneWidget);

    // 无匹配提示 + 清除搜索按钮
    await tester.enterText(field, '不存在');
    await tester.pumpAndSettle();
    expect(find.textContaining('书架里没有找到「不存在」'), findsOneWidget);
    await tester.tap(find.text('清除搜索'));
    await tester.pumpAndSettle();
    expect(find.textContaining('甲漫画'), findsOneWidget);
    expect(find.textContaining('乙漫画'), findsOneWidget);
    expect(find.textContaining('魔法少女'), findsOneWidget);

    // 点右侧 × 清除搜索
    await tester.enterText(field, '魔法');
    await tester.pumpAndSettle();
    expect(find.textContaining('魔法少女'), findsOneWidget);
    expect(find.textContaining('甲漫画'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('shelf-search-clear')));
    await tester.pumpAndSettle();
    expect(find.textContaining('甲漫画'), findsOneWidget);
    expect(find.textContaining('魔法少女'), findsOneWidget);
  });

  testWidgets('书架搜索忽略繁简差异：繁体与简体关键词都能互相命中', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    store.toggleShelf(
      const Comic(pw: 't', name: '總之就是非常可愛', author: '夢見', status: '連載中'),
    );
    store.toggleShelf(
      const Comic(pw: 's', name: '校园故事', author: '作者', status: '已完结'),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: Scaffold(body: ShelfPage(store: store)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shelf-view-list')));
    await tester.pumpAndSettle();

    final field = find.byKey(const ValueKey('shelf-search-field'));

    // 简体关键词匹配繁体作品名
    await tester.enterText(field, '总之');
    await tester.pumpAndSettle();
    expect(find.textContaining('總之就是非常可愛'), findsOneWidget);
    expect(find.textContaining('校园故事'), findsNothing);

    // 繁体关键词匹配简体作品名
    await tester.enterText(field, '校園');
    await tester.pumpAndSettle();
    expect(find.textContaining('校园故事'), findsOneWidget);
    expect(find.textContaining('總之就是非常可愛'), findsNothing);

    // 繁体作者名也能被简体关键词命中（切到作者名模式）
    await tester.tap(find.byKey(const ValueKey('shelf-search-type-author')));
    await tester.pumpAndSettle();
    await tester.enterText(field, '梦见');
    await tester.pumpAndSettle();
    expect(find.textContaining('總之就是非常可愛'), findsOneWidget);
    expect(find.textContaining('校园故事'), findsNothing);
  });

  testWidgets('书架搜索分类：作者名与标签多词取交集，标签仅手动输入', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    store.toggleShelf(
      const Comic(
        pw: 't1',
        name: '總之就是非常可愛',
        author: '夢見 / 春野',
        tags: ['愛情', '校園', '喜劇'],
        status: '連載中',
      ),
    );
    store.toggleShelf(
      const Comic(
        pw: 't2',
        name: '校园故事',
        author: '作者二',
        tags: ['校园', '日常'],
        status: '已完结',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: Scaffold(body: ShelfPage(store: store)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shelf-view-list')));
    await tester.pumpAndSettle();

    // 三个搜索类型选项齐全；标签模式不展示预设标签选项
    final field = find.byKey(const ValueKey('shelf-search-field'));
    expect(
      find.byKey(const ValueKey('shelf-search-type-title')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('shelf-search-type-author')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('shelf-search-type-tag')), findsOneWidget);
    final fieldY = tester.getTopLeft(field).dy;
    final typeY = tester
        .getTopLeft(find.byKey(const ValueKey('shelf-search-type-title')))
        .dy;
    final filterY = tester
        .getTopLeft(find.byKey(const ValueKey('shelf-filter-all')))
        .dy;
    expect(fieldY < typeY && typeY < filterY, isTrue);

    // 作品名模式不会命中作者名
    await tester.enterText(field, '作者二');
    await tester.pumpAndSettle();
    expect(find.textContaining('校园故事'), findsNothing);

    // 作者名模式：多个作者名用空格或逗号分隔取交集（繁简自动归一）
    await tester.tap(find.byKey(const ValueKey('shelf-search-type-author')));
    await tester.pumpAndSettle();
    await tester.enterText(field, '梦见，春野');
    await tester.pumpAndSettle();
    expect(find.textContaining('總之就是非常可愛'), findsOneWidget);
    expect(find.textContaining('校园故事'), findsNothing);
    await tester.enterText(field, '梦见 作者二');
    await tester.pumpAndSettle();
    expect(find.textContaining('總之就是非常可愛'), findsNothing);
    expect(find.textContaining('校园故事'), findsNothing);
    await tester.enterText(field, '作者二');
    await tester.pumpAndSettle();
    expect(find.textContaining('校园故事'), findsOneWidget);

    // 标签模式：只手动输入标签名（可多个，空格或逗号分隔取交集）
    await tester.tap(find.byKey(const ValueKey('shelf-search-type-tag')));
    await tester.pumpAndSettle();
    expect(find.textContaining('愛情'), findsNothing);
    await tester.enterText(field, '爱情 校园');
    await tester.pumpAndSettle();
    expect(find.textContaining('總之就是非常可愛'), findsOneWidget);
    expect(find.textContaining('校园故事'), findsNothing);
    await tester.enterText(field, '校園,日常');
    await tester.pumpAndSettle();
    expect(find.textContaining('總之就是非常可愛'), findsNothing);
    expect(find.textContaining('校园故事'), findsOneWidget);
    await tester.enterText(field, '愛情,日常');
    await tester.pumpAndSettle();
    expect(find.textContaining('總之就是非常可愛'), findsNothing);
    expect(find.textContaining('校园故事'), findsNothing);
  });
}
