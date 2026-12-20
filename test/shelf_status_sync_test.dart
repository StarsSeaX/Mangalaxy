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

class _FakeStatusSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_status',
    name: '状态测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  int detailCalls = 0;
  bool failDetail = false;
  final Map<String, ComicDetail> details = {};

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
        items: [Chapter(cid: 'c1', name: '第1话')],
      );

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => const [];

  @override
  Future<ComicDetail?> detail(Comic comic) async {
    detailCalls++;
    if (failDetail) throw const RiskControlException('源站暂时限制了访问');
    return details[comic.pw];
  }
}

void main() {
  late _FakeStatusSource fake;

  setUp(() {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    fake = _FakeStatusSource();
    SourceRegistry.instance.setTestSource(fake);
  });

  tearDown(() {
    SourceRegistry.instance.resetForTest();
  });

  test('updateShelfComic：合并状态 / 简介 / 标签并持久化，空字段不覆盖', () {
    final kv = MemoryKeyValueStore();
    final store = LocalStore(kv);
    const base = Comic(
      pw: 'p1',
      name: '作品',
      author: '作者',
      brief: '旧简介',
      tags: ['旧标签'],
      sourceId: 's1',
      sourceName: '源',
    );
    store.toggleShelf(base);

    expect(
      store.updateShelfComic(
        base.withDetail(
          const ComicDetail(status: '連載中', brief: '新简介', tags: ['奇幻']),
        ),
      ),
      isTrue,
    );
    final saved = store.shelf.single;
    expect(saved.status, '连载中');
    expect(saved.brief, '新简介');
    expect(saved.tags, ['奇幻']);
    expect(saved.sourceId, 's1');
    expect(saved.sourceName, '源');
    expect(saved.author, '作者');

    // 内容相同：不通知、不重复保存
    var notified = 0;
    store.addListener(() => notified++);
    expect(store.updateShelfComic(saved), isFalse);
    expect(notified, 0);

    // 重启后仍在
    final reopened = LocalStore(kv);
    expect(reopened.shelf.single.status, '连载中');
    expect(reopened.shelf.single.tags, ['奇幻']);

    // 不在书架的作品返回 false
    expect(
      store.updateShelfComic(const Comic(pw: 'nope', name: '不存在')),
      isFalse,
    );
  });

  testWidgets('进入书架自动补连载状态，连载中 / 已完结筛选能显示对应作品', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    store.toggleShelf(
      const Comic(
        pw: 'a',
        name: '甲漫画',
        author: '作者A',
        sourceId: 'fake_status',
        sourceName: '状态测试源',
      ),
    );
    store.toggleShelf(
      const Comic(
        pw: 'b',
        name: '乙漫画',
        author: '作者B',
        sourceId: 'fake_status',
        sourceName: '状态测试源',
      ),
    );
    fake.details['a'] = const ComicDetail(status: '連載中', updatedAt: '2026-12-20');
    fake.details['b'] = const ComicDetail(status: '已完結', updatedAt: '2026-11-01');

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: Scaffold(body: ShelfPage(store: store)),
      ),
    );
    await tester.pumpAndSettle();

    expect(fake.detailCalls, 2);
    // 繁体状态写入书架时统一归一成简体
    expect(store.shelf.map((c) => c.status).toSet(), {'连载中', '已完结'});

    // 筛选「连载中」：只显示甲
    await tester.tap(find.byKey(const ValueKey('shelf-filter-ongoing')));
    await tester.pumpAndSettle();
    expect(find.text('甲漫画'), findsOneWidget);
    expect(find.text('乙漫画'), findsNothing);

    // 筛选「已完结」：只显示乙
    await tester.tap(find.byKey(const ValueKey('shelf-filter-completed')));
    await tester.pumpAndSettle();
    expect(find.text('乙漫画'), findsOneWidget);
    expect(find.text('甲漫画'), findsNothing);
  });

  testWidgets('状态获取失败时展示重试入口，点「重新获取」后恢复筛选', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    store.toggleShelf(
      const Comic(
        pw: 'a',
        name: '甲漫画',
        sourceId: 'fake_status',
        sourceName: '状态测试源',
      ),
    );
    fake.failDetail = true;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: Scaffold(body: ShelfPage(store: store)),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.shelf.single.status, isEmpty);

    await tester.tap(find.byKey(const ValueKey('shelf-filter-ongoing')));
    await tester.pumpAndSettle();
    expect(find.textContaining('还没获取到连载状态'), findsOneWidget);

    // 恢复后点重试：重新拉详情并写入书架
    fake.failDetail = false;
    fake.details['a'] = const ComicDetail(status: '连载中');
    await tester.tap(find.text('重新获取'));
    await tester.pumpAndSettle();

    expect(store.shelf.single.status, '连载中');
    expect(find.text('甲漫画'), findsOneWidget);
  });

  testWidgets('详情页加载完成后加入书架：状态 / 简介 / 标签一并保存', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    fake.details['x1'] = const ComicDetail(
      status: '連載中',
      updatedAt: '2026-12-20',
      brief: '详情简介',
      tags: ['校园'],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: DetailPage(
          comic: const Comic(pw: 'x1', name: '作品一'),
          store: store,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('加入书架'));
    await tester.pumpAndSettle();

    final saved = store.shelf.single;
    expect(saved.status, '连载中');
    expect(saved.brief, '详情简介');
    expect(saved.tags, ['校园']);
  });

  testWidgets('已在书架的作品打开详情后，状态同步回书架记录', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    const shelfComic = Comic(
      pw: 'x1',
      name: '作品一',
      sourceId: 'fake_status',
      sourceName: '状态测试源',
    );
    store.toggleShelf(shelfComic);
    fake.details['x1'] = const ComicDetail(status: '已完结');

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: DetailPage(comic: shelfComic, store: store),
      ),
    );
    await tester.pumpAndSettle();

    expect(store.shelf.single.status, '已完结');
  });
}
