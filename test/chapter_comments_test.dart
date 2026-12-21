import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/comment_parser.dart';
import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/reader_prefs.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/data/source_registry.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/models.dart';
import 'package:mangaku/ui/reader_page.dart';
import 'package:mangaku/ui/theme.dart';

typedef _CommentsHandler = Future<ChapterCommentFeed?> Function(
  Comic comic,
  Chapter chapter, {
  int offset,
  int limit,
});

class _CommentsSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_comments',
    name: '评论测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  final _CommentsHandler? onComments;

  _CommentsSource({this.onComments});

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
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => const [
    PageImage(index: 0),
    PageImage(index: 1),
  ];

  @override
  Future<ChapterCommentFeed?> comments(
    Comic comic,
    Chapter chapter, {
    int offset = 0,
    int limit = 10,
  }) async {
    final handler = onComments;
    if (handler == null) return null;
    return handler(comic, chapter, offset: offset, limit: limit);
  }
}

void main() {
  setUp(() {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
  });

  tearDown(() {
    SourceRegistry.instance.resetForTest();
  });

  test('parseChapterCommentFeed 解析字段、过滤空评论并去重', () {
    final feed = parseChapterCommentFeed({
      'total': '3',
      'list': [
        {
          'id': 1,
          'user_name': '甲',
          'user_avatar': 'https://a/1.jpg',
          'comment': '好看',
          'create_at': '2026-11-24 09:32:35',
        },
        {'id': 2, 'user_name': '乙', 'user_avatar': '', 'comment': '   '},
        {'id': 1, 'user_name': '甲', 'comment': '好看'},
        {'uuid': 'c-3', 'message': '第二条', 'avatar': 'https://a/3.jpg'},
      ],
    });
    expect(feed.total, 3);
    expect(feed.comments.length, 2);
    expect(feed.comments[0].id, '1');
    expect(feed.comments[0].userName, '甲');
    expect(feed.comments[0].avatarUrl, 'https://a/1.jpg');
    expect(feed.comments[0].message, '好看');
    expect(feed.comments[0].createdAt, '2026-11-24 09:32:35');
    expect(feed.comments[1].id, 'c-3');
    expect(feed.comments[1].message, '第二条');
    expect(feed.comments[1].avatarUrl, 'https://a/3.jpg');
  });

  test('parseChapterCommentFeed 缺 total 时按条目数兜底', () {
    final feed = parseChapterCommentFeed({
      'list': [
        {'id': 1, 'comment': '只有一条'},
      ],
    });
    expect(feed.total, 1);
    expect(feed.comments.single.message, '只有一条');
    final empty = parseChapterCommentFeed({'total': 0, 'list': []});
    expect(empty.isEmpty, isTrue);
    expect(empty.total, 0);
  });

  Future<void> pumpReader(WidgetTester tester, LocalStore store) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMangaKuThemeFor(store.themeId),
        home: ReaderPage(
          comic: const Comic(pw: 'c1', name: '评论测试漫画', author: '作者甲'),
          chapter: const Chapter(cid: 'ch1', name: '第1话'),
          chapterIndex: 0,
          chapters: const [Chapter(cid: 'ch1', name: '第1话')],
          startPage: 0,
          store: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('长条模式：章末展示来源评论，可加载更多，不提供写评论入口', (tester) async {
    final offsets = <int>[];
    final fake = _CommentsSource(
      onComments: (comic, chapter, {offset = 0, limit = 10}) async {
        offsets.add(offset);
        if (offset == 0) {
          return const ChapterCommentFeed(
            total: 3,
            comments: [
              ChapterComment(id: '1', message: '太好看了', userName: '甲'),
              ChapterComment(id: '2', message: '更新快点', userName: '乙'),
            ],
          );
        }
        return const ChapterCommentFeed(
          total: 3,
          comments: [ChapterComment(id: '3', message: '期待下一话', userName: '丙')],
        );
      },
    );
    SourceRegistry.instance.setTestSource(fake);
    final store = LocalStore(MemoryKeyValueStore());
    store.updateReaderPrefs(
      (p) => p.copyWith(readingDirection: ReaderReadingDirection.topToBottom),
    );

    await pumpReader(tester, store);

    // 长条模式按页懒加载，先滚到章末评论尾页
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -6000),
      6000,
    );
    await tester.pumpAndSettle();

    expect(find.text('读者评论'), findsOneWidget);
    expect(find.text('共 3 条'), findsOneWidget);
    expect(find.text('太好看了'), findsOneWidget);
    expect(find.text('更新快点'), findsOneWidget);
    expect(find.textContaining('加载更多评论（已显示 2 / 3）'), findsOneWidget);
    // 只展示评论，没有输入框或发送按钮
    expect(find.byType(TextField), findsNothing);
    expect(find.text('发送'), findsNothing);
    expect(offsets, [0]);

    await tester.ensureVisible(
      find.byKey(const ValueKey('reader-comments-more')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reader-comments-more')));
    await tester.pumpAndSettle();
    expect(offsets, [0, 2]);
    expect(find.text('期待下一话'), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-comments-more')), findsNothing);
  });

  testWidgets('翻页模式：最后一页之后可翻到评论尾页，进度仍按图片页数', (tester) async {
    final fake = _CommentsSource(
      onComments: (comic, chapter, {offset = 0, limit = 10}) async =>
          const ChapterCommentFeed(
            total: 1,
            comments: [ChapterComment(id: '1', message: '这一话很精彩')],
          ),
    );
    SourceRegistry.instance.setTestSource(fake);
    final store = LocalStore(MemoryKeyValueStore());
    store.updateReaderPrefs(
      (p) => p.copyWith(readingDirection: ReaderReadingDirection.leftToRight),
    );

    await pumpReader(tester, store);
    expect(find.textContaining('1/2'), findsOneWidget);

    // 翻到第 2 页
    await tester.drag(find.byType(PageView), const Offset(-700, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('2/2'), findsOneWidget);

    // 再翻一页进入章末评论
    await tester.drag(find.byType(PageView), const Offset(-700, 0));
    await tester.pumpAndSettle();
    expect(find.text('读者评论'), findsOneWidget);
    expect(find.text('这一话很精彩'), findsOneWidget);
    expect(find.textContaining('2/2'), findsOneWidget);
  });

  testWidgets('数据源不提供评论或没有评论时不展示评论区', (tester) async {
    // 不重写 comments：默认返回 null（源不支持评论）
    SourceRegistry.instance.setTestSource(_CommentsSource());
    final store = LocalStore(MemoryKeyValueStore());
    store.updateReaderPrefs(
      (p) => p.copyWith(readingDirection: ReaderReadingDirection.topToBottom),
    );
    await pumpReader(tester, store);
    expect(find.byKey(const ValueKey('reader-comments-section')), findsNothing);
    expect(find.text('读者评论'), findsNothing);

    // 源支持评论但返回空列表：同样不展示
    SourceRegistry.instance.setTestSource(
      _CommentsSource(
        onComments: (comic, chapter, {offset = 0, limit = 10}) async =>
            const ChapterCommentFeed(total: 0, comments: []),
      ),
    );
    await pumpReader(tester, store);
    expect(find.byKey(const ValueKey('reader-comments-section')), findsNothing);
    expect(find.text('读者评论'), findsNothing);
  });
}
