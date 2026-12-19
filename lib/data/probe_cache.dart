import 'dart:convert';

/// 一次探活的结论（落盘，供下次启动直接用，也供「数据源」页显示上次结果）。
class CachedProbe {
  final String host;
  final bool ok;
  final int checkedAt;
  final int latencyMs;
  final String hostsKey;
  final String message;

  const CachedProbe({
    required this.host,
    required this.ok,
    required this.checkedAt,
    required this.latencyMs,
    required this.hostsKey,
    required this.message,
  });

  Map<String, dynamic> toJson() => {
        'host': host,
        'ok': ok,
        'checkedAt': checkedAt,
        'latencyMs': latencyMs,
        'hostsKey': hostsKey,
        'message': message,
      };

  static CachedProbe? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final host = '${raw['host'] ?? ''}';
    final checkedAt = raw['checkedAt'];
    if (checkedAt is! int) return null;
    return CachedProbe(
      host: host,
      ok: raw['ok'] == true,
      checkedAt: checkedAt,
      latencyMs: raw['latencyMs'] is int ? raw['latencyMs'] as int : 0,
      hostsKey: '${raw['hostsKey'] ?? ''}',
      message: '${raw['message'] ?? ''}',
    );
  }
}

class ProbeCache {
  /// 成功结论有效 12 小时；失败结论只用于展示，不复用。
  static const int ttlMs = 12 * 60 * 60 * 1000;

  static String hostsKey(List<String> hosts) => hosts
      .map((h) => h.trim().replaceFirst(RegExp(r'/+$'), '').toLowerCase())
      .join('|');

  static bool isReusable(CachedProbe? c, List<String> hosts, int now) {
    if (c == null || !c.ok) return false;
    if (c.hostsKey != hostsKey(hosts)) return false;
    final age = now - c.checkedAt;
    return age >= 0 && age < ttlMs;
  }

  static String encode(Map<String, CachedProbe> probes) =>
      jsonEncode(probes.map((k, v) => MapEntry(k, v.toJson())));

  static Map<String, CachedProbe> decode(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final out = <String, CachedProbe>{};
      decoded.forEach((k, v) {
        final p = CachedProbe.fromJson(v);
        if (p != null) out['$k'] = p;
      });
      return out;
    } catch (_) {
      return const {};
    }
  }
}
