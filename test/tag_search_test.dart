import 'package:flutter_test/flutter_test.dart';

import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/criteria_search.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/models.dart';

class _CriteriaFakeSource extends ComicSource {
  static const _cfg = SourceConfig(
    id: 'fake_criteria',
    name: '组合搜索测试源',
    engine: SourceEngine.copymanga,
    hosts: ['https://fake.test'],
  );

  final List<String> authorCalls = [];
  final List<String> tagCalls = [];
  final List<String> detailCalls = [];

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
  Future<List<Comic>> searchAuthor(
    String author,
    int offset,
    int limit, {
    String authorKey = '',
  }) async {
    authorCalls.add('$author::$authorKey');
    if (offset > 0) return const [];
    return const [
      Comic(pw: 'a1', name: '作品一', author: '作者甲'),
      Comic(pw: 'a2', name: '作品二', author: '作者甲'),
      Comic(pw: 'a3', name: '作品三', author: '作者甲'),
    ];
  }

  @override
  Future<List<Comic>> searchTag(String tag, int offset, int limit) async {
    tagCalls.add(tag);
    if (offset > 0) return const [];
    // 模拟标签列表不完整：只返回了作品二
    return const [Comic(pw: 'a2', name: '作品二')];
  }

  @override
  Future<ComicDetail?> detail(Comic comic) async {
    detailCalls.add(comic.pw);
    return switch (comic.pw) {
      'a1' => const ComicDetail(tags: ['百合', '校園']),
      'a2' => const ComicDetail(tags: ['百合']),
      'a3' => const ComicDetail(tags: ['百合', '校园']),
      _ => null,
    };
  }

  @override
  Future<List<RankItem>> ranking(RankBoard board, int limit) async => const [];

  @override
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async =>
      const ChapterList(items: []);

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async => const [];
}

List<Comic> _page(List<String> ids, int offset, int limit) {
  final out = <Comic>[];
  for (var i = offset; i < ids.length && out.length < limit; i++) {
    out.add(Comic(pw: ids[i], name: '作品 ${ids[i]}'));
  }
  return out;
}

