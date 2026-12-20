import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import '../models.dart';
import 'comic_source.dart';
import 'comment_parser.dart';
import 'copymanga_site_source.dart';
import 'criteria_search.dart';
import 'http.dart';
import 'site/copy_directory.dart';
import 'source_config.dart';
import 'source_fingerprint.dart';

/// 端口 / 目录 / 明细的测试注入钩子（生产走真实 v3 接口）。
typedef CopyPagesFetcher =
    Future<List<PageImage>> Function(Comic comic, Chapter chapter);
typedef CopyChaptersFetcher =
    Future<ChapterList> Function(Comic comic, {String group});
typedef CopyDetailFetcher = Future<ComicDetail?> Function(Comic comic);

/// 拷贝漫画（copymanga）v3 数据源。
///
/// 列表接口用精简头即可访问；详情 `comic2`、目录 `chapters`、页图 `chapter2`
/// 需要官方 App 的完整安全头（COPY/3.0.6 + source:copyApp + deviceinfo/device/pseudoid +
/// dt + referer:com.copymanga.app-3.0.6 + umstring + x-auth-timestamp +
/// x-auth-signature(HMAC-SHA256) + authorization:Token），缺这些头会返回
/// `results:null` 或空列表；官方对敏感接口另有频控窗口。
///
/// 候选节点顺序：上次成功节点 → network2 动态节点 → 静态节点池；
/// 探活与失败降级并发进行；敏感结果（分组 / 章节 / 页图）缓存 5 分钟；
/// 完整头被限流时发现与搜索改用精简头兜底；
/// 接口被源站临时限制（code 210 反盗版 / 风控冷却）时，详情、目录与页图自动改走网页密文通道。
class CopymangaSource extends ComicSource {
  CopymangaSource(
    this.cfg, {
    CopymangaSiteSource? webFallback,
    CopyPagesFetcher? apiPages,
    CopyChaptersFetcher? apiChapters,
    CopyDetailFetcher? apiDetail,
  }) : _hosts = cfg.hosts.isEmpty ? const [defaultHost] : cfg.hosts,
       _webOverride = webFallback,
       // ignore: prefer_initializing_formals
       _apiPages = apiPages,
       // ignore: prefer_initializing_formals
       _apiChapters = apiChapters,
       // ignore: prefer_initializing_formals
       _apiDetail = apiDetail {
    _activeHost = _hosts.first;
    final rnd = math.Random.secure();
    _deviceInfo =
        '${1000000 + rnd.nextInt(9000000)}V-${1000 + rnd.nextInt(9000)}';
    String letter() => String.fromCharCode(65 + rnd.nextInt(26));
    String digit() => String.fromCharCode(48 + rnd.nextInt(10));
    _deviceId =
        '${letter()}${letter()}${digit()}${letter()}.'
        '${digit()}${digit()}${digit()}${digit()}${digit()}${digit()}.'
        '${digit()}${digit()}${digit()}';
    const chars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    _pseudoId = List.generate(
      16,
      (_) => chars[rnd.nextInt(chars.length)],
    ).join();
  }

  /// 拷贝 v3 列表接口的 limit 上限（超过会被源站以 code 210 拒绝：請確認輸入值小於或等於 30）。
  static const int _apiMaxLimit = 30;

  final SourceConfig cfg;
  late final List<String> _hosts;

  late String _activeHost;
  late final String _deviceInfo;
  late final String _deviceId;
  late final String _pseudoId;

  // ---------------- 网页通道兜底 ----------------

  final CopymangaSiteSource? _webOverride;
  final CopyPagesFetcher? _apiPages;
  final CopyChaptersFetcher? _apiChapters;
  final CopyDetailFetcher? _apiDetail;
  CopymangaSiteSource? _webChannel;
  CopymangaSiteSource get _web =>
      _webOverride ??
      (_webChannel ??=
          SourceFactory.build(BuiltInSources.copymangaWeb)
              as CopymangaSiteSource);

  /// 接口被源站临时限制后，一段时间内直接优先走网页通道，避免每次白等接口失败。
  static const int _fallbackCooldownMs = 180000;
  int _apiBlockedUntil = 0;
  bool get _apiCoolingDown => _now < _apiBlockedUntil;
  void _markApiBlocked() => _apiBlockedUntil = _now + _fallbackCooldownMs;
  void _clearApiBlocked() => _apiBlockedUntil = 0;

  String lastError = '';
  String get lastHost => _activeHost;

  @override
  SourceConfig get config => cfg;

  @override
  String get homepage => cfg.homepage.isEmpty ? defaultHomepage : cfg.homepage;

  @override
  String get description => cfg.note.isNotEmpty
      ? cfg.note
      : '拷贝漫画 v3 接口 · 官方 App 完整安全头（HMAC 签名/设备信息）· ${cfg.hosts.length} 个节点并发降级';

  /// Referer 优先用配置，其次主页，最后出厂值；拷贝的图片 CDN 会校验它。
  String get _referer {
    if (cfg.referer.isNotEmpty) return cfg.referer;
    if (cfg.homepage.isNotEmpty) return cfg.homepage;
    return defaultReferer;
  }

  int get _now => DateTime.now().millisecondsSinceEpoch;

  /// 最近失败过的节点（host → 失败时刻），后续请求把它们排到静态池末尾。
  final Map<String, int> _failedAt = {};

  // ---------------- 敏感结果缓存 ----------------

  final Map<String, _Timed<_Comic2Data>> _detailCache = {};
  final Map<String, _Timed<List<Chapter>>> _chaptersCache = {};
  final Map<String, _Timed<List<PageImage>>> _pagesCache = {};

  T? _cached<T>(Map<String, _Timed<T>> map, String key) {
    final e = map[key];
    if (e == null) return null;
    if (_now - e.at > _cacheTtlMs) {
      map.remove(key);
      return null;
    }
    return e.value;
  }

  void _putCache<T>(Map<String, _Timed<T>> map, String key, T value) {
    if (map.length > 64) map.clear();
    map[key] = _Timed(value, _now);
  }

  // ---------------- 官方 App 请求头 ----------------

