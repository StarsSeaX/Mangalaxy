import 'package:flutter_test/flutter_test.dart';

import 'package:mangaku/data/criteria_search.dart';
import 'package:mangaku/models.dart';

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
  });

  test('FeedIntersection：多个条件按作品取交集，翻页与上限生效', () async {
    final a = List.generate(80, (i) => 'w$i');
    final b = List.generate(80, (i) => 'w${i * 2}');
    final calls = <String>[];
    final inter = FeedIntersection([
      (off, lim) {
        calls.add('a:$off:$lim');
        return Future.value(_page(a, off, lim));
      },
      (off, lim) {
        calls.add('b:$off:$lim');
        return Future.value(_page(b, off, lim));
      },
    ], pageSize: 20, maxItemsPerFeed: 80);

    final first = await inter.slice(0, 10);
    expect(first.map((c) => c.pw), ['w0', 'w2', 'w4', 'w6', 'w8', 'w10', 'w12', 'w14', 'w16', 'w18']);
    final second = await inter.slice(10, 10);
    expect(second.map((c) => c.pw), ['w20', 'w22', 'w24', 'w26', 'w28', 'w30', 'w32', 'w34', 'w36', 'w38']);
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
    const c3 = SearchCriteria(authors: ['作者甲'], authorKeys: ['k1'], tags: ['爱情']);
    expect(c1.cacheKey, isNot(c2.cacheKey));
    expect(c1.cacheKey, isNot(c3.cacheKey));
    expect(c1.tagsOnly, isTrue);
    expect(c3.tagsOnly, isFalse);
    expect(const SearchCriteria().isEmpty, isTrue);
  });
}
