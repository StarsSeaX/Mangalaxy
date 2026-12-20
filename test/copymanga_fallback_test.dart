import 'package:flutter_test/flutter_test.dart';

import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/copymanga_site_source.dart';
import 'package:mangaku/data/copymanga_source.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/models.dart';

const _apiCfg = SourceConfig(
  id: 'api_test',
  name: '接口测试',
  engine: SourceEngine.copymanga,
  hosts: ['https://api.test'],
);

/// 假网页通道：记录收到的参数并返回预设数据，不访问网络。
class _FakeWebSource extends CopymangaSiteSource {
  _FakeWebSource({
    this.failPages = false,
    this.failDetail = false,
    this.failChapters = false,
  }) : super(
         const SourceConfig(
           id: 'web_test',
           name: '网页测试',
           engine: SourceEngine.copymangaWeb,
           hosts: ['https://web.test'],
         ),
         directory: () async => const [],
       );

  static const pagesResult = [
    PageImage(index: 0, url: 'https://cdn.test/1.jpg'),
    PageImage(index: 1, url: 'https://cdn.test/2.jpg'),
  ];
  static const detailResult = ComicDetail(
    status: '已完结',
    updatedAt: '2026-12-01',
    brief: '网页简介',
    tags: ['冒险'],
  );
  static const chaptersResult = ChapterList(
    items: [Chapter(cid: 'w1', name: '网页第1话')],
    groups: [ChapterGroup(key: '全部', name: '全部', count: 1)],
    activeGroup: '全部',
  );

  final bool failPages;
  final bool failDetail;
  final bool failChapters;

  int pagesCalls = 0;
  int detailCalls = 0;
  int chaptersCalls = 0;
  final List<String> chapterGroups = [];

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async {
    pagesCalls++;
    if (failPages) throw const SourceException('网页通道失败');
    return pagesResult;
  }

  @override
  Future<ComicDetail?> detail(Comic comic) async {
    detailCalls++;
    if (failDetail) throw const SourceException('网页详情失败');
    return detailResult;
  }

  @override
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async {
    chaptersCalls++;
    chapterGroups.add(group);
    if (failChapters) throw const SourceException('网页目录失败');
    return chaptersResult;
  }
}

void main() {
  const comic = Comic(pw: 'demo', name: '示例作品');
  const ch1 = Chapter(cid: 'c1', name: '第1话');
  const ch2 = Chapter(cid: 'c2', name: '第2话');

  group('CopymangaSource 接口被限制时的网页通道兜底', () {
    test('页图接口风控 → 改走网页通道拿到同一话页图，冷却期内不再打接口', () async {
      final web = _FakeWebSource();
      var apiCalls = 0;
      final src = CopymangaSource(
        _apiCfg,
        webFallback: web,
        apiPages: (comic, chapter) async {
          apiCalls++;
          throw const RiskControlException('源站暂时限制了访问（测试）');
        },
      );

      final p1 = await src.pages(comic, ch1);
      expect(p1.map((e) => e.url).toList(), [
        'https://cdn.test/1.jpg',
        'https://cdn.test/2.jpg',
      ]);
      expect(p1.map((e) => e.index).toList(), [0, 1]);
      expect(apiCalls, 1);
      expect(web.pagesCalls, 1);

      // 冷却期内：另一话直接走网页通道，不再请求接口
      final p2 = await src.pages(comic, ch2);
      expect(p2, hasLength(2));
      expect(apiCalls, 1);
      expect(web.pagesCalls, 2);

      // 同一话命中缓存
      final cached = await src.pages(comic, ch1);
      expect(identical(cached, p1), isTrue);
      expect(web.pagesCalls, 2);
    });

    test('页图接口与网页通道都失败 → 抛出原始接口错误', () async {
      final web = _FakeWebSource(failPages: true);
      final src = CopymangaSource(
        _apiCfg,
        webFallback: web,
        apiPages: (comic, chapter) async {
          throw const RiskControlException('源站暂时限制了访问（原始原因）');
        },
      );

      await expectLater(
        src.pages(comic, ch1),
        throwsA(
          isA<RiskControlException>().having(
            (e) => e.message,
            'message',
            contains('原始原因'),
          ),
        ),
      );
      expect(web.pagesCalls, 1);
    });

    test('页图接口正常时不会调用网页通道', () async {
      final web = _FakeWebSource();
      final src = CopymangaSource(
        _apiCfg,
        webFallback: web,
        apiPages: (comic, chapter) async => const [
          PageImage(index: 0, url: 'https://api-cdn.test/a.jpg'),
        ],
      );

      final pages = await src.pages(comic, ch1);
      expect(pages.single.url, 'https://api-cdn.test/a.jpg');
      expect(web.pagesCalls, 0);
    });

    test('详情接口风控 → 改走网页通道读取状态 / 简介 / 标签', () async {
      final web = _FakeWebSource();
      var apiCalls = 0;
      final src = CopymangaSource(
        _apiCfg,
        webFallback: web,
        apiDetail: (comic) async {
          apiCalls++;
          throw const RiskControlException('源站暂时限制了访问（测试）');
        },
      );

      final d = await src.detail(comic);
      expect(d?.status, '已完结');
      expect(d?.updatedAt, '2026-12-01');
      expect(d?.brief, '网页简介');
      expect(d?.tags, ['冒险']);
      expect(apiCalls, 1);

      // 冷却期内再次取详情直接走网页
      await src.detail(comic);
      expect(apiCalls, 1);
      expect(web.detailCalls, 2);
    });

    test('详情接口与网页通道都失败 → 返回 null 不抛异常', () async {
      final web = _FakeWebSource(failDetail: true);
      final src = CopymangaSource(
        _apiCfg,
        webFallback: web,
        apiDetail: (comic) async =>
            throw const SourceException('接口挂了'),
      );
      expect(await src.detail(comic), isNull);
    });

    test('目录接口风控 → 改走网页通道并透传版本分组', () async {
      final web = _FakeWebSource();
      var apiCalls = 0;
      final src = CopymangaSource(
        _apiCfg,
        webFallback: web,
        apiChapters: (comic, {group = ''}) async {
          apiCalls++;
          throw const RiskControlException('源站暂时限制了访问（测试）');
        },
      );

      final cl = await src.chapters(comic);
      expect(cl.items.single.name, '网页第1话');
      expect(cl.activeGroup, '全部');
      expect(apiCalls, 1);
      expect(web.chapterGroups, ['']);

      await src.chapters(comic, group: '单行本');
      expect(apiCalls, 1);
      expect(web.chapterGroups, ['', '单行本']);
    });

    test('目录接口与网页通道都失败 → 合并两边的错误说明抛出', () async {
      final web = _FakeWebSource(failChapters: true);
      final src = CopymangaSource(
        _apiCfg,
        webFallback: web,
        apiChapters: (comic, {group = ''}) async =>
            throw const RiskControlException('接口受限'),
      );

      await expectLater(
        src.chapters(comic),
        throwsA(
          isA<SourceException>()
              .having((e) => e.message, 'message', contains('接口受限'))
              .having((e) => e.message, 'message', contains('网页通道兜底也失败')),
        ),
      );
    });
  });
}