  Map<String, String> _appHeaders() {
    final ts = (_now ~/ 1000).toString();
    final sig = Hmac(
      sha256,
      utf8.encode(authSecret),
    ).convert(utf8.encode(ts)).toString();
    final now = DateTime.now();
    final dt =
        '${now.year}.${now.month.toString().padLeft(2, '0')}.${now.day.toString().padLeft(2, '0')}';
    return {
      'User-Agent': appUa,
      'source': 'copyApp',
      'deviceinfo': _deviceInfo,
      'dt': dt,
      'platform': '3',
      'referer': 'com.copymanga.app-$appVersion',
      'version': appVersion,
      'device': _deviceId,
      'pseudoid': _pseudoId,
      'Accept': 'application/json',
      'region': '0',
      'authorization': 'Token',
      'umstring': umString,
      'x-auth-timestamp': ts,
      'x-auth-signature': sig,
    };
  }

  /// 精简 App 头：完整 App 头被官方按设备/IP 限流时，列表/搜索类接口的兜底。
  Map<String, String> _liteHeaders() => const {
    'User-Agent': appUa,
    'source': 'copyApp',
    'platform': '3',
    'version': appVersion,
    'region': '0',
    'Accept': 'application/json',
  };

  // ---------------- 节点候选 ----------------

  Future<List<String>> _candidateHosts() async {
    List<String> discovered = const [];
    try {
      discovered = await CopyDirectory.instance.apiHosts();
    } catch (_) {
      discovered = const [];
    }
    final now = _now;
    final ordered = <String>{};
    ordered.add(_activeHost);
    for (final d in discovered) {
      final v = d.trim().replaceFirst(RegExp(r'/+$'), '');
      if (v.isNotEmpty) ordered.add(v);
    }
    final healthy = <String>[];
    final stale = <String>[];
    for (final h in _hosts) {
      final v = h.trim().replaceFirst(RegExp(r'/+$'), '');
      if (v.isEmpty) continue;
      if (now - (_failedAt[v] ?? 0) > _hostCooldownMs) {
        healthy.add(v);
      } else {
        stale.add(v);
      }
    }
    ordered.addAll(healthy);
    ordered.addAll(stale);
    ordered.remove('');
    return ordered.toList();
  }

  String _url(String base, String path, List<MapEntry<String, String>> params) {
    final uri = Uri.parse('$base$path');
    final qp = <String, String>{...uri.queryParameters};
    for (final p in params) {
      qp[p.key] = p.value;
    }
    qp['platform'] = '3';
    return uri.replace(queryParameters: qp).toString();
  }

  /// 取 JSON。首选节点失败后并发赛跑其余候选，第一个成功即返回（RiskControl 立刻停）。
  Future<Map<String, dynamic>> _get(
    String path, {
    List<MapEntry<String, String>> params = const [],
    bool lite = false,
    Duration timeout = const Duration(seconds: 7),
  }) async {
    final candidates = await _candidateHosts();
    if (candidates.isEmpty) throw const SourceException('没有配置节点');
    final first = candidates.first;
    try {
      return await _fetch(
        first,
        _url(first, path, params),
        lite: lite,
        timeout: timeout,
      );
    } on RiskControlException {
      rethrow;
    } on InvalidRequestException {
      rethrow;
    } catch (firstErr) {
      final rest = candidates.skip(1).toList();
      if (rest.isNotEmpty) {
        final raced = await _raceHosts(
          rest,
          path,
          params,
          lite: lite,
          timeout: timeout,
        );
        if (raced.root != null) return raced.root!;
        final last = raced.error ?? firstErr;
        final msg = last is SourceException
            ? last.message
            : describeError(last);
        lastError = msg;
        throw last is SourceException ? last : SourceException(msg);
      }
      final msg = firstErr is SourceException
          ? firstErr.message
          : describeError(firstErr);
      lastError = msg;
      throw firstErr is SourceException ? firstErr : SourceException(msg);
    }
  }

  Future<_RaceResult> _raceHosts(
    List<String> bases,
    String path,
    List<MapEntry<String, String>> params, {
    bool lite = false,
    required Duration timeout,
  }) async {
    if (bases.isEmpty) {
      return const _RaceResult(error: SourceException('没有可用的备用节点'));
    }
    final completer = Completer<_RaceResult>();
    var pending = bases.length;
    SourceException? lastErr;
    for (final base in bases) {
      () async {
        try {
          final root = await _fetch(
            base,
            _url(base, path, params),
            lite: lite,
            timeout: timeout,
          );
          if (!completer.isCompleted) {
            completer.complete(_RaceResult(host: base, root: root));
          }
        } on RiskControlException catch (e) {
          lastErr = e;
          if (!completer.isCompleted) {
            completer.complete(_RaceResult(host: base, error: e));
          }
        } catch (e) {
          lastErr = e is SourceException
              ? e
              : SourceException(describeError(e));
        }
        pending--;
        if (pending == 0 && !completer.isCompleted) {
          completer.complete(_RaceResult(error: lastErr));
        }
      }();
    }
    return completer.future.timeout(
      const Duration(milliseconds: _raceBudgetMs),
      onTimeout: () =>
          _RaceResult(error: lastErr ?? const SourceException('节点响应超时（7 秒）')),
    );
  }

  /// 单个请求。所有响应的第一道关是 Envelope（非 JSON / 劫持页 / code 210 / results:null）。
  Future<Map<String, dynamic>> _fetch(
    String base,
    String fullUrl, {
    bool lite = false,
    Duration timeout = const Duration(seconds: 7),
  }) async {
    HttpResult r;
    try {
      r = await httpGet(
        fullUrl,
        headers: lite ? _liteHeaders() : _appHeaders(),
        timeout: timeout,
      );
    } catch (e) {
      _failedAt[base] = _now;
      throw SourceException(describeError(e));
    }
    final env = SourceFingerprint.parseEnvelope(r.body);
    if (r.status < 200 || r.status >= 300) {
      if (!env.ok && env.riskControl) throw RiskControlException(env.reason);
      if (!env.ok && env.paramError) throw InvalidRequestException(env.reason);
      _failedAt[base] = _now;
      throw SourceException('HTTP ${r.status}');
    }
    if (!env.ok) {
      if (env.paramError) throw InvalidRequestException(env.reason);
      if (!env.riskControl) _failedAt[base] = _now;
      if (env.riskControl || env.emptyResults) {
        throw RiskControlException(env.reason);
      }
      if (env.notJson) throw NotJsonException(env.reason);
      throw SourceException(env.reason);
    }
    lastError = '';
    _activeHost = base;
    _failedAt.remove(base);
    return env.root!;
  }

