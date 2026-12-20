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

  /// 当前已经请求到的流深度（每条流最多 [maxItemsPerFeed] 条）。
  int _depth = 0;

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

  Future<void> _ensureAll(int depth) async {
    if (depth > _depth) _depth = depth;
    await Future.wait([
      for (var i = 0; i < feeds.length; i++) _ensure(i, _depth),
    ]);
  }

  bool _hitsAll(Comic c) {
    for (var j = 1; j < _prefixes.length; j++) {
      if (!_ids[j].contains(c.pw)) return false;
    }
    return true;
  }

  /// 按第一条流的顺序重算命中：其它流的前缀扩大后，之前未命中的候选可以补回。
  void _collect() {
    _matched.clear();
    for (final c in _prefixes.first) {
      if (_hitsAll(c)) _matched.add(c);
    }
  }

  /// 取交集结果的 `[offset, offset+limit)` 片段。
  ///
  /// 第一条流（通常是最严格的条件，如作者作品）只有少量候选，而其它流（如
  /// 题材标签）很庞大时，不能只看其它流的第一页：基准流到头后会继续扩大其它流
  /// 的前缀并重查候选，直到命中、流到头或达到 [maxItemsPerFeed] 上限。
  Future<List<Comic>> slice(int offset, int limit) async {
    if (feeds.isEmpty) return const [];
    final start = offset < 0 ? 0 : offset;
    final want = limit <= 0 ? 24 : limit;
    final target = start + want;
    _collect();
    while (_matched.length < target) {
      final base = _prefixes.first;
      // 1) 基准流还有可拉取的候选：扩基准流（其它流同步扩到同深度）
      final baseCanGrow = !_exhausted.first && base.length < maxItemsPerFeed;
      if (baseCanGrow) {
        final nextDepth = math.min(maxItemsPerFeed, _depth + pageSize);
        if (nextDepth <= _depth) break;
        await _ensureAll(nextDepth);
        _collect();
        // 基准流已完整拿到且每个候选都命中：不会再有新结果
        if (_exhausted.first && _matched.length == base.length) break;
        continue;
      }
      // 2) 基准流已到头但结果还不够：继续扩大其它流的前缀再重查候选
      var othersExhausted = true;
      for (var i = 1; i < feeds.length; i++) {
        if (!_exhausted[i]) {
          othersExhausted = false;
          break;
        }
      }
      if (othersExhausted || _depth >= maxItemsPerFeed) break;
      final nextDepth = math.min(maxItemsPerFeed, _depth + pageSize);
      if (nextDepth <= _depth) break;
      await _ensureAll(nextDepth);
      _collect();
    }
    if (start >= _matched.length) return const [];
    return _matched.sublist(start, math.min(start + want, _matched.length));
  }
}
