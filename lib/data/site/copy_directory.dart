import 'dart:async';
import 'dart:convert';

import '../comic_source.dart';
import '../http.dart';

class CopyDirectoryEntry {
  final List<String> siteHosts;
  final List<String> apiHosts;

  const CopyDirectoryEntry({this.siteHosts = const [], this.apiHosts = const []});

  bool get isEmpty => siteHosts.isEmpty && apiHosts.isEmpty;
}

/// 从拷贝漫画的目录接口（`/api/v3/system/network2`）动态发现当前可用节点。
///
/// 请求头是「轻量 App 头」（COPY/3.0.6 + source:copyApp + platform:3 + version:3.0.6 + region）；
/// 浏览器 UA 去调会拿到诱饵数据。结果缓存 30 分钟，失败 60 秒内不重试，三个入口并发查询。
class CopyDirectory {
  CopyDirectory._();

  static final CopyDirectory instance = CopyDirectory._();

  static const String _ua = 'COPY/3.0.6';
  static const String _appPlatform = '3';
  static const String _appVersion = '3.0.6';
  static const String _defaultRegion = '0';

  static const List<String> directoryBases = [
    'https://api.copy-manga.com',
    'https://api.copy2000.online',
    'https://api.copy202601.com',
  ];

  static const int _cacheTtlMs = 30 * 60 * 1000;
  static const int _retryAfterFailureMs = 60 * 1000;
  static const int _resolveBudgetMs = 5000;

  static final RegExp _hostRe = RegExp(
    r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$',
  );

  CopyDirectoryEntry? _cache;
  int _cachedAt = 0;
  int _lastAttemptAt = 0;

  void invalidate() {
    _cache = null;
    _cachedAt = 0;
    _lastAttemptAt = 0;
  }

  CopyDirectoryEntry? get cached => _cache;

  /// 解析 network2 响应（纯函数）。`share` 与 `api` 都归一成 `https://host`；一条都解析不出返回 null。
  static CopyDirectoryEntry? parse(String body) {
    dynamic decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final results = decoded['results'];
    if (results is! Map) return null;

    final sites = <String>[];
    final share = results['share'];
    if (share is List) {
      for (final el in share) {
        final h = normalizeHost(el is String ? el : '$el');
        if (h != null && !sites.contains(h)) sites.add(h);
      }
    }
    final apis = <String>[];
    final api = results['api'];
    if (api is List) {
      for (final el in api) {
        String? raw;
        if (el is List) {
          if (el.isNotEmpty) raw = el.first is String ? el.first as String : '${el.first}';
        } else if (el is String) {
          raw = el;
        }
        final h = raw == null ? null : normalizeHost(raw);
        if (h != null && !apis.contains(h)) apis.add(h);
      }
    }
    if (sites.isEmpty && apis.isEmpty) return null;
    return CopyDirectoryEntry(siteHosts: sites, apiHosts: apis);
  }

  /// `www.copy5000.com` / `https://www.copy5000.com/x` → `https://www.copy5000.com`；非法域名返回 null。
  static String? normalizeHost(String? raw) {
    final v = (raw ?? '').trim();
    if (v.isEmpty) return null;
    var host = v;
    final schemeIdx = host.indexOf('://');
    if (schemeIdx >= 0) host = host.substring(schemeIdx + 3);
    final slash = host.indexOf('/');
    if (slash >= 0) host = host.substring(0, slash);
    final colon = host.indexOf(':');
    if (colon >= 0) host = host.substring(0, colon);
    host = host.toLowerCase();
    if (host.isEmpty || host.length > 253) return null;
    if (!_hostRe.hasMatch(host)) return null;
    if (host.split('.').any((label) => label.length > 63)) return null;
    return 'https://$host';
  }

  Future<CopyDirectoryEntry> resolve({
    bool force = false,
    Future<String> Function(String url)? fetch,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final hit = _cache;
    if (!force) {
      if (hit != null && now - _cachedAt < _cacheTtlMs) return hit;
      if (now - _lastAttemptAt < _retryAfterFailureMs) return hit ?? const CopyDirectoryEntry();
    }
    _lastAttemptAt = now;
    final get = fetch ?? _httpGet;
    final futures = directoryBases.map((base) async {
      try {
        final body = await get('$base/api/v3/system/network2?platform=$_appPlatform');
        final entry = parse(body);
        if (entry != null && !entry.isEmpty) return entry;
      } catch (_) {
        // 这个入口失败，换下一个（并发内互不影响）
      }
      return null;
    }).toList();

    final found = await _firstNotNull(futures, const Duration(milliseconds: _resolveBudgetMs));
    if (found != null) {
      _cache = found;
      _cachedAt = now;
      return found;
    }
    return hit ?? const CopyDirectoryEntry();
  }

  Future<List<String>> siteHosts({bool force = false}) async => (await resolve(force: force)).siteHosts;

  Future<List<String>> apiHosts({bool force = false}) async => (await resolve(force: force)).apiHosts;

  Future<String> _httpGet(String url) async {
    final r = await httpGet(
      url,
      headers: const {
        'User-Agent': _ua,
        'source': 'copyApp',
        'platform': _appPlatform,
        'version': _appVersion,
        'region': _defaultRegion,
        'Accept': 'application/json',
      },
      timeout: const Duration(seconds: 4),
    );
    if (r.status < 200 || r.status >= 300) {
      throw SourceException('HTTP ${r.status}');
    }
    return r.body;
  }
}

Future<T?> _firstNotNull<T>(List<Future<T?>> futures, Duration budget) {
  final completer = Completer<T?>();
  var pending = futures.length;
  if (pending == 0) return Future.value(null);
  for (final f in futures) {
    f.then((v) {
      if (v != null && !completer.isCompleted) completer.complete(v);
    }).whenComplete(() {
      pending--;
      if (pending == 0 && !completer.isCompleted) completer.complete(null);
    });
  }
  return completer.future.timeout(budget, onTimeout: () => null);
}