  /// 用户把网页地址填成接口节点时，能一句话说清错在哪。只在探活失败后调用。
  Future<bool> _looksLikeSiteHome(String base) async {
    if (base.isEmpty) return false;
    try {
      final r = await httpGet(
        '${base.replaceFirst(RegExp(r'/+$'), '')}/',
        headers: const {'User-Agent': browserUa, 'Accept': 'text/html'},
        timeout: const Duration(seconds: 4),
      );
      return r.status >= 200 &&
          r.status < 300 &&
          SourceFingerprint.looksLikeSiteHome(r.body);
    } catch (_) {
      return false;
    }
  }

  /// 探活：并发试候选节点，第一个从 `/api/v3/comics` 拿到非空作品列表的节点胜出。
  @override
  Future<ProbeResult> probe() async {
    final t0 = _now;
    final candidates = (await _candidateHosts()).take(_maxProbeHosts).toList();
    if (candidates.isEmpty) return const ProbeResult(false, '没有配置节点');

    final outcomes = <_ProbeOutcome>[];
    final ctrl = StreamController<_ProbeOutcome>();
    final done = Completer<void>();
    var finished = 0;
    var closed = false;
    String winnerBase = '';
    List<Comic>? winnerList;
    final sub = ctrl.stream.listen((o) {
      outcomes.add(o);
      finished++;
      final list = o.list;
      if (list != null && list.isNotEmpty && winnerList == null) {
        winnerList = list;
        winnerBase = o.base;
        if (!done.isCompleted) done.complete();
      } else if (finished == candidates.length) {
        if (!done.isCompleted) done.complete();
      }
    });

    for (final base in candidates) {
      () async {
        try {
          final root = await _fetch(
            base,
            _url(base, '/api/v3/comics', const [
              MapEntry('limit', '3'),
              MapEntry('offset', '0'),
              MapEntry('ordering', '-popular'),
            ]),
            timeout: const Duration(seconds: 4),
          );
          final list = _comicList(root)
              .map(_parseComic)
              .whereType<Comic>()
              .toList();
          if (!closed) ctrl.add(_ProbeOutcome(base, list, null));
        } catch (e) {
          if (!closed) ctrl.add(_ProbeOutcome(base, null, e));
        }
      }();
    }

    await done.future.timeout(
      Duration(milliseconds: _probeBudgetMs),
      onTimeout: () {},
    );
    closed = true;
    await sub.cancel();
    await ctrl.close();

    if (winnerList != null && winnerList!.isNotEmpty) {
      return ProbeResult(
        true,
        '可用 · 示例《${winnerList!.first.name}》',
        elapsedMs: _now - t0,
        endpoint: winnerBase,
      );
    }

    var reason =
        '所有节点都无响应（${candidates.length} 个节点并发探测 ${_probeBudgetMs ~/ 1000} 秒）';
    var endpoint = candidates.first;
    var sawEmpty = false;
    var sawNotJson = false;
    String? riskReason;
    for (final o in outcomes) {
      final e = o.error;
      if (o.list != null) {
        if (o.list!.isNotEmpty) continue;
        sawEmpty = true;
        endpoint = o.base;
        reason = '能连通但没拿到作品（可能被限频）';
      } else if (e is RiskControlException) {
        riskReason = e.message;
        endpoint = o.base;
      } else if (e is NotJsonException) {
        sawNotJson = true;
        endpoint = o.base;
        reason = e.message;
      } else if (e != null) {
        endpoint = o.base;
        reason = e is SourceException ? e.message : describeError(e);
      }
    }
    if (riskReason != null) {
      return ProbeResult(
        false,
        riskReason,
        elapsedMs: _now - t0,
        endpoint: endpoint,
      );
    }
    if (sawNotJson &&
        !sawEmpty &&
        _now - t0 < _probeBudgetMs &&
        await _looksLikeSiteHome(endpoint)) {
      reason = '这是网页站地址，不是接口节点；接口节点形如 https://api.copy-manga.com';
    }
    return ProbeResult(false, reason, elapsedMs: _now - t0, endpoint: endpoint);
  }

  @override
  Map<String, String>? imageHeaders(String url) {
    if (url.trim().isEmpty) return null;
    final u = url.toLowerCase();
    final onOwnHost = _hosts.any((h) {
      final host = SourceConfig.hostOf(h).toLowerCase();
      return host.isNotEmpty && u.contains('://$host');
    });
    final onCdn = _cdnMarkers.any(u.contains);
    if (!onOwnHost && !onCdn) return null;
    return {'User-Agent': browserUa, 'Referer': _referer};
  }

  // ---------------- 解析 ----------------

  static String _str(Object? v) {
    if (v is String) return v;
    if (v is num || v is bool) return '$v';
    return '';
  }

