import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/data/source_registry.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/models.dart';
import 'package:mangaku/ui/detail_page.dart';
import 'package:mangaku/ui/shelf_3d.dart';
import 'package:mangaku/ui/shelf_page.dart';
import 'package:mangaku/ui/theme.dart';

class _NewChapterSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_new',
    name: '新章节测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  final Map<String, List<Chapter>> chapterMap = {};

  /// 可选版本分组：key → 分组信息；为空表示单分组源。
  final Map<String, ChapterGroup> groups = {};
  final Map<String, List<Chapter>> groupChapters = {};
  String defaultGroupKey = '';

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
    if (groups.isEmpty) {
      return ChapterList(items: chapterMap[comic.pw] ?? const []);
    }
    final key = group.trim().isEmpty
        ? defaultGroupKey
        : (group == defaultGroupKey ? defaultGroupKey : group);
    return ChapterList(
      items: groupChapters[key] ?? const [],
      groups: groups.values.toList(),
      activeGroup: key,
    );
  }

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => const [];
}

SeenChapter _seen(String cid, String name, {String sourceId = ''}) =>
    SeenChapter.fromChapter(sourceId: sourceId, cid: cid, name: name);

void main() {
  late _NewChapterSource fake;

  setUp(() {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    fake = _NewChapterSource();
    SourceRegistry.instance.setTestSource(fake);
  });

  tearDown(() {
    SourceRegistry.instance.resetForTest();
  });

  group('Comic 已见集合与「有新章节」判定', () {
    test('加入时最新话进已见集合；只有「全部」最新话不在集合里才算有新章节', () {
      const base = Comic(pw: 'p1', name: '作品', sourceId: 's1');
      expect(base.hasLatestChapter, isFalse);
      expect(base.hasNewChapters, isFalse);

      // 加入书架时最新话为第3话：基准进已见集合，不提示
      final added = base
          .withLatestChapter(cid: 'c3', chapterName: '第3话', chapterCount: 3)
          .resetForShelf();
      expect(added.latestChapterCid, 'c3');
      expect(added.latestChapterCount, 3);
      expect(added.seenChapters.length, 1);
      expect(added.seenChapters.single.cid, 'c3');
      expect(added.isLatestSeen, isTrue);
      expect(added.hasNewChapters, isFalse);

      // JSON 往返保留已见集合、章节数与待确认回退
      final json = added.toJson();
      expect(json['latestChapterCount'], 3);
      expect((json['seen'] as List).length, 1);
      final restored = Comic.fromJson(json);
      expect(restored.latestChapterCount, 3);
      expect(restored.seenChapters.single.cid, 'c3');
      expect(restored.seenChapters.single.name, '第3话');
      expect(restored.hasNewChapters, isFalse);

      // 加入后「全部」更新到第4话：最新话不在已见集合 → 有新章节
      final updated = added.withLatestChapter(
        cid: 'c4',
        chapterName: '第4话',
        chapterCount: 4,
      );
      expect(updated.hasNewChapters, isTrue);
      // 就算进度停在旧章节 / 最新话也不影响判定（判定只看已见集合）
      expect(updated.seenChapters.single.cid, 'c3');
      expect(updated.hasNewChapters, isTrue);

      // 看完第4话（记入已见集合）：提示消失
      final seen4 = updated.withSeenChapter(
        SeenChapter.fromChapter(sourceId: 's1', cid: 'c4', name: '第4话'),
      );
      expect(seen4.hasNewChapters, isFalse);
      expect(seen4.seenChapters.first.cid, 'c4');
      // 写完第5话：再次提示
      expect(
        seen4
            .withLatestChapter(cid: 'c5', chapterName: '第5话', chapterCount: 5)
            .hasNewChapters,
        isTrue,
      );

      // 同来源 cid 变了但名称相同视为同一话；跨来源按归一化名称兜底
      final renamedCid = added.withLatestChapter(
        cid: 'c3-new',
        chapterName: '第3话',
        chapterCount: 3,
      );
      expect(renamedCid.hasNewChapters, isFalse);
      final cross = added
          .withLatestChapter(cid: 'x3', chapterName: '第3話', chapterCount: 3)
          .withSource('s2');
      expect(cross.hasNewChapters, isFalse);

      // 内容相同返回自身
      expect(
        identical(
          added.withLatestChapter(
            cid: 'c3',
            chapterName: '第3话',
            chapterCount: 3,
          ),
          added,
        ),
        isTrue,
      );
      expect(
        identical(added.withSeenChapter(_seen('c3', '第3话')), added),
        isTrue,
      );

      // withDetail / withSource 保留已见集合
      final withDetail = seen4.withDetail(
        const ComicDetail(status: '连载中', tags: ['校园']),
      );
      expect(withDetail.seenChapters.first.cid, 'c4');
      expect(withDetail.withSource('s2').seenChapters.first.cid, 'c4');
    });

    test('已见集合去重置顶、最多保留 20 条；确认下架后清理不在目录里的章节', () {
      var c = const Comic(pw: 'p1', name: '作品', sourceId: 's1');
      for (var i = 1; i <= 25; i++) {
        c = c.withSeenChapter(_seen('c$i', '第$i话', sourceId: 's1'));
      }
      expect(c.seenChapters.length, Comic.maxSeenChapters);
      expect(c.seenChapters.first.cid, 'c25');
      expect(c.seenChapters.any((s) => s.cid == 'c1'), isFalse);

      // 重复添加不变
      final again = c.withSeenChapter(_seen('c25', '第25话', sourceId: 's1'));
      expect(identical(again, c), isTrue);

      // 清理不在当前目录里的章节
      final pruned = c.withSeenPruned(const [
        Chapter(cid: 'c25', name: '第25话'),
        Chapter(cid: 'c24', name: '第24话'),
        Chapter(cid: 'c1', name: '第1话'),
      ]);
      expect(pruned.seenChapters.map((s) => s.cid).toList(), ['c25', 'c24']);

      // 移出再重新加入：清空旧已见集合，按当前最新话重建
      final readded = pruned
          .withLatestChapter(cid: 'c26', chapterName: '第26话', chapterCount: 26)
          .resetForShelf();
      expect(readded.seenChapters.length, 1);
      expect(readded.seenChapters.single.cid, 'c26');
      expect(readded.hasNewChapters, isFalse);
    });
  });

  group('LocalStore：加入、同步、回退确认与已看完标记', () {
    test('加入书架写入基准；移出后再加入按当前最新话重建、不沿用旧已见集合', () {
      final kv = MemoryKeyValueStore();
      final store = LocalStore(kv);
      const c = Comic(
        pw: 'p1',
        name: '作品',
        sourceId: 's1',
        latestChapterCid: 'c2',
        latestChapterName: '第2话',
        latestChapterCount: 2,
      );
      store.toggleShelf(c);
      expect(store.shelf.single.seenChapters.single.cid, 'c2');
      expect(store.shelf.single.hasNewChapters, isFalse);

      // 加入后更新到第3话并看完：已见集合有 c2、c3
      store.updateShelfComic(
        store.shelf.single.withLatestChapter(
          cid: 'c3',
          chapterName: '第3话',
          chapterCount: 3,
        ),
      );
      expect(store.shelf.single.hasNewChapters, isTrue);
      expect(
        store.markShelfChapterSeen(
          pw: 'p1',
          sourceId: 's1',
          cid: 'c3',
          chapterName: '第3话',
        ),
        isTrue,
      );
      expect(store.shelf.single.hasNewChapters, isFalse);
      expect(store.shelf.single.seenChapters.length, 2);

      // 重启后已见集合仍在
      final reopened = LocalStore(kv);
      expect(reopened.shelf.single.seenChapters.length, 2);
      expect(reopened.shelf.single.hasNewChapters, isFalse);

      // 移出书架后再加入：以当前最新话 c4 为基准，旧的 c2/c3 不再保留
      store.removeFromShelf('p1', sourceId: 's1');
      expect(store.shelf, isEmpty);
      const fresh = Comic(
        pw: 'p1',
        name: '作品',
        sourceId: 's1',
        latestChapterCid: 'c4',
        latestChapterName: '第4话',
        latestChapterCount: 4,
      );
      store.toggleShelf(fresh);
      expect(store.shelf.single.seenChapters.length, 1);
      expect(store.shelf.single.seenChapters.single.cid, 'c4');
      expect(store.shelf.single.hasNewChapters, isFalse);
    });

    test('普通更新立即生效；读旧章 / 非最新话不清除；未完读完不靠进度清除', () {
      final store = LocalStore(MemoryKeyValueStore());
      const base = Comic(
        pw: 'p1',
        name: '作品',
        sourceId: 's1',
        latestChapterCid: 'c2',
        latestChapterName: '第2话',
        latestChapterCount: 2,
      );
      store.toggleShelf(base);
      final updated = store.shelf.single.withLatestChapter(
        cid: 'c3',
        chapterName: '第3话',
        chapterCount: 3,
      );
      expect(store.updateShelfComic(updated), isTrue);
      expect(store.shelf.single.hasNewChapters, isTrue);

      // 保存旧章节 / 最新话的阅读进度（还没有看到最后一页）都不清除提醒
      store.saveProgress(
        'p1',
        sourceId: 's1',
        cid: 'c3',
        chapterName: '第3话',
        page: 0,
      );
      expect(store.shelf.single.hasNewChapters, isTrue);

      // 只读完旧章节第2话：不清除
      expect(
        store.markShelfChapterSeen(
          pw: 'p1',
          sourceId: 's1',
          cid: 'c2',
          chapterName: '第2话',
        ),
        isFalse,
      );
      expect(store.shelf.single.hasNewChapters, isTrue);

      // 读完最新第3话：记入已见集合后清除
      expect(
        store.markShelfChapterSeen(
          pw: 'p1',
          sourceId: 's1',
          cid: 'c3',
          chapterName: '第3话',
        ),
        isTrue,
      );
      expect(store.shelf.single.hasNewChapters, isFalse);
      // 重复标记不再通知
      expect(
        store.markShelfChapterSeen(
          pw: 'p1',
          sourceId: 's1',
          cid: 'c3',
          chapterName: '第3话',
        ),
        isFalse,
      );

      // 回看旧章节（进度变回旧章）不会重新出现提醒
      store.saveProgress(
        'p1',
        sourceId: 's1',
        cid: 'c1',
        chapterName: '第1话',
        page: 0,
      );
      expect(store.shelf.single.hasNewChapters, isFalse);

      // 元数据更新不带最新话：保留快照与已见集合
      expect(
        store.updateShelfComic(
          const Comic(pw: 'p1', name: '作品', sourceId: 's1', status: '连载中'),
        ),
        isTrue,
      );
      expect(store.shelf.single.latestChapterCid, 'c3');
      expect(store.shelf.single.seenChapters.length, 2);
      expect(store.shelf.single.status, '连载中');
      // 内容不变时不再通知
      expect(store.updateShelfComic(store.shelf.single), isFalse);
    });

    test('下架回退需连续两次同步一致才接受；确认后清理已见并保留可读快照', () {
      final store = LocalStore(MemoryKeyValueStore());
      const base = Comic(
        pw: 'p1',
        name: '作品',
        sourceId: 's1',
        latestChapterCid: 'c2',
        latestChapterName: '第2话',
        latestChapterCount: 2,
      );
      store.toggleShelf(base);
      // 更新到第3话并看完：已见集合 c3、c2
      final c3 = store.shelf.single.withLatestChapter(
        cid: 'c3',
        chapterName: '第3话',
        chapterCount: 3,
      );
      store.updateShelfComic(c3);
      store.markShelfChapterSeen(
        pw: 'p1',
        sourceId: 's1',
        cid: 'c3',
        chapterName: '第3话',
      );
      expect(store.shelf.single.seenChapters.length, 2);

      const catalog2 = [
        Chapter(cid: 'c1', name: '第1话'),
        Chapter(cid: 'c2', name: '第2话'),
      ];
      final rollback = store.shelf.single.withLatestChapter(
        cid: 'c2',
        chapterName: '第2话',
        chapterCount: 2,
      );

      // 第一次同步到旧目录：视为可疑回退，保留原快照与提醒
      expect(store.updateShelfComic(rollback, catalog: catalog2), isTrue);
      expect(store.shelf.single.latestChapterCid, 'c3');
      expect(store.shelf.single.hasPendingRollback, isTrue);
      expect(store.shelf.single.hasNewChapters, isFalse);

      // 第二次回退结果不一致（恢复到第3话）：取消待确认
      final normal = store.shelf.single.withLatestChapter(
        cid: 'c3',
        chapterName: '第3话',
        chapterCount: 3,
      );
      store.updateShelfComic(
        normal,
        catalog: const [
          Chapter(cid: 'c1', name: '第1话'),
          Chapter(cid: 'c2', name: '第2话'),
          Chapter(cid: 'c3', name: '第3话'),
        ],
      );
      expect(store.shelf.single.pendingLatestCid, isEmpty);
      expect(store.shelf.single.latestChapterCid, 'c3');

      // 再次连续两次同步到第2话：确认下架
      store.updateShelfComic(rollback, catalog: catalog2);
      expect(store.shelf.single.latestChapterCid, 'c3');
      expect(store.updateShelfComic(rollback, catalog: catalog2), isTrue);
      expect(store.shelf.single.latestChapterCid, 'c2');
      expect(store.shelf.single.latestChapterCount, 2);
      expect(store.shelf.single.hasPendingRollback, isFalse);
      // 已下架的第3话从已见集合移除，只保留仍在目录里的第2话
      expect(store.shelf.single.seenChapters.map((s) => s.cid).toList(), [
        'c2',
      ]);
      expect(store.shelf.single.hasNewChapters, isFalse);

      // 第3话重新上架：不在已见集合里 → 重新提示
      store.updateShelfComic(
        store.shelf.single.withLatestChapter(
          cid: 'c3',
          chapterName: '第3话',
          chapterCount: 3,
        ),
        catalog: const [
          Chapter(cid: 'c1', name: '第1话'),
          Chapter(cid: 'c2', name: '第2话'),
          Chapter(cid: 'c3', name: '第3话'),
        ],
      );
      expect(store.shelf.single.latestChapterCid, 'c3');
      expect(store.shelf.single.hasNewChapters, isTrue);
    });

    test('未读完就下架：回退后不提示，重新上架再次提示', () {
      final store = LocalStore(MemoryKeyValueStore());
      store.toggleShelf(
        const Comic(
          pw: 'p1',
          name: '作品',
          sourceId: 's1',
          latestChapterCid: 'c2',
          latestChapterName: '第2话',
          latestChapterCount: 2,
        ),
      );
      store.updateShelfComic(
        store.shelf.single.withLatestChapter(
          cid: 'c3',
          chapterName: '第3话',
          chapterCount: 3,
        ),
      );
      expect(store.shelf.single.hasNewChapters, isTrue);
      const catalog2 = [
        Chapter(cid: 'c1', name: '第1话'),
        Chapter(cid: 'c2', name: '第2话'),
      ];
      final rollback = store.shelf.single.withLatestChapter(
        cid: 'c2',
        chapterName: '第2话',
        chapterCount: 2,
      );
      store.updateShelfComic(rollback, catalog: catalog2);
      store.updateShelfComic(rollback, catalog: catalog2);
      // 快照回到第2话（在已见集合里）→ 不提示
      expect(store.shelf.single.latestChapterCid, 'c2');
      expect(store.shelf.single.hasNewChapters, isFalse);

      // 第3话重新上架 → 重新提示
      store.updateShelfComic(
        store.shelf.single.withLatestChapter(
          cid: 'c3',
          chapterName: '第3话',
          chapterCount: 3,
        ),
      );
      expect(store.shelf.single.hasNewChapters, isTrue);
    });

    test('旧书架数据迁移：以旧加入基准建已见集合，进度停在最新话的补入已见', () {
      final kv = MemoryKeyValueStore();
      kv.setString(
        'shelf',
        '[{"pw":"p1","name":"作品","sourceId":"s1","latestChapterCid":"c3","latestChapterName":"第3话","addedLatestCid":"c2","addedLatestName":"第2话"},'
            '{"pw":"p2","name":"作品二","sourceId":"s1","latestChapterCid":"d3","latestChapterName":"第3话","addedLatestCid":"d2","addedLatestName":"第2话"}]',
      );
      kv.setString(
        'progress',
        '{"s1\\u0001p2":{"cid":"d3","page":4,"chapterName":"第3话","at":1}}',
      );
      final store = LocalStore(kv);
      final p1 = store.shelf.firstWhere((c) => c.pw == 'p1');
      // 旧基准 c2 建已见；进度不在最新话 → 第3话算新章节
      expect(p1.seenChapters.single.cid, 'c2');
      expect(p1.hasNewChapters, isTrue);
      // p2 进度已停在最新第3话 → 补入已见，不误报
      final p2 = store.shelf.firstWhere((c) => c.pw == 'p2');
      expect(p2.seenChapters.map((s) => s.cid).toSet(), {'d2', 'd3'});
      expect(p2.hasNewChapters, isFalse);
      // 迁移后旧字段清空，保存后的数据再读不重复迁移
      expect(p1.addedLatestCid, isEmpty);
      final reopened = LocalStore(kv);
      expect(
        reopened.shelf.firstWhere((c) => c.pw == 'p1').hasNewChapters,
        isTrue,
      );
      expect(
        reopened.shelf.firstWhere((c) => c.pw == 'p2').hasNewChapters,
        isFalse,
      );
    });

    test('换源迁移保留已见集合；新快照刷新后旧进度停在最新话则补入已见', () {
      final store = LocalStore(MemoryKeyValueStore());
      const from = Comic(
        pw: 'p1',
        name: '作品',
        sourceId: 's1',
        latestChapterCid: 'old3',
        latestChapterName: '第3话',
        latestChapterCount: 3,
      );
      store.toggleShelf(from);
      // 旧来源已更新到第4话（未完整看完，不在已见集合），进度停在第4话
      store.saveProgress(
        'p1',
        sourceId: 's1',
        cid: 'old4',
        chapterName: '第4话',
        page: 2,
      );
      const to = Comic(
        pw: 'p2',
        name: '作品',
        sourceId: 's2',
        sourceName: '源二',
        latestChapterCid: 'new4',
        latestChapterName: '第4話',
        latestChapterCount: 4,
      );
      expect(store.migrateComic(from, to), isTrue);
      final migrated = store.shelf.single;
      expect(migrated.sourceId, 's2');
      // 原有已见集合（旧来源第3话）保留，且新来源最新话（按名称匹配旧进度）补入已见
      expect(migrated.seenChapters.any((s) => s.cid == 'old3'), isTrue);
      expect(migrated.seenChapters.any((s) => s.cid == 'new4'), isTrue);
      expect(migrated.hasNewChapters, isFalse);
      expect(store.progress('p2', sourceId: 's2')!.page, 2);
    });
  });

  testWidgets('书架「有新章节」筛选：进度不会清除，完整看完最新话后才消失', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    // 倒序加入让书架顺序为 甲、乙、丙（toggleShelf 头插）
    // 甲加入时最新话为第2话（基准），之后更新了第3话 → 有新章节
    store.toggleShelf(
      const Comic(
        pw: 'a',
        name: '甲作品',
        sourceId: 'fake_new',
        sourceName: '新章节测试源',
        latestChapterCid: 'a2',
        latestChapterName: '第2话',
        latestChapterCount: 2,
      ),
    );
    // 乙加入时最新话就是第2话，没有更新 → 不算有新章节
    store.toggleShelf(
      const Comic(
        pw: 'b',
        name: '乙作品',
        sourceId: 'fake_new',
        sourceName: '新章节测试源',
        latestChapterCid: 'b2',
        latestChapterName: '第2话',
        latestChapterCount: 2,
      ),
    );
    // 丙加入时还没有最新话快照：首次同步记录基准，不算有新章节
    store.toggleShelf(
      const Comic(
        pw: 'c',
        name: '丙作品',
        sourceId: 'fake_new',
        sourceName: '新章节测试源',
      ),
    );
    fake.chapterMap['a'] = const [
      Chapter(cid: 'a1', name: '第1话'),
      Chapter(cid: 'a2', name: '第2话'),
      Chapter(cid: 'a3', name: '第3话'),
    ];
    fake.chapterMap['b'] = const [
      Chapter(cid: 'b1', name: '第1话'),
      Chapter(cid: 'b2', name: '第2话'),
    ];
    fake.chapterMap['c'] = const [Chapter(cid: 'c1', name: '第1话')];
    // 甲读到第1话；乙读到最新第2话（但未完整看完，仍以已见集合为准）
    store.saveProgress(
      'a',
      sourceId: 'fake_new',
      cid: 'a1',
      chapterName: '第1话',
      page: 0,
    );
    store.saveProgress(
      'b',
      sourceId: 'fake_new',
      cid: 'b2',
      chapterName: '第2话',
      page: 0,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: Scaffold(body: ShelfPage(store: store)),
      ),
    );
    await tester.pumpAndSettle();

    // 进入书架后自动刷新每个作品的最新话快照
    String latestOf(String pw) =>
        store.shelf.firstWhere((c) => c.pw == pw).latestChapterName;
    expect(latestOf('a'), '第3话');
    expect(latestOf('b'), '第2话');
    expect(latestOf('c'), '第1话');
    // 丙首次同步补写基准进已见集合，不算新章节
    expect(
      store.shelf.firstWhere((c) => c.pw == 'c').seenChapters.single.cid,
      'c1',
    );

    // 「有新章节」按钮插在「在读」和「连载中」之间
    final readingX = tester
        .getTopLeft(find.byKey(const ValueKey('shelf-filter-reading')))
        .dx;
    final newX = tester
        .getTopLeft(find.byKey(const ValueKey('shelf-filter-new')))
        .dx;
    final ongoingX = tester
        .getTopLeft(find.byKey(const ValueKey('shelf-filter-ongoing')))
        .dx;
    expect(readingX < newX && newX < ongoingX, isTrue);
    expect(find.text('有新章节 (1)'), findsOneWidget);

    // 点击后只显示加入后更新过章节的作品（甲）
    await tester.tap(find.byKey(const ValueKey('shelf-filter-new')));
    await tester.pumpAndSettle();
    final stage = tester.widget<Shelf3dStage>(find.byType(Shelf3dStage));
    expect(stage.items.map((b) => b.comic.pw).toList(), ['a']);

    // 切到列表视图：只列出甲，且甲带角标，乙 / 丙没有
    await tester.tap(find.byKey(const ValueKey('shelf-view-list')));
    await tester.pumpAndSettle();
    expect(find.textContaining('甲作品'), findsOneWidget);
    expect(find.textContaining('乙作品'), findsNothing);
    expect(find.textContaining('丙作品'), findsNothing);
    expect(find.byKey(const ValueKey('shelf-new-badge-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('shelf-new-badge-b')), findsNothing);
    expect(find.byKey(const ValueKey('shelf-new-badge-c')), findsNothing);
    expect(find.text('有新章节'), findsWidgets);

    // 甲读了第2话（旧章节）：仍算有新章节
    store.saveProgress(
      'a',
      sourceId: 'fake_new',
      cid: 'a2',
      chapterName: '第2话',
      page: 0,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('甲作品'), findsOneWidget);
    expect(find.text('有新章节 (1)'), findsOneWidget);

    // 只保存第3话的进度（还没看完）：仍算有新章节
    store.saveProgress(
      'a',
      sourceId: 'fake_new',
      cid: 'a3',
      chapterName: '第3话',
      page: 0,
    );
    await tester.pumpAndSettle();
    expect(find.text('有新章节 (1)'), findsOneWidget);

    // 完整看完最新第3话（记入已见集合）：有新章节消失，空态提示
    expect(
      store.markShelfChapterSeen(
        pw: 'a',
        sourceId: 'fake_new',
        cid: 'a3',
        chapterName: '第3话',
      ),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(find.text('有新章节'), findsOneWidget);
    expect(find.textContaining('甲作品'), findsNothing);
    expect(find.byKey(const ValueKey('shelf-new-badge-a')), findsNothing);
    expect(find.textContaining('没有符合「有新章节」条件'), findsOneWidget);
  });

  testWidgets('详情页显示最新章节，加入书架时一并保存并同步', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    fake.chapterMap['x1'] = const [
      Chapter(cid: 'x1', name: '第01话'),
      Chapter(cid: 'x2', name: '第02话'),
      Chapter(cid: 'x3', name: '第03话'),
    ];
    final store = LocalStore(MemoryKeyValueStore());

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: DetailPage(
          comic: const Comic(pw: 'x1', name: '测试作品'),
          store: store,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 详情页头部显示最新章节（目录最后一话）
    expect(find.byKey(const ValueKey('detail-latest-chapter')), findsOneWidget);
    expect(find.text('最新章节：第03话'), findsOneWidget);
    // 章节列表仍完整展示
    expect(find.text('第01话'), findsOneWidget);
    expect(find.text('第02话'), findsOneWidget);
    expect(find.text('第03话'), findsOneWidget);

    // 加入书架：以当时「全部」最新话（第03话）进已见集合，此时还不算有新章节
    await tester.tap(find.text('加入书架'));
    await tester.pumpAndSettle();
    final saved = store.shelf.single;
    expect(saved.latestChapterCid, 'x3');
    expect(saved.latestChapterName, '第03话');
    expect(saved.latestChapterCount, 3);
    expect(saved.seenChapters.length, 1);
    expect(saved.seenChapters.single.cid, 'x3');
    expect(saved.hasNewChapters, isFalse);

    // 已在书架的作品再次打开详情：最新章节同步回书架记录
    fake.chapterMap['x1'] = const [
      Chapter(cid: 'x1', name: '第01话'),
      Chapter(cid: 'x2', name: '第02话'),
      Chapter(cid: 'x3', name: '第03话'),
      Chapter(cid: 'x4', name: '第04话'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: DetailPage(
          key: const ValueKey('detail-reopen'),
          comic: saved,
          store: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('最新章节：第04话'), findsOneWidget);
    expect(store.shelf.single.latestChapterCid, 'x4');
    expect(store.shelf.single.latestChapterName, '第04话');
    expect(store.shelf.single.latestChapterCount, 4);
    // 加入后更新了新章节：已见集合仍是第03话 → 有新章节
    expect(store.shelf.single.seenChapters.single.cid, 'x3');
    expect(store.shelf.single.hasNewChapters, isTrue);
  });

  testWidgets('详情页切换子分组不改写书架；子分组下加入书架以「全部」最新话为基准', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    fake.defaultGroupKey = 'all';
    fake.groups['all'] = const ChapterGroup(key: 'all', name: '全部', count: 3);
    fake.groups['tankobon'] = const ChapterGroup(
      key: 'tankobon',
      name: '单行本',
      count: 2,
    );
    fake.groupChapters['all'] = const [
      Chapter(cid: 'a1', name: '第01话'),
      Chapter(cid: 'a2', name: '第02话'),
      Chapter(cid: 'a3', name: '第03话'),
    ];
    fake.groupChapters['tankobon'] = const [
      Chapter(cid: 't1', name: '单行本 第1卷'),
      Chapter(cid: 't2', name: '单行本 第2卷'),
    ];
    final store = LocalStore(MemoryKeyValueStore());

    // 甲已在书架：默认分组最新为第03话，已见集合为第03话
    const comicA = Comic(
      pw: 'a',
      name: '分组作品',
      sourceId: 'fake_new',
      sourceName: '新章节测试源',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: DetailPage(
          key: const ValueKey('detail-group'),
          comic: comicA,
          store: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('最新章节：第03话'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('chapter-group-tankobon')),
      findsOneWidget,
    );

    await tester.tap(find.text('加入书架'));
    await tester.pumpAndSettle();
    expect(store.shelf.single.latestChapterCid, 'a3');
    expect(store.shelf.single.latestChapterCount, 3);
    expect(store.shelf.single.seenChapters.single.cid, 'a3');

    // 切到单行本分组：目录显示单行本，但书架最新话 / 已见集合都不被改写
    await tester.tap(find.byKey(const ValueKey('chapter-group-tankobon')));
    await tester.pumpAndSettle();
    expect(find.text('单行本 第2卷'), findsOneWidget);
    expect(store.shelf.single.latestChapterCid, 'a3');
    expect(store.shelf.single.latestChapterName, '第03话');
    expect(store.shelf.single.latestChapterCount, 3);
    expect(store.shelf.single.seenChapters.length, 1);
    expect(store.shelf.single.hasNewChapters, isFalse);

    // 在子分组下加入另一部作品乙：基准仍取「全部」最新话（乙02），不取单行本卷 1
    fake.groupChapters['all'] = const [
      Chapter(cid: 'b1', name: '第01话'),
      Chapter(cid: 'b2', name: '第02话'),
    ];
    fake.groupChapters['tankobon'] = const [
      Chapter(cid: 'bt1', name: '单行本 第1卷'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuTheme(dark: true),
        home: DetailPage(
          key: const ValueKey('detail-group-b'),
          comic: const Comic(
            pw: 'b',
            name: '分组作品乙',
            sourceId: 'fake_new',
            sourceName: '新章节测试源',
          ),
          store: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chapter-group-tankobon')));
    await tester.pumpAndSettle();
    expect(find.text('单行本 第1卷'), findsOneWidget);
    await tester.tap(find.text('加入书架'));
    await tester.pumpAndSettle();
    final savedB = store.shelf.firstWhere((c) => c.pw == 'b');
    expect(savedB.latestChapterCid, 'b2');
    expect(savedB.latestChapterName, '第02话');
    expect(savedB.latestChapterCount, 2);
    expect(savedB.seenChapters.single.cid, 'b2');
    expect(savedB.hasNewChapters, isFalse);
  });
}
