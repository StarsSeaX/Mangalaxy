import 'dart:math' as math;

import '../models.dart';

/// 某一条搜索条件的「分页流」：按 offset/limit 拉取该条件下的作品（热度倒序）。
typedef FeedFetcher = Future<List<Comic>> Function(int offset, int limit);

/// 把多条分页流按作品 ID 取交集（作品必须同时命中所有条件）。
///
/// 以第一条流为候选顺序（通常是最严格的条件，如作者作品），逐页扫描并检查
/// 候选是否出现在其余流已拉取的前缀里；每条流最多各拉 [maxItemsPerFeed] 条，
/// 超过后视为检索上限。结果列表与已扫描进度缓存下来，供翻页复用。
class FeedIntersection {
  FeedIntersection(
    this.feeds, {
    this.pageSize = 30,
    this.maxItemsPerFeed = 150,
  }) : _prefixes = List.generate(feeds.length, (_) => <Comic>[]),
       _ids = List.generate(feeds.length, (_) => <String>{}),
       _exhausted = List.filled(feeds.length, false);

  final List<FeedFetcher> feeds;
  final int pageSize;
  final int maxItemsPerFeed;

  final List<List<Comic>> _prefixes;
  final List<Set<String>> _ids;
  final List<bool> _exhausted;

  /// 第一条流里已经扫描过的条数。
  int _scanned = 0;

  /// 已确认命中全部条件的作品（保持第一条流的顺序）。
  final List<Comic> _matched = [];

  bool get isEmpty => feeds.isEmpty;

  Future<void> _ensure(int i, int depth) async {
    if (_exhausted[i]) return;
    final cap = depth.clamp(0, maxItemsPerFeed);
    final items = _prefixes[i];
    final ids = _ids[i];
    while (items.length < cap) {
      final want = (cap - items.length).clamp(1, pageSize);
      final page = await feeds[i](items.length, want);
      var added = 0;
      for (final c in page) {
        if (c.pw.isEmpty || !ids.add(c.pw)) continue;
        items.add(c);
        added++;
      }
      // 返回不足请求条数，或整页都是重复项：这条流到头了
      if (page.length < want || added == 0) {
        _exhausted[i] = true;
        break;
      }
    }
  }

  Future<void> _ensureAll(int depth) => Future.wait([
    for (var i = 0; i < feeds.length; i++) _ensure(i, depth),
  ]);

  /// 取交集结果的 `[offset, offset+limit)` 片段。
  Future<List<Comic>> slice(int offset, int limit) async {
    if (feeds.isEmpty) return const [];
    final start = offset < 0 ? 0 : offset;
    final want = limit <= 0 ? 24 : limit;
    final target = start + want;
    while (_matched.length < target) {
      final base = _prefixes.first;
      if (_scanned >= base.length) {
        if (_exhausted.first || _scanned >= maxItemsPerFeed) break;
        final nextDepth = math.min(maxItemsPerFeed, _scanned + pageSize);
        await _ensureAll(nextDepth);
        if (_scanned >= _prefixes.first.length) break;
      }
      final baseItems = _prefixes.first;
      final upper = math.min(baseItems.length, _scanned + pageSize);
      while (_scanned < upper) {
        final c = baseItems[_scanned++];
        var hit = true;
        for (var j = 1; j < feeds.length; j++) {
          if (!_ids[j].contains(c.pw)) {
            hit = false;
            break;
          }
        }
        if (hit) _matched.add(c);
      }
    }
    if (start >= _matched.length) return const [];
    return _matched.sublist(start, math.min(start + want, _matched.length));
  }
}