  static int _int(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v) ?? 0;
    return 0;
  }

  /// [_get] / [_fetch] 返回的已经是响应里的 `results` 对象（见 SourceFingerprint.parseEnvelope），
  /// 所以这里直接读 `list`，不要再取一层 `results`。
  List<Map<String, dynamic>> _comicList(Map<String, dynamic> results) {
    final list = results['list'];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  /// 作者名与源内作者标识（path_word）一一对应，详情页点作者名可精确搜索全部作品。
  static ({String name, List<String> keys}) _authorInfoOf(
    Map<String, dynamic> o,
  ) {
    final raw = o['author'];
    final names = <String>[];
    final keys = <String>[];
    if (raw is List) {
      for (final a in raw) {
        if (a is! Map) continue;
        final n = _str(a['name']).trim();
        if (n.isEmpty || names.contains(n)) continue;
        names.add(n);
        keys.add(_str(a['path_word']).trim());
      }
    }
    if (names.isNotEmpty) return (name: names.join(' / '), keys: keys);
    return (name: _str(o['author_alias']), keys: const []);
  }

  static List<String> _tagsOf(Map<String, dynamic> o) {
    final raw = o['theme'];
    if (raw is! List) return const [];
    final out = <String>[];
    for (final t in raw) {
      if (t is! Map) continue;
      final n = _str(t['name']);
      if (n.isNotEmpty) out.add(n);
      if (out.length >= 6) break;
    }
    return out;
  }

  /// 详情页的完整题材标签（去重、最多 10 个）。
  static List<String> _allTagsOf(Map<String, dynamic> o) {
    final raw = o['theme'];
    if (raw is! List) return const [];
    final out = <String>[];
    for (final t in raw) {
      if (t is! Map) continue;
      final n = _str(t['name']).trim();
      if (n.isNotEmpty && !out.contains(n)) out.add(n);
      if (out.length >= 10) break;
    }
    return out;
  }

  /// `/api/v3/comic2/{pw}` 的 results → 详情（状态 / 最后更新时间 / 简介 / 标签）与版本分组。
  ///
  /// `status` 是 `{'value': 0|1, 'display': '連載中'|'已完結'}`；`groups` 键为分组标识，
  /// 每项含 `name` / `path_word` / `count`（如 默認→全部、单行本、其它汉化版、全彩版）。
  static ({ComicDetail detail, List<ChapterGroup> groups}) parseComic2(
    Map<String, dynamic> results,
  ) {
    final comicRaw = results['comic'];
    final comic = comicRaw is Map
        ? Map<String, dynamic>.from(comicRaw)
        : const <String, dynamic>{};
    final statusRaw = comic['status'];
    var status = '';
    if (statusRaw is Map) {
      status = _str(statusRaw['display']);
    }
    if (status.isEmpty) status = _str(statusRaw);
    final detail = ComicDetail(
      status: normalizeStatusText(status),
      updatedAt: _str(comic['datetime_updated']).trim(),
      brief: _str(comic['brief']).trim(),
      tags: _allTagsOf(comic),
    );

    final groupsRaw = results['groups'] is Map
        ? results['groups'] as Map
        : (comic['groups'] is Map ? comic['groups'] as Map : null);
    final groups = <ChapterGroup>[];
    final seen = <String>{};
    if (groupsRaw != null) {
      groupsRaw.forEach((key, v) {
        if (v is! Map) return;
        final path = _str(v['path_word']).trim();
        final gk = path.isEmpty ? '$key'.trim() : path;
        if (gk.isEmpty || !seen.add(gk)) return;
        groups.add(
          ChapterGroup(
            key: gk,
            name: _groupDisplayName(gk, _str(v['name'])),
            count: _int(v['count']),
          ),
        );
      });
    }
    groups.sort((a, b) {
      if (a.name == _allGroupName && b.name != _allGroupName) return -1;
      if (b.name == _allGroupName && a.name != _allGroupName) return 1;
      return b.count.compareTo(a.count);
    });
    return (detail: detail, groups: groups);
  }

  static const String _allGroupName = '全部';

  /// 分组展示名：默認 / 默认 / default / 空 → 「全部」，其余用源站原名。
  static String _groupDisplayName(String key, String rawName) {
    final n = rawName.trim();
    final lower = n.toLowerCase();
    if (lower == 'default' || n == '默認' || n == '默认' || n.isEmpty) {
      return _allGroupName;
    }
    return n;
  }

  static Comic? _parseComic(Map<String, dynamic> o) {
    final pw = _str(o['path_word']);
    if (pw.isEmpty) return null;
    final name = _str(o['name']);
    if (name.isEmpty) return null;
    final author = _authorInfoOf(o);
    return Comic(
      pw: pw,
      name: name,
      cover: _str(o['cover']),
      author: author.name,
      authorKeys: author.keys,
      popular: _int(o['popular']),
      brief: _str(o['brief']).replaceAll('\n', ' ').trim(),
      status: '',
      tags: _tagsOf(o),
    );
  }

  Chapter? _parseChapter(Map<String, dynamic> o) {
    final uuid = _str(o['uuid']);
    if (uuid.isEmpty) return null;
    var name = _str(o['name']);
    if (name.isEmpty) name = '未命名';
    return Chapter(cid: uuid, name: name, number: _str(o['index']), lang: 'zh');
  }

  // ---------------- 能力实现 ----------------

  @override
  Future<List<Comic>> discover(int offset, int limit, bool onlyChinese) async {
    final params = [
      MapEntry('limit', limit.clamp(1, _apiMaxLimit).toString()),
      MapEntry('offset', (offset < 0 ? 0 : offset).toString()),
      const MapEntry('ordering', '-popular'),
    ];
    final first = _comicList(await _get('/api/v3/comics', params: params))
        .map(_parseComic)
        .whereType<Comic>()
        .toList();
    if (first.isNotEmpty) return first;
    try {
      final lite = await _get('/api/v3/comics', params: params, lite: true);
      return _comicList(lite).map(_parseComic).whereType<Comic>().toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<Comic>> search(
    String query,
    int offset,
    int limit, {
    SearchType type = SearchType.title,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    if (type == SearchType.tag) return searchTag(q, offset, limit);
    final params = [
      MapEntry('limit', limit.clamp(1, _apiMaxLimit).toString()),
      MapEntry('offset', (offset < 0 ? 0 : offset).toString()),
      MapEntry('q', q),
      MapEntry('q_type', type == SearchType.author ? 'author' : ''),
    ];
    // 按作者名搜索时接口会连带返回名字相近的其它作者，只保留作者名命中的作品。
    List<Comic> keepAuthor(List<Comic> list) {
      if (type != SearchType.author) return list;
      final ql = q.toLowerCase();
      return list.where((c) => c.author.toLowerCase().contains(ql)).toList();
    }

    final rawFirst = _comicList(
      await _get('/api/v3/search/comic', params: params),
    );
    if (rawFirst.isNotEmpty) {
      return keepAuthor(rawFirst.map(_parseComic).whereType<Comic>().toList());
    }
    try {
      final lite = await _get(
        '/api/v3/search/comic',
        params: params,
        lite: true,
      );
      return keepAuthor(
        _comicList(lite).map(_parseComic).whereType<Comic>().toList(),
      );
    } catch (_) {
      return const [];
    }
  }

  /// 作者名 → 有效作者 path_word 缓存；以及已判定有效 / 无效的标识。
  final Map<String, String> _authorKeyCache = {};
  final Set<String> _validAuthorKeys = {};
  final Set<String> _invalidAuthorKeys = {};

  /// 按作者精确搜索：有有效 path_word 时走 `/api/v3/comics?author=` 作者索引；
  /// 列表接口有时把 path_word 填成作者名本身（不能当索引），此时通过作者搜索
  /// 反查真实标识；标识无效或查不到时退回 `q_type=author` 搜索。
  @override
  Future<List<Comic>> searchAuthor(
    String author,
    int offset,
    int limit, {
    String authorKey = '',
  }) async {
    final name = author.trim();
    if (name.isEmpty) return const [];
    final cacheKey = normalizeTagName(name);
    var key = authorKey.trim();
    // 列表接口返回的作者 path_word 若等于作者名，视为无效标识
    if (key == name) key = '';
    if (key.isEmpty) {
      key = _authorKeyCache[cacheKey] ?? '';
      if (key.isEmpty) {
        key = await _resolveAuthorKey(name);
        if (key.isNotEmpty) _authorKeyCache[cacheKey] = key;
      }
    }
    if (key.isNotEmpty && !_invalidAuthorKeys.contains(key)) {
      final list = await _filteredAuthorWorks(key, name, offset, limit);
      if (list.isNotEmpty) {
        _validAuthorKeys.add(key);
        _authorKeyCache[cacheKey] = key;
        return list;
      }
      // 已确认有效的作者索引在后续页为空：确实没有更多作品
      if (_validAuthorKeys.contains(key)) return const [];
      _invalidAuthorKeys.add(key);
      _authorKeyCache.remove(cacheKey);
      _authorPagers.removeWhere((k, _) => k.startsWith('$key|'));
    }
    return search(name, offset, limit, type: SearchType.author);
  }

  /// 作者作品分页缓存（已按作品作者名过滤）：避免翻页时重复拉取同一个作者索引。
  final Map<String, FilteredFeedPager> _authorPagers = {};

  /// 按作者索引取作品并过滤掉并非该作者的作品。
  ///
  /// 拷贝的作者索引偶尔会混入其它作者的作品（例如合集被挂到该作者名下），
  /// 这里按列表里的作者名逐个核对，保证「按作者搜索」的结果都真的带有该作者。
  Future<List<Comic>> _filteredAuthorWorks(
    String key,
    String author,
    int offset,
    int limit,
  ) {
    final cacheKey = '$key|${normalizeTagName(author)}';
    var pager = _authorPagers[cacheKey];
    if (pager == null) {
      if (_authorPagers.length >= 16) _authorPagers.clear();
      pager = FilteredFeedPager(
        fetch: (off, lim) => _authorWorksByKey(key, off, lim),
        test: (c) async => authorNameMatches(c.author, author),
        pageSize: _apiMaxLimit,
        maxItems: 300,
      );
      _authorPagers[cacheKey] = pager;
    }
    return pager.slice(offset, limit);
  }

  /// 通过作者搜索反查源内作者 path_word（如：樫風 → jf）。
  Future<String> _resolveAuthorKey(String author) async {
    try {
      final list = await search(author, 0, 30, type: SearchType.author);
      for (final c in list) {
        final names = splitAuthors(c.author);
        final keys = c.authorKeys;
        for (var i = 0; i < names.length; i++) {
          if (names[i] != author) continue;
          final k = i < keys.length ? keys[i].trim() : '';
          if (k.isNotEmpty && k != names[i]) return k;
        }
      }
    } catch (_) {
      // 反查失败时退回按作者名搜索
    }
    return '';
  }

  Future<List<Comic>> _authorWorksByKey(
    String key,
    int offset,
    int limit,
  ) async {
    final params = [
      MapEntry('limit', limit.clamp(1, _apiMaxLimit).toString()),
      MapEntry('offset', (offset < 0 ? 0 : offset).toString()),
      const MapEntry('ordering', '-popular'),
      MapEntry('author', key),
    ];
    final first = _comicList(await _get('/api/v3/comics', params: params))
        .map(_parseComic)
        .whereType<Comic>()
        .toList();
    if (first.isNotEmpty) return first;
    try {
      final lite = await _get('/api/v3/comics', params: params, lite: true);
      return _comicList(lite).map(_parseComic).whereType<Comic>().toList();
    } catch (_) {
      return const [];
    }
  }

  /// 题材标签名（如「愛情」）→ path_word（如 `aiqing`）的映射，缓存 5 分钟。
  Map<String, String>? _themeLookupMap;
  int _themeLookupAt = 0;

  Future<Map<String, String>> _themeLookup() async {
    final cached = _themeLookupMap;
    if (cached != null && _now - _themeLookupAt < _cacheTtlMs) return cached;
    final themeRoot = await _get(
      '/api/v3/theme/comic/count',
      params: const [MapEntry('limit', '500'), MapEntry('offset', '0')],
    );
    final map = <String, String>{};
    for (final o in parseThemeOptions(themeRoot)) {
      map[o.value] = o.value;
      map[o.label] = o.value;
      map[normalizeTagName(o.label)] = o.value;
    }
    _themeLookupMap = map;
    _themeLookupAt = _now;
    return map;
  }

  static final RegExp _themePathRe = RegExp(r'^[a-zA-Z0-9_-]+$');

  /// 按单个题材标签浏览（标签名或 path_word 均可），按热度倒序。
  @override
  Future<List<Comic>> searchTag(String tag, int offset, int limit) async {
    final name = tag.trim();
    if (name.isEmpty) return const [];
    var value = '';
    try {
      final map = await _themeLookup();
      value = map[name] ?? map[normalizeTagName(name)] ?? '';
    } catch (_) {
      // 题材表不可用时，若本身就像 path_word 仍可尝试
    }
    if (value.isEmpty) {
      if (!_themePathRe.hasMatch(name)) return const [];
      value = name;
    }
    return browse({'theme': value, 'ordering': '-popular'}, offset, limit);
  }

  @override
  List<RankBoard> get rankBoards => const [
    RankBoard.maleDay,
    RankBoard.maleWeek,
    RankBoard.maleMonth,
    RankBoard.maleTotal,
    RankBoard.femaleDay,
    RankBoard.femaleWeek,
    RankBoard.femaleMonth,
    RankBoard.femaleTotal,
  ];

  @override
  Future<List<RankItem>> ranking(RankBoard board, int limit) async {
    final dateType = switch (board.period) {
      RankPeriod.day => 'day',
      RankPeriod.week => 'week',
      RankPeriod.month => 'month',
      RankPeriod.total => 'total',
      _ => 'day',
    };
    final audience = board.audience?.name ?? 'male';
    // 源站校验 limit ≤ 30，想要更多条目按 offset 分页拉取。
    final want = limit.clamp(1, 60);
    final out = <RankItem>[];
    var offset = 0;
    while (out.length < want) {
      final pageSize = math.min(_apiMaxLimit, want - out.length);
      final root = await _get(
        '/api/v3/ranks',
        params: [
          MapEntry('limit', '$pageSize'),
          MapEntry('offset', '$offset'),
          MapEntry('date_type', dateType),
          MapEntry('audience_type', audience),
        ],
      );
      final page = parseRankItems(root);
      if (page.isEmpty) break;
      out.addAll(page);
      if (page.length < pageSize) break;
      offset += page.length;
    }
    return out;
  }

  /// 解析 `/api/v3/ranks` 的 results.list：名次 / 上期名次 / 升降 / 周期热度 + 漫画。
  static List<RankItem> parseRankItems(Map<String, dynamic> root) {
    final list = root['list'];
    if (list is! List) return const [];
    final out = <RankItem>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final nested = item['comic'];
      final data = nested is Map ? Map<String, dynamic>.from(nested) : item;
      final comic = _parseComic(data);
      if (comic == null) continue;
      out.add(
        RankItem(
          comic: comic,
          sort: _int(item['sort']),
          sortLast: _int(item['sort_last']),
          riseSort: _int(item['rise_sort']),
          riseNum: _int(item['rise_num']),
          popular: _int(item['popular']),
        ),
      );
    }
    return out;
  }

  List<Comic> _parseEntryList(Map<String, dynamic> root) {
    final list = root['list'];
    if (list is! List) return const [];
    final out = <Comic>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final nested = item['comic'];
      final data = nested is Map ? Map<String, dynamic>.from(nested) : item;
      final comic = _parseComic(data);
      if (comic != null) out.add(comic);
    }
    return out;
  }

  FilterCatalog? _catalog;
  int _catalogAt = 0;

  @override
  Future<FilterCatalog> filterCatalog() async {
    final cached = _catalog;
    if (cached != null && _now - _catalogAt < _cacheTtlMs) return cached;
    // 1) h5 筛选接口：分类（top）+ 排序（ordering）+ 少量热门题材。
    Map<String, dynamic> root = const {};
    try {
      root = await _get(
        '/api/v3/h5/filter/comic/tags',
        params: const [MapEntry('format', 'json'), MapEntry('type', '1')],
      );
    } catch (_) {
      root = const {};
    }
    // 2) 全量题材接口：一次拿齐 72 个题材（含冷门），保证筛选标签齐全。
    List<FilterOption> allThemes = const [];
    try {
      final themeRoot = await _get(
        '/api/v3/theme/comic/count',
        params: const [MapEntry('limit', '500'), MapEntry('offset', '0')],
      );
      allThemes = parseThemeOptions(themeRoot);
    } catch (_) {
      allThemes = const [];
    }
    if (root.isEmpty && allThemes.isEmpty) {
      throw const SourceException('筛选目录加载失败，请稍后重试');
    }
    final catalog = parseFilterCatalog(root, allThemes: allThemes);
    _catalog = catalog;
    _catalogAt = _now;
    return catalog;
  }

  /// 解析 `/api/v3/theme/comic/count` 的 results.list：全部题材（name / path_word）。
  /// 入参兼容两种形态：已解包的结果对象（`{list, total, ...}`）或完整响应（`{results: {...}}`）。
  static List<FilterOption> parseThemeOptions(Map<String, dynamic> root) {
    final results = root['results'];
    final container = results is Map ? results : root;
    final list = container['list'];
    if (list is! List) return const [];
    final out = <FilterOption>[];
    final seen = <String>{};
    for (final e in list) {
      if (e is! Map) continue;
      final label = _str(e['name']).trim();
      final value = _str(e['path_word']).trim();
      if (label.isEmpty || value.isEmpty) continue;
      if (!seen.add(value)) continue;
      out.add(FilterOption(label: label, value: value));
    }
    return out;
  }

  /// 解析 `/api/v3/h5/filter/comic/tags` 的 results：theme / top / ordering 三组。
  /// [allThemes] 非空时用全量题材替换 h5 的热门题材（并补齐遗漏项）。
  static FilterCatalog parseFilterCatalog(
    Map<String, dynamic> root, {
    List<FilterOption> allThemes = const [],
  }) {
    List<FilterOption> optionsOf(Object? raw) {
      if (raw is! List) return const [];
      final out = <FilterOption>[];
      for (final e in raw) {
        if (e is! Map) continue;
        final label = _str(e['name']).trim();
        final value = _str(e['path_word']).trim();
        if (label.isEmpty || value.isEmpty) continue;
        out.add(FilterOption(label: label, value: value));
      }
      return out;
    }

    final h5Themes = optionsOf(root['theme']);
    final themes = allThemes.isEmpty
        ? h5Themes
        : <FilterOption>[
            ...allThemes,
            for (final t in h5Themes)
              if (!allThemes.any((e) => e.value == t.value)) t,
          ];
    final tops = optionsOf(root['top']);
    final orderings = optionsOf(root['ordering']);
    final groups = <FilterGroup>[
      if (themes.isNotEmpty)
        FilterGroup(key: 'theme', label: '题材', options: themes),
      if (tops.isNotEmpty) FilterGroup(key: 'top', label: '分类', options: tops),
      if (orderings.isNotEmpty)
        FilterGroup(
          key: 'ordering',
          label: '排序',
          options: orderings,
          allowEmpty: false,
        ),
    ];
    final defaultOrdering = orderings.any((o) => o.value == 'popular')
        ? 'popular'
        : (orderings.isNotEmpty ? orderings.first.value : '');
    return FilterCatalog(
      groups: groups,
      defaults: {if (defaultOrdering.isNotEmpty) 'ordering': defaultOrdering},
    );
  }

  @override
  Future<List<Comic>> recommend(int offset, int limit) async {
    try {
      final root = await _get(
        '/api/v3/recs',
        params: [
          const MapEntry('format', 'json'),
          MapEntry('limit', limit.clamp(1, _apiMaxLimit).toString()),
          MapEntry('offset', (offset < 0 ? 0 : offset).toString()),
          const MapEntry('pos', '3200102'),
        ],
      );
      final list = _parseEntryList(root);
      if (list.isNotEmpty) return list;
    } catch (_) {
      // 推荐接口不可用就回退到发现列表
    }
    return discover(offset, limit, true);
  }

  @override
  Future<List<Comic>> browse(
    Map<String, String> filter,
    int offset,
    int limit,
  ) async {
    final orderingRaw = (filter['ordering'] ?? '').trim();
    final ordering = orderingRaw.isEmpty
        ? '-popular'
        : (orderingRaw.startsWith('-') ? orderingRaw : '-$orderingRaw');
    final theme = (filter['theme'] ?? '').trim();
    final top = (filter['top'] ?? '').trim();
    final params = <MapEntry<String, String>>[
      MapEntry('limit', limit.clamp(1, _apiMaxLimit).toString()),
      MapEntry('offset', (offset < 0 ? 0 : offset).toString()),
      MapEntry('ordering', ordering),
      if (theme.isNotEmpty) MapEntry('theme', theme),
      if (top.isNotEmpty) MapEntry('top', top),
    ];
    final first = _comicList(await _get('/api/v3/comics', params: params))
        .map(_parseComic)
        .whereType<Comic>()
        .toList();
    if (first.isNotEmpty) return first;
    try {
      final lite = await _get('/api/v3/comics', params: params, lite: true);
      return _comicList(lite).map(_parseComic).whereType<Comic>().toList();
    } catch (_) {
      return const [];
    }
  }

  /// 详情接口 `/api/v3/comic2/{pw}`：一次拿到状态 / 更新时间 / 简介 / 标签与版本分组，缓存 5 分钟。
  Future<_Comic2Data> _fetchComic2(String pw) async {
    final hit = _cached(_detailCache, pw);
    if (hit != null) return hit;
    final root = await _get(
      '/api/v3/comic2/$pw',
      params: const [
        MapEntry('in_mainland', 'true'),
        MapEntry('request_id', ''),
      ],
    );
    if (root['comic'] is! Map) {
      throw const RiskControlException(
        '详情接口没有返回作品（官方接口限流/返回空数据，或该作品已下架）——等几分钟或换网络再试',
      );
    }
    _clearApiBlocked();
    final parsed = parseComic2(root);
    _putCache<_Comic2Data>(_detailCache, pw, parsed);
    return parsed;
  }

  Future<ComicDetail?> _detailFromApi(Comic comic) async {
    final data = await _fetchComic2(comic.pw.trim());
    return data.detail;
  }

  @override
  Future<ComicDetail?> detail(Comic comic) async {
    final pw = comic.pw.trim();
    if (pw.isEmpty) return null;
    if (!_apiCoolingDown) {
      try {
        return await (_apiDetail ?? _detailFromApi)(comic);
      } on RiskControlException {
        _markApiBlocked();
      } catch (_) {
        // 接口异常（限流 / 被拒 / 网络）：改用网页通道读取详情
      }
    }
    try {
      final d = await _web.detail(comic);
      if (d != null && !d.isEmpty) return d;
    } catch (_) {
      // 网页通道也不可用：返回 null，由界面回退到列表里的简介 / 标签
    }
    _clearApiBlocked();
    return null;
  }

  @override
  Future<ChapterList> chapters(Comic comic, {String group = ''}) async {
    Object? apiErr;
    if (!_apiCoolingDown) {
      try {
        return await (_apiChapters ?? _chaptersFromApi)(comic, group: group);
      } on RiskControlException catch (e) {
        apiErr = e;
        _markApiBlocked();
      } catch (e) {
        apiErr = e;
      }
    }
    try {
      return await _chaptersFromWeb(comic, group: group);
    } catch (webErr) {
      _clearApiBlocked();
      if (apiErr != null) {
        final a = apiErr is SourceException
            ? apiErr.message
            : describeError(apiErr);
        final w = webErr is SourceException
            ? webErr.message
            : describeError(webErr);
        throw SourceException('$a；网页通道兜底也失败：$w');
      }
      rethrow;
    }
  }

  /// 网页通道目录兜底：章节 ID 与接口版一致；把接口分组 key 翻成网页分组名。
  Future<ChapterList> _chaptersFromWeb(Comic comic, {String group = ''}) async {
    var wanted = group.trim();
    if (wanted.isNotEmpty) {
      final cached = _cached(_detailCache, comic.pw);
      if (cached != null) {
        for (final g in cached.groups) {
          if (g.key == wanted) {
            wanted = g.name;
            break;
          }
        }
      }
    }
    return _web.chapters(comic, group: wanted);
  }

  Future<ChapterList> _chaptersFromApi(
    Comic comic, {
    String group = '',
  }) async {
    // 1) 详情拿版本分组（全部 / 单行本 / 其它汉化版 …），未指定时优先「全部」分组
    final data = await _fetchComic2(comic.pw);
    final groups = data.groups;
    final wanted = group.trim();
    String active;
    final hit = wanted.isEmpty
        ? const <ChapterGroup>[]
        : groups
              .where((g) => g.key == wanted || g.name == wanted)
              .toList();
    if (hit.isNotEmpty) {
      active = hit.first.key;
    } else {
      final all = groups.where((g) => g.name == _allGroupName);
      active = all.isNotEmpty
          ? all.first.key
          : (groups.isNotEmpty ? groups.first.key : 'default');
    }
    final groupPath = active;

    // 2) 拉目录（按 total 翻页，避免长作品只拿到前 100 话）；结果缓存 5 分钟
    final cacheKey = '${comic.pw}|$groupPath';
    final cachedList = _cached(_chaptersCache, cacheKey);
    List<Chapter> all;
    if (cachedList != null) {
      all = cachedList;
    } else {
      final acc = <Chapter>[];
      var offset = 0;
      const pageSize = 100;
      var total = 0x7fffffff;
      var guard = 0;
      while (offset < total && guard < 40) {
        guard++;
        final root = await _get(
          '/api/v3/comic/${comic.pw}/group/$groupPath/chapters',
          params: [
            const MapEntry('limit', '$pageSize'),
            MapEntry('offset', '$offset'),
            const MapEntry('in_mainland', 'true'),
            const MapEntry('request_id', ''),
          ],
        );
        final res = root;
        total = _int(res['total']);
        final rawList = res['list'];
        final page = rawList is List
            ? rawList
                  .whereType<Map>()
                  .map((e) => _parseChapter(Map<String, dynamic>.from(e)))
                  .whereType<Chapter>()
                  .toList()
            : <Chapter>[];
        if (page.isEmpty) break;
        acc.addAll(page);
        offset += pageSize;
      }
      if (acc.isEmpty) {
        throw const RiskControlException(
          '目录接口没有返回章节（官方接口限流/返回空数据，或该作品已下架）——等几分钟或换网络再试',
        );
      }
      _clearApiBlocked();
      _putCache(_chaptersCache, cacheKey, acc);
      all = acc;
    }

    final note = StringBuffer();
    if (all.length <= 3) note.write('章节很少，可能是新作或下架中。');
    return ChapterList(
      items: all,
      note: note.toString().trim(),
      lang: 'zh',
      groups: groups,
      activeGroup: active,
    );
  }

  Future<List<PageImage>> _pagesFromApi(Comic comic, Chapter chapter) async {
    final root = await _get(
      '/api/v3/comic/${comic.pw}/chapter2/${chapter.cid}',
      params: const [
        MapEntry('in_mainland', 'true'),
        MapEntry('request_id', ''),
      ],
    );
    final res = root;
    final chRaw = res['chapter'];
    if (chRaw is! Map) {
      throw const RiskControlException(
        '页图接口没有返回这一话（官方接口限流/返回空数据，或章节已下架）——等几分钟或换网络再试',
      );
    }
    final ch = Map<String, dynamic>.from(chRaw);
    final urls = ch['contents'] is List
        ? (ch['contents'] as List)
              .whereType<Map>()
              .map((e) => _str(e['url']))
              .toList()
        : <String>[];
    final words = ch['words'] is List
        ? (ch['words'] as List).map(_int).toList()
        : <int>[];
    var ordered = words.isNotEmpty ? orderPageUrls(urls, words) : urls;
    if (ordered.isEmpty) ordered = urls;
    if (ordered.isEmpty) {
      throw const RiskControlException(
        '页图接口返回的页图列表为空（官方接口限流或章节数据异常）——等几分钟或换网络再试',
      );
    }
    _clearApiBlocked();
    return [
      for (var i = 0; i < ordered.length; i++)
        PageImage(index: i, url: ordered[i]),
    ];
  }

  /// 网页密文通道兜底：接口被源站临时限制时仍能拿到同一话页图（同一 CDN、同一页序）。
  Future<List<PageImage>?> _pagesFromWeb(Comic comic, Chapter chapter) async {
    try {
      final list = await _web.pages(comic, chapter);
      if (list.isEmpty) return null;
      return [
        for (var i = 0; i < list.length; i++)
          PageImage(index: i, url: list[i].url),
      ];
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<PageImage>> pages(Comic comic, Chapter chapter) async {
    final key = '${comic.pw}|${chapter.cid}';
    final hit = _cached(_pagesCache, key);
    if (hit != null) return hit;

    final injectApi = _apiPages;
    Future<List<PageImage>> fromApi() async {
      final list = await (injectApi != null
          ? injectApi(comic, chapter)
          : _pagesFromApi(comic, chapter));
      if (list.isEmpty) {
        throw const RiskControlException(
          '页图接口返回的页图列表为空（官方接口限流或章节数据异常）——等几分钟或换网络再试',
        );
      }
      return list;
    }

    List<PageImage> pages;
    if (_apiCoolingDown) {
      final web = await _pagesFromWeb(comic, chapter);
      if (web != null) {
        pages = web;
      } else {
        _clearApiBlocked();
        pages = await fromApi();
      }
    } else {
      try {
        pages = await fromApi();
      } catch (apiErr) {
        if (apiErr is RiskControlException) _markApiBlocked();
        final web = await _pagesFromWeb(comic, chapter);
        if (web == null) {
          if (apiErr is SourceException) rethrow;
          throw SourceException(describeError(apiErr));
        }
        pages = web;
      }
    }
    _putCache(_pagesCache, key, pages);
    return pages;
  }

  /// 章节评论：`/api/v3/roasts?chapter_id=&limit=&offset=&_update=true`。
  /// 每页固定返回 10 条（新评论在前），`total` 为评论总数；`offset` 超出后由界面停止加载。
  @override
  Future<ChapterCommentFeed?> comments(
    Comic comic,
    Chapter chapter, {
    int offset = 0,
    int limit = 10,
  }) async {
    final cid = chapter.cid.trim();
    if (cid.isEmpty) return null;
    final off = offset < 0 ? 0 : offset;
    final root = await _get(
      '/api/v3/roasts',
      params: [
        MapEntry('chapter_id', cid),
        MapEntry('limit', '${limit.clamp(1, _apiMaxLimit)}'),
        MapEntry('offset', '$off'),
        const MapEntry('_update', 'true'),
      ],
      lite: true,
      timeout: const Duration(seconds: 8),
    );
    return parseChapterCommentFeed(root, offset: off);
  }

  static const String browserUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/113.0.0.0 Safari/537.36';
  static const String appUa = 'COPY/3.0.6';
  static const String appVersion = '3.0.6';
  static const String umString = 'b4c89ca4104ea9a97750314d791520ac';

  /// x-auth-signature 的 HMAC-SHA256 密钥（Base64 解码后为 32 字节 ASCII）。
  static const String authSecret = '3af08590311032efe0660550a0563a53';
  static const String defaultReferer = 'https://www.copy20.com/';
  static const String defaultHomepage = 'https://www.copy20.com';
  static const String defaultHost = 'https://api.copy-manga.com';

  static const int _maxProbeHosts = 6;
  static const int _probeBudgetMs = 7000;
  static const int _raceBudgetMs = 7000;
  static const int _hostCooldownMs = 120000;
  static const int _cacheTtlMs = 300000;

  static const List<String> _cdnMarkers = [
    'mangafunb',
    'xsskc',
    'mangacopy',
    '2026copy',
    'copy-manga',
    'copy20',
    'copymanga',
  ];

  /// 页序修复：contents 被打乱，words[i] 是第 i 张图的正确位置。
  /// contents.zip(words) 配对后按 word 排序取 url。
  static List<String> orderPageUrls(List<String> contents, List<int> words) {
    final n = math.min(contents.length, words.length);
    final pairs = [for (var i = 0; i < n; i++) MapEntry(words[i], contents[i])];
    pairs.sort((a, b) => a.key.compareTo(b.key));
    return pairs.map((e) => e.value).toList();
  }
}

typedef _Comic2Data = ({ComicDetail detail, List<ChapterGroup> groups});

class _Timed<T> {
  final T value;
  final int at;

  const _Timed(this.value, this.at);
}

class _RaceResult {
  final String host;
  final Map<String, dynamic>? root;
  final Object? error;

  const _RaceResult({this.host = '', this.root, this.error});
}

class _ProbeOutcome {
  final String base;
  final List<Comic>? list;
  final Object? error;

  const _ProbeOutcome(this.base, this.list, this.error);
}
