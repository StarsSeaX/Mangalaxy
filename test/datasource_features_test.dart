import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:mangaku/data/copymanga_source.dart';
import 'package:mangaku/data/download_manager.dart';
import 'package:mangaku/data/image_cache.dart';
import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/models.dart';
import 'package:mangaku/data/comic_source.dart';

class _FakeSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_test',
    name: '测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  @override
  SourceConfig get config => _cfg;

  @override
  Future<List<Comic>> discover(int offset, int limit, bool onlyChinese) async => const [];

  @override
  Future<List<Comic>> search(String query, int offset, int limit, {SearchType type = SearchType.title}) async => const [];

  @override
  Future<List<RankItem>> ranking(RankBoard board, int limit) async => const [];

  @override
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async => const ChapterList();

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => const [
        PageImage(index: 0, url: 'https://img.test/p0.jpg'),
        PageImage(index: 1, url: 'https://img.test/p1.jpg'),
      ];

  @override
  Map<String, String>? imageHeaders(String url) => const {'X-Test': '1'};
}

void main() {
  group('搜索历史', () {
    test('去重、上限 12、移除、清空并持久化', () {
      final kv = MemoryKeyValueStore();
      final store = LocalStore(kv);
      expect(store.searchHistory, isEmpty);

      for (var i = 0; i < 15; i++) {
        store.addSearchHistory('词$i');
      }
      expect(store.searchHistory.length, LocalStore.searchHistoryLimit);
      expect(store.searchHistory.first, '词14');
      expect(store.searchHistory.last, '词3');
      expect(store.searchHistory, isNot(contains('词0')));

      store.addSearchHistory('词10');
      expect(store.searchHistory.first, '词10');
      expect(store.searchHistory.where((e) => e == '词10').length, 1);
      expect(store.searchHistory.length, 12);

      final reloaded = LocalStore(kv);
      expect(reloaded.searchHistory, store.searchHistory);

      store.removeSearchHistory('词10');
      expect(store.searchHistory, isNot(contains('词10')));
      expect(LocalStore(kv).searchHistory, isNot(contains('词10')));

      store.clearSearchHistory();
      expect(store.searchHistory, isEmpty);
      expect(LocalStore(kv).searchHistory, isEmpty);
    });

    test('空词与首尾空白不入库', () {
      final store = LocalStore(MemoryKeyValueStore());
      store.addSearchHistory('   ');
      expect(store.searchHistory, isEmpty);
      store.addSearchHistory('  海贼王  ');
      expect(store.searchHistory, ['海贼王']);
    });
  });

  group('图片磁盘缓存', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('mangalaxy_cache_');
    });

    tearDown(() async {
      await ImageCacheManager.instance.resetForTest();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('命中缓存不重复下载、LRU 淘汰、清空', () async {
      final cache = ImageCacheManager.instance;
      final calls = <String>[];
      final headersSeen = <Map<String, String>>[];
      await cache.init(
        dir,
        maxBytes: 6,
        fetcher: (url, headers) async {
          calls.add(url);
          headersSeen.add(Map.of(headers));
          return [1, 2, 3, 4];
        },
      );
      expect(cache.isReady, isTrue);

      final f1 = await cache.fileFor('https://x/a.jpg', headers: const {'A': 'B'});
      expect(await f1.length(), 4);
      expect(calls, ['https://x/a.jpg']);
      expect(headersSeen.single['A'], 'B');
      expect(cache.totalBytes, 4);
      expect(cache.fileCount, 1);
      expect(cache.syncFile('https://x/a.jpg')?.path, f1.path);

      // 二次读取走缓存，不再请求
      await cache.fileFor('https://x/a.jpg');
      expect(calls.length, 1);

      // 再加一张超过容量（8 > 6），淘汰最旧的 a
      final f2 = await cache.fileFor('https://x/b.jpg');
      expect(f2.existsSync(), isTrue);
      expect(cache.totalBytes, 4);
      expect(cache.fileCount, 1);
      expect(cache.syncFile('https://x/a.jpg'), isNull);
      expect(f1.existsSync(), isFalse);

      // a 被淘汰后再取会重新下载
      await cache.fileFor('https://x/a.jpg');
      expect(calls.length, 3);

      final epoch = cache.epoch;
      await cache.clear();
      expect(cache.totalBytes, 0);
      expect(cache.fileCount, 0);
      expect(cache.epoch, greaterThan(epoch));
      expect(await dir.exists(), isTrue);
      expect(await dir.list().isEmpty, isTrue);
    });

    test('格式化大小', () {
      expect(ImageCacheManager.formatBytes(512), '512 B');
      expect(ImageCacheManager.formatBytes(2048), '2.0 KB');
      expect(ImageCacheManager.formatBytes(3 * 1024 * 1024), '3.0 MB');
    });
  });

  group('离线下载管理', () {
    late Directory docs;
    late MemoryKeyValueStore kv;
    final manager = DownloadManager.instance;
    final fakeSource = _FakeSource();
    final comic = const Comic(pw: 'abc', name: '测试漫画');
    final chapter = const Chapter(cid: 'ch1', name: '第1话');

    setUp(() async {
      docs = await Directory.systemTemp.createTemp('mangalaxy_dl_');
      kv = MemoryKeyValueStore();
    });

    tearDown(() async {
      await manager.resetForTest();
      if (await docs.exists()) await docs.delete(recursive: true);
    });

    test('下载一话落盘、可离线取页、删除清理', () async {
      final fetched = <String>[];
      await manager.init(
        kv,
        docs,
        fetcher: (url, headers) async {
          fetched.add(url);
          expect(headers['X-Test'], '1');
          return [9, 9, 9];
        },
      );
      expect(manager.enqueue(comic, chapter, source: fakeSource), isTrue);
      expect(manager.isDone(comic.pw, chapter.cid), isFalse);
      expect(manager.activeCount, 1);

      await manager.whenIdle();
      final task = manager.taskFor(comic.pw, chapter.cid)!;
      expect(task.state, DownloadState.done);
      expect(task.totalPages, 2);
      expect(task.donePages, 2);
      expect(task.progress, 1);
      expect(manager.doneCount, 1);
      expect(manager.activeCount, 0);
      expect(fetched, ['https://img.test/p0.jpg', 'https://img.test/p1.jpg']);

      final paths = manager.localPages(comic.pw, chapter.cid);
      expect(paths, isNotNull);
      expect(paths!.length, 2);
      for (final p in paths) {
        expect(File(p).existsSync(), isTrue);
        expect(await File(p).readAsBytes(), [9, 9, 9]);
      }
      expect(kv.getString('downloads'), isNotNull);
      expect(kv.getString('downloads')!, contains('测试漫画'));

      // 已完成再点不会重复入队
      expect(manager.enqueue(comic, chapter, source: fakeSource), isFalse);

      // 模拟重启后重新加载：已完成任务与离线文件仍在
      await manager.init(
        kv,
        docs,
        fetcher: (url, headers) async => [9, 9, 9],
      );
      expect(manager.isDone(comic.pw, chapter.cid), isTrue);
      expect(manager.localPages(comic.pw, chapter.cid)?.length, 2);

      await manager.delete(manager.taskFor(comic.pw, chapter.cid)!.id);
      expect(manager.taskFor(comic.pw, chapter.cid), isNull);
      expect(manager.localPages(comic.pw, chapter.cid), isNull);
      expect(manager.doneCount, 0);
    });

    test('失败保留原因，可重试成功', () async {
      var failSecond = true;
      final fetched = <String>[];
      await manager.init(
        kv,
        docs,
        fetcher: (url, headers) async {
          fetched.add(url);
          if (failSecond && url.endsWith('/p1.jpg')) {
            throw const FormatException('测试失败');
          }
          return [1, 2];
        },
      );

      expect(manager.enqueue(comic, chapter, source: fakeSource), isTrue);
      await manager.whenIdle();
      var task = manager.taskFor(comic.pw, chapter.cid)!;
      expect(task.state, DownloadState.failed);
      expect(task.error, contains('测试失败'));
      expect(task.donePages, 1);
      expect(manager.localPages(comic.pw, chapter.cid), isNull);

      failSecond = false;
      fetched.clear();
      expect(manager.enqueue(comic, chapter, source: fakeSource), isTrue);
      await manager.whenIdle();
      task = manager.taskFor(comic.pw, chapter.cid)!;
      expect(task.state, DownloadState.done);
      expect(task.donePages, 2);
      // 重试会清掉旧的不完整文件并完整重下
      expect(fetched, ['https://img.test/p0.jpg', 'https://img.test/p1.jpg']);
      expect(manager.localPages(comic.pw, chapter.cid)?.length, 2);
    });

    test('上次中断的下载在启动时标记为失败', () async {
      final raw = jsonEncode([
        {
          'id': DownloadManager.taskId(comic.pw, chapter.cid),
          'comic': comic.toJson(),
          'chapter': chapter.toJson(),
          'sourceId': fakeSource.id,
          'state': 'downloading',
          'donePages': 1,
          'totalPages': 3,
          'error': '',
          'updatedAt': 1,
        }
      ]);
      await kv.setString('downloads', raw);
      await manager.init(kv, docs, fetcher: (url, headers) async => [1]);
      final task = manager.taskFor(comic.pw, chapter.cid)!;
      expect(task.state, DownloadState.failed);
      expect(task.error, '下载中断');
      expect(task.totalPages, 3);
    });
  });

  group('拷贝 v3 筛选目录解析', () {
    test('题材 / 分类 / 排序分组与默认排序', () {
      final catalog = CopymangaSource.parseFilterCatalog({
        'theme': [
          {'name': '愛情', 'path_word': 'aiqing'},
          {'name': '冒險', 'path_word': 'maoxian'},
          {'name': '', 'path_word': 'bad'},
        ],
        'top': [
          {'name': '日漫', 'path_word': 'japan'},
          {'name': '已完結', 'path_word': 'finish'},
        ],
        'ordering': [
          {'name': '更新時間', 'path_word': 'datetime_updated'},
          {'name': '熱度', 'path_word': 'popular'},
        ],
      });
      expect(catalog.isEmpty, isFalse);
      expect(catalog.groups.map((g) => g.key).toList(), ['theme', 'top', 'ordering']);
      expect(catalog.groups[0].options.map((e) => e.label).toList(), ['愛情', '冒險']);
      expect(catalog.groups[0].allowEmpty, isTrue);
      expect(catalog.groups[2].allowEmpty, isFalse);
      expect(catalog.defaults, {'ordering': 'popular'});
    });

    test('缺少 ordering 时默认选中第一个选项', () {
      final catalog = CopymangaSource.parseFilterCatalog({
        'theme': [
          {'name': '奇幻', 'path_word': 'qihuan'}
        ],
        'ordering': [
          {'name': '更新時間', 'path_word': 'datetime_updated'}
        ],
      });
      expect(catalog.defaults, {'ordering': 'datetime_updated'});
      expect(catalog.groups.length, 2);
    });

    test('空数据返回空目录', () {
      final catalog = CopymangaSource.parseFilterCatalog(const {});
      expect(catalog.isEmpty, isTrue);
      expect(catalog.groups, isEmpty);
    });
  });
}