void main() {
  test('标签名归一化：繁简与空白视为同一标签', () {
    expect(normalizeTagName('愛情'), '爱情');
    expect(normalizeTagName(' 校園 '), '校园');
    expect(normalizeTagName('校园'), '校园');
    expect(normalizeTagName('奇幻'), '奇幻');
    // 覆盖常用繁体字（不再局限于少量标签用字）
    expect(normalizeTagName('總之就是非常可愛'), '总之就是非常可爱');
    expect(normalizeTagName('校園故事'), '校园故事');
    expect(normalizeTagName('這個人說'), '这个人说');
    // 简体输入保持不变
    expect(normalizeTagName('总之就是非常可爱'), '总之就是非常可爱');
  });

  test('FeedIntersection：多个条件按作品取交集，翻页与上限生效', () async {
    final a = List.generate(80, (i) => 'w$i');
    final b = List.generate(80, (i) => 'w${i * 2}');
    final calls = <String>[];
    final inter = FeedIntersection(
      [
        (off, lim) {
          calls.add('a:$off:$lim');
          return Future.value(_page(a, off, lim));
        },
        (off, lim) {
          calls.add('b:$off:$lim');
          return Future.value(_page(b, off, lim));
        },
      ],
      pageSize: 20,
      maxItemsPerFeed: 80,
    );

    final first = await inter.slice(0, 10);
    expect(first.map((c) => c.pw), [
      'w0',
      'w2',
      'w4',
      'w6',
      'w8',
      'w10',
      'w12',
      'w14',
      'w16',
      'w18',
    ]);
    final second = await inter.slice(10, 10);
    expect(second.map((c) => c.pw), [
      'w20',
      'w22',
      'w24',
      'w26',
      'w28',
      'w30',
      'w32',
      'w34',
      'w36',
      'w38',
    ]);
    // 第一次拉取后已有缓存：翻页不需要从 offset 0 重拉
    expect(calls.where((c) => c.startsWith('a:0:')).length, 1);
    expect(calls.where((c) => c.startsWith('b:0:')).length, 1);
  });

  test('FeedIntersection：空列表或完全不相交返回空', () async {
    final empty = FeedIntersection([
      (off, lim) => Future.value(const <Comic>[]),
    ]);
    expect(await empty.slice(0, 10), isEmpty);

    final disjoint = FeedIntersection([
      (off, lim) => Future.value(_page(['a1', 'a2'], off, lim)),
      (off, lim) => Future.value(_page(['b1', 'b2'], off, lim)),
    ]);
    expect(await disjoint.slice(0, 10), isEmpty);
  });

  test('FeedIntersection：基准流很短时继续扩大其它流，命中靠后的候选', () async {
    // 模拟「作者作品只有 2 部，但它们在庞大的标签列表里排在第 32 / 130 位」
    final base = ['hit1', 'hit2'];
    final other = List.generate(
      200,
      (i) => i == 31 ? 'hit1' : (i == 129 ? 'hit2' : 'o$i'),
    );
    var otherCalls = 0;
    final inter = FeedIntersection([
      (off, lim) => Future.value(_page(base, off, lim)),
      (off, lim) {
        otherCalls++;
        return Future.value(_page(other, off, lim));
      },
    ]);

    final first = await inter.slice(0, 24);
    // 保持基准流顺序，并继续翻页扫描其它流直到找到这两部作品
    expect(first.map((c) => c.pw), ['hit1', 'hit2']);
    expect(otherCalls, 5);
    // 已有结果缓存：再次翻页不会重拉
    expect(await inter.slice(0, 24), hasLength(2));
    expect(otherCalls, 5);
  });

  test('SearchCriteria.cacheKey：条件不同则标识不同', () {
    const c1 = SearchCriteria(tags: ['爱情', '校园']);
    const c2 = SearchCriteria(tags: ['爱情']);
    const c3 = SearchCriteria(
      authors: ['作者甲'],
      authorKeys: ['k1'],
      tags: ['爱情'],
    );
    expect(c1.cacheKey, isNot(c2.cacheKey));
    expect(c1.cacheKey, isNot(c3.cacheKey));
    expect(c1.tagsOnly, isTrue);
    expect(c3.tagsOnly, isFalse);
    expect(const SearchCriteria().isEmpty, isTrue);
  });

  test('authorNameMatches：多作者拆分与繁简 / 空白归一化', () {
    expect(authorNameMatches('樫風', '樫風'), isTrue);
    expect(authorNameMatches('樫風', '樫风'), isTrue);
    expect(authorNameMatches('六野瀬えんじ / 散葉ちんみ / 千野なこ', '千野なこ'), isTrue);
    expect(authorNameMatches('六野瀬えんじ / 散葉ちんみ / 千野なこ', '樫風'), isFalse);
  });

  test('FilteredFeedPager：过滤后分页连续，保持原顺序且不重复拉取', () async {
    final all = List.generate(
      45,
      (i) => Comic(pw: 'w$i', name: '作品$i', author: i.isEven ? '作者甲' : '作者乙'),
    );
    final offsets = <int>[];
    final pager = FilteredFeedPager(
      fetch: (off, lim) {
        offsets.add(off);
        return Future.value(all.skip(off).take(lim).toList());
      },
      test: (c) async => c.author == '作者甲',
      pageSize: 10,
      concurrency: 1,
    );

    final first = await pager.slice(0, 4);
    expect(first.map((c) => c.pw), ['w0', 'w2', 'w4', 'w6']);
    final second = await pager.slice(4, 4);
    expect(second.map((c) => c.pw), ['w8', 'w10', 'w12', 'w14']);
    // 已有缓存：第二次翻页只继续向后拉原始流，不从头重拉
    expect(offsets, [0, 10]);
  });

  test('作者 + 标签组合搜索：先缩小到作者作品，再按作品标签筛选（不依赖标签列表）', () async {
    final fake = _CriteriaFakeSource();
    const criteria = SearchCriteria(
      authors: ['作者甲'],
      authorKeys: ['k1'],
      tags: ['百合', '校园'],
    );

    final first = await fake.searchByCriteria(criteria, 0, 1);
    // 作品一 / 作品三 同时有「百合 + 校园」（繁体「校園」与简体「校园」等价），
    // 即使作品一不在（不完整的）标签列表里也能命中；作品二缺少「校园」被排除。
    expect(first.map((c) => c.pw), ['a1']);
    expect(fake.authorCalls, ['作者甲::k1']);
    expect(fake.tagCalls, isEmpty);

    final second = await fake.searchByCriteria(criteria, 1, 4);
    expect(second.map((c) => c.pw), ['a3']);
    // 同一组条件的翻页复用已检查结果，不重复请求详情
    final checked = fake.detailCalls.toSet();
    expect(checked, {'a1', 'a2', 'a3'});
    expect(fake.detailCalls.length, fake.detailCalls.toSet().length);
  });
}
