/// 网页节点别名分组。
///
/// 同一面镜像常同时挂 `www.x.com` 与 `x.com`，它们指向同一后端；某个节点失败后
/// 立刻换到它的 www/裸域伙伴基本等于没换。这里给节点算一个「别名键」，排序与降级时
/// 把同别名节点排到最后，只有不同别名的候选都失败后才回头试它。
class SiteHosts {
  /// `www.x.com` 与 `x.com` 归为同一别名；带端口时保留端口。
  static String aliasKey(String baseUrl) {
    final raw = baseUrl.trim();
    if (raw.isEmpty) return '';
    try {
      final withScheme = raw.contains('://') ? raw : 'https://$raw';
      final u = Uri.parse(withScheme);
      var host = u.host.toLowerCase();
      if (host.startsWith('www.')) host = host.substring(4);
      if (host.isEmpty) return '';
      return u.hasPort ? '$host:${u.port}' : host;
    } catch (_) {
      return '';
    }
  }

  /// 候选顺序：第一个是 active（若在池里），之后先排不同别名的节点，再把同别名的
  /// www/裸域伙伴垫到最后。原始顺序在各自分组内保持稳定。
  static List<String> ordered(List<String> hosts, String active) {
    final normalized = <String>[];
    final seen = <String>{};
    for (final h in hosts) {
      final v = h.trim().replaceFirst(RegExp(r'/+$'), '');
      if (v.isNotEmpty && seen.add(v)) normalized.add(v);
    }
    if (normalized.isEmpty) return const [];
    final activeClean = active.trim().replaceFirst(RegExp(r'/+$'), '');
    String first = normalized.first;
    for (final h in normalized) {
      if (h == activeClean) {
        first = h;
        break;
      }
    }
    final headAlias = aliasKey(first);
    final twins = <String>[];
    final others = <String>[];
    for (final h in normalized) {
      if (h == first) continue;
      if (aliasKey(h) == headAlias) {
        twins.add(h);
      } else {
        others.add(h);
      }
    }
    return [first, ...others, ...twins];
  }
}
