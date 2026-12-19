import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../app_info.dart';
import '../models.dart';
import 'comic_source.dart';
import 'http.dart';
import 'probe_cache.dart';
import 'source_bundle.dart';
import 'source_config.dart';
import 'storage.dart';

const String _keyList = 'sources_list';
const String _keyActive = 'sources_active';
const String _keyProbeCache = 'probe_cache';

/// 一次性迁移标记：把默认源从网页通道切回 v3 接口。
const String _flagV3Primary = 'migrate_v3_primary_v3';

/// 数据源注册表 —— 可持久化、可增删、可禁用、可手动切换。
class SourceRegistry extends ChangeNotifier {
  SourceRegistry._();

  static final SourceRegistry instance = SourceRegistry._();

  /// 未 init 时的兜底 UA，保证图片请求永远有可识别的头。
  static const String defaultImageUa = appUserAgent;

  /// 启动后台自动选源时每个源的探活预算。
  static const int autoProbeTimeoutMs = 8000;

  /// 「测试」按钮 / 自动选源的单源预算，按引擎给。
  static int probeTimeoutMs(SourceEngine engine) => switch (engine) {
        SourceEngine.copymangaWeb => 18000,
        SourceEngine.copymanga => 12000,
        SourceEngine.mangadex => 12000,
      };

  KeyValueStore? _store;
  List<SourceEntry> _entries = [];
  String _activeId = '';
  int _revision = 0;
  Map<String, CachedProbe> _probes = {};
  int _userSwitchSeq = 0;
  int _idSeq = 0;

  ComicSource? _fallback;

  /// 测试注入的假源（不读写真实配置）。
  ComicSource? _testSource;

  List<SourceEntry> get entries => List.unmodifiable(_entries);
  String get activeId => _activeId;
  int get revision => _revision;

  SourceEntry? get activeEntry {
    final cur = find(_activeId);
    if (cur != null) return cur;
    for (final e in _entries) {
      if (e.config.enabled) return e;
    }
    return null;
  }

  ComicSource active() =>
      _testSource ?? activeEntry?.source ?? (_fallback ??= SourceFactory.build(BuiltInSources.mangadex));

  /// 按 id 找源（含测试注入源）；找不到返回 null（数据源被删除）。
  ComicSource? sourceById(String id) {
    if (id.isEmpty) return null;
    final t = _testSource;
    if (t != null && t.id == id) return t;
    return find(id)?.source;
  }

  /// 该漫画来源是否还可用：未记录来源（旧数据）视为跟随当前源。
  bool knowsComicSource(Comic c) => c.sourceId.isEmpty || sourceById(c.sourceId) != null;

  /// 解析漫画所属源的 id 与显示名：有来源用来源，旧数据回退到当前源。
  ({String id, String name}) sourceOfComic(Comic c) {
    final sid = c.sourceId;
    if (sid.isNotEmpty) {
      final s = sourceById(sid);
      if (s != null) return (id: sid, name: s.displayName);
      return (id: sid, name: c.sourceName.isNotEmpty ? c.sourceName : sid);
    }
    final a = active();
    return (id: a.id, name: a.displayName);
  }

  /// 测试用：把当前源替换成假实现，不触碰真实配置与网络。
  @visibleForTesting
  void setTestSource(ComicSource source) {
    _testSource = source;
    _activeId = source.id;
    _revision++;
    notifyListeners();
  }

  void init(KeyValueStore store) {
    if (_store != null) return;
    _store = store;
    _load();
  }

  @visibleForTesting
  void resetForTest() {
    _store = null;
    _entries = [];
    _activeId = '';
    _revision = 0;
    _probes = {};
    _userSwitchSeq = 0;
    _idSeq = 0;
    _fallback = null;
    _testSource = null;
  }

  CachedProbe? cachedProbe(String id) => _probes[id];

  SourceEntry? find(String id) {
    for (final e in _entries) {
      if (e.config.id == id) return e;
    }
    return null;
  }

  // ---------------- 读 ----------------

  /// 按 url 找该带什么图片请求头。当前源优先，其余按注册顺序兜底。
  Map<String, String> imageHeadersFor(String url) {
    final cur = activeEntry;
    final order = <SourceEntry>[
      ?cur,
      ..._entries.where((e) => e != cur),
    ];
    for (final e in order) {
      final h = e.source.imageHeaders(url);
      if (h != null) return h;
    }
    return const {'User-Agent': defaultImageUa};
  }

  // ---------------- 切换 / 启用 ----------------

  bool setActive(String id, {bool user = false}) {
    if (user) _userSwitchSeq++;
    final e = find(id);
    if (e == null) return false;
    if (!e.config.enabled) return false;
    if (_activeId == id) return true;
    _activeId = id;
    _revision++;
    notifyListeners();
    _save();
    return true;
  }

  void setEnabled(String id, bool on) {
    var changed = false;
    final list = <SourceEntry>[];
    for (final e in _entries) {
      if (e.config.id == id && e.config.enabled != on) {
        changed = true;
        final c = e.config.copyWith(enabled: on);
        list.add(SourceEntry(c, SourceFactory.build(c)));
      } else {
        list.add(e);
      }
    }
    if (!changed) return;
    _commit(list);
  }

  /// 启动选源：上次用过的优先，其次按列表顺序；优先用 12 小时内的成功探活缓存。
  Future<ComicSource> auto({
    int perSourceTimeoutMs = autoProbeTimeoutMs,
    bool Function()? keepGoing,
  }) async {
    final enabled = _entries.where((e) => e.config.enabled).toList();
    if (enabled.isEmpty) return active();
    final lastId = _activeId;
    final ordered = [
      ...enabled.where((e) => e.config.id == lastId),
      ...enabled.where((e) => e.config.id != lastId),
    ];
    final seq = _userSwitchSeq;
    final keep = keepGoing ?? () => _userSwitchSeq == seq;
    final preferred = ordered.first;
    final now = DateTime.now().millisecondsSinceEpoch;

    if (ProbeCache.isReusable(_probes[preferred.config.id], preferred.config.hosts, now)) {
      if (keep()) setActive(preferred.config.id);
      return preferred.source;
    }

    final jobs = List<Future<ProbeResult>?>.filled(ordered.length, null);
    for (var i = 0; i < ordered.length; i++) {
      final e = ordered[i];
      final knownOk = ProbeCache.isReusable(_probes[e.config.id], e.config.hosts, now);
      if (!knownOk) jobs[i] = _probeAndRecord(e, perSourceTimeoutMs, now);
    }
    SourceEntry? winner;
    for (var i = 0; i < ordered.length; i++) {
      if (!keep()) break;
      final job = jobs[i];
      final ok = job == null ? true : (await job).ok;
      if (ok) {
        winner = ordered[i];
        break;
      }
    }
    if (!keep()) return active();
    final chosen = winner ?? ordered.first;
    setActive(chosen.config.id);
    return chosen.source;
  }

  /// 后台补测：只探「缓存缺失或过期」的启用源，不改变当前选中的源。
  Future<int> refreshStale({int perSourceTimeoutMs = 0}) async {
    var ok = 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final e in _entries.where((e) => e.config.enabled).toList()) {
      if (ProbeCache.isReusable(_probes[e.config.id], e.config.hosts, now)) continue;
      final r = await _probeAndRecord(e, perSourceTimeoutMs, DateTime.now().millisecondsSinceEpoch);
      if (r.ok) ok++;
    }
    return ok;
  }

  /// 单个源探活，供「数据源」页的测试按钮用。用户点「测试」就是要现在的结论，所以不吃缓存。
  Future<ProbeResult> probe(String id, {int timeoutMs = 0}) async {
    final e = find(id);
    if (e == null) return const ProbeResult(false, '源不存在');
    return _probeAndRecord(e, timeoutMs, DateTime.now().millisecondsSinceEpoch);
  }

  Future<ProbeResult> _probeAndRecord(SourceEntry e, int timeoutMs, int now) async {
    final budget = timeoutMs > 0 ? timeoutMs : probeTimeoutMs(e.config.engine);
    ProbeResult r;
    final sw = Stopwatch()..start();
    try {
      r = await e.source.probe().timeout(Duration(milliseconds: budget));
    } on TimeoutException {
      final label = budget >= 1000 ? '${budget ~/ 1000} 秒' : '$budget 毫秒';
      r = ProbeResult(false, '探活超时（$label）', elapsedMs: budget);
    } catch (err) {
      r = ProbeResult(
        false,
        err is SourceException ? err.message : describeError(err),
        elapsedMs: sw.elapsedMilliseconds,
      );
    }
    _record(e, r, now);
    return r;
  }

  void _record(SourceEntry e, ProbeResult r, int now) {
    _probes = {
      ..._probes,
      e.config.id: CachedProbe(
        host: r.endpoint,
        ok: r.ok,
        checkedAt: now,
        latencyMs: r.elapsedMs,
        hostsKey: ProbeCache.hostsKey(e.config.hosts),
        message: r.message,
      ),
    };
    _store?.setString(_keyProbeCache, ProbeCache.encode(_probes));
    notifyListeners();
  }

  // ---------------- 增删改 ----------------

  String newId(SourceEngine engine) {
    final ts = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    final seq = (++_idSeq).toRadixString(36);
    return '${engine.key}-$ts-$seq';
  }

  /// 新增源。成功返回创建的条目；校验失败抛 [ArgumentError]。
  SourceEntry add(SourceConfig cfg) {
    final clean = cfg.copyWith(
      id: cfg.id.trim().isEmpty ? newId(cfg.engine) : cfg.id.trim(),
      builtIn: false,
      hosts: cfg.hosts.map(SourceConfig.normalizeHost).whereType<String>().toSet().toList(),
    );
    final err = _validate(clean);
    if (err != null) throw ArgumentError(err);
    if (find(clean.id) != null) throw ArgumentError('id 已存在，请换一个');
    final e = SourceEntry(clean, SourceFactory.build(clean));
    _commit([..._entries, e]);
    return e;
  }

  void update(SourceConfig cfg) {
    final idx = _entries.indexWhere((e) => e.config.id == cfg.id);
    if (idx < 0) throw ArgumentError('源不存在');
    final old = _entries[idx];
    final clean = cfg.copyWith(
      builtIn: old.config.builtIn,
      hosts: cfg.hosts.map(SourceConfig.normalizeHost).whereType<String>().toSet().toList(),
    );
    final err = _validate(clean);
    if (err != null) throw ArgumentError(err);
    final list = List<SourceEntry>.from(_entries);
    list[idx] = SourceEntry(clean, SourceFactory.build(clean));
    _commit(list);
  }

  /// 批量导入配置（来自 URL / 文件 / 剪贴板 / 订阅刷新）。按 id 新增或更新：
  /// - 内置源允许用同类型配置更新节点与名称，但类型不可更换，启用状态保留；
  /// - 自建源同 id 覆盖配置，启用状态保留；
  /// - [originUrl] 非空时记为这些源的订阅来源，否则保留原有来源。
  ImportApplyResult importMany(List<SourceConfig> configs, {String originUrl = ''}) {
    if (configs.isEmpty) return const ImportApplyResult(added: 0, updated: 0);
    final list = List<SourceEntry>.from(_entries);
    var added = 0;
    var updated = 0;
    for (final raw in configs) {
      final id = raw.id.trim();
      if (id.isEmpty) continue;
      final clean = raw.copyWith(
        id: id,
        builtIn: false,
        hosts: raw.hosts.map(SourceConfig.normalizeHost).whereType<String>().toList(),
      );
      if (_validate(clean) != null) continue;
      final idx = list.indexWhere((e) => e.config.id == id);
      if (idx >= 0) {
        final old = list[idx].config;
        final defaultCfg = BuiltInSources.defaultFor(id);
        final builtIn = old.builtIn || defaultCfg != null;
        if (builtIn) {
          final engine = old.builtIn ? old.engine : defaultCfg!.engine;
          if (clean.engine != engine) continue;
          final merged = clean.copyWith(
            engine: engine,
            builtIn: true,
            enabled: old.enabled,
            sourceUrl: originUrl.isNotEmpty ? originUrl : old.sourceUrl,
          );
          list[idx] = SourceEntry(merged, SourceFactory.build(merged));
        } else {
          final merged = clean.copyWith(
            builtIn: false,
            enabled: old.enabled,
            sourceUrl: originUrl.isNotEmpty ? originUrl : old.sourceUrl,
          );
          list[idx] = SourceEntry(merged, SourceFactory.build(merged));
        }
        updated++;
      } else {
        final fresh = clean.copyWith(builtIn: false, sourceUrl: originUrl);
        list.add(SourceEntry(fresh, SourceFactory.build(fresh)));
        added++;
      }
    }
    if (added == 0 && updated == 0) return const ImportApplyResult(added: 0, updated: 0);
    _commit(list);
    return ImportApplyResult(added: added, updated: updated);
  }

  /// 内置源不可删，只能禁用或恢复默认。
  bool remove(String id) {    final e = find(id);
    if (e == null || e.config.builtIn) return false;
    _commit(_entries.where((x) => x.config.id != id).toList());
    return true;
  }

  /// 把内置源恢复成出厂节点（保留启用状态）。
  bool resetBuiltIn(String id) {
    final def = BuiltInSources.defaultFor(id);
    final old = find(id);
    if (def == null || old == null) return false;
    final fresh = def.copyWith(enabled: old.config.enabled);
    final list = [
      for (final e in _entries)
        if (e.config.id == id) SourceEntry(fresh, SourceFactory.build(fresh)) else e,
    ];
    _commit(list);
    return true;
  }

  bool isCustomized(String id) {
    final def = BuiltInSources.defaultFor(id);
    final cur = find(id)?.config;
    if (def == null || cur == null) return false;
    if (!_listEquals(cur.hosts, def.hosts)) return true;
    return cur.referer != def.referer || cur.homepage != def.homepage || cur.name != def.name;
  }

  String? _validate(SourceConfig cfg) {
    if (cfg.name.trim().isEmpty) return '名称不能为空';
    if (cfg.hosts.isEmpty) return '至少填一个有效的节点地址';
    if (cfg.engine == SourceEngine.copymanga && cfg.hosts.first.startsWith('http://')) {
      return '请使用 https 地址';
    }
    return null;
  }

  void _commit(List<SourceEntry> entries, {String? activeId}) {
    final want = activeId ?? _activeId;
    String validActive = '';
    for (final e in entries) {
      if (e.config.id == want && e.config.enabled) {
        validActive = e.config.id;
        break;
      }
    }
    if (validActive.isEmpty) {
      for (final e in entries) {
        if (e.config.enabled) {
          validActive = e.config.id;
          break;
        }
      }
    }
    _entries = entries;
    _activeId = validActive;
    // 源被删或节点被改：旧结论描述的是另一个后端，留着只会误导
    final nextProbes = <String, CachedProbe>{};
    _probes.forEach((id, cached) {
      final cfg = find(id)?.config;
      if (cfg != null && cached.hostsKey == ProbeCache.hostsKey(cfg.hosts)) {
        nextProbes[id] = cached;
      }
    });
    _probes = nextProbes;
    _revision++;
    notifyListeners();
    _save();
  }

  void _save() {
    final store = _store;
    if (store == null) return;
    store.setString(_keyList, jsonEncode(_entries.map((e) => e.config.toJson()).toList()));
    store.setString(_keyActive, _activeId);
    store.setString(_keyProbeCache, ProbeCache.encode(_probes));
  }

  void _load() {
    final store = _store;
    final storedRaw = <SourceConfig>[];
    if (store != null) {
      try {
        final raw = store.getString(_keyList);
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            for (final el in decoded) {
              if (el is! Map) continue;
              final c = SourceConfig.fromJson(Map<String, dynamic>.from(el));
              if (c != null) storedRaw.add(c);
            }
          }
        }
      } catch (_) {
        storedRaw.clear();
      }
    }

    // 内置源落盘节点若恰好还是旧版出厂默认（已全部失效），升级成当前出厂默认；用户改过的不动。
    // 旧版出厂文案（长说明、旧名称）也一并换成新版简洁默认；用户自己改过的不动。
    var upgraded = false;
    final stored = <SourceConfig>[];
    const legacy = <String, List<String>>{
      BuiltInSources.v3Id: BuiltInSources.legacyCopyHosts,
      BuiltInSources.webId: BuiltInSources.legacyCopySiteHosts,
    };
    const legacyNotes = <String, Set<String>>{
      BuiltInSources.v3Id: {'拷贝漫画 v3 接口（默认主通道）· 官方 App 完整安全头（HMAC 签名 + 设备信息）· 动态节点 + 并发降级'},
      BuiltInSources.webId: {
        '拷贝漫画网页通道（备用）：搜索走站内接口，章节/页图走页面变量密文解密 · 动态节点优先 · 失败节点冷却 · 网络受限时优先用 v3 接口源',
      },
      'mangadex': {'MangaDex 官方公开 API · 详情/目录/页图全开放 · 优先取中文章节，无中文时回退并标注'},
    };
    const legacyNames = <String, Set<String>>{
      BuiltInSources.webId: {'拷贝漫画 · 网页通道'},
    };
    for (final c in storedRaw) {
      final old = legacy[c.id];
      final fresh = BuiltInSources.defaultFor(c.id);
      if (old != null && fresh != null && _listEquals(c.hosts, old)) {
        final same = _listEquals(fresh.hosts, c.hosts) &&
            fresh.homepage == c.homepage &&
            fresh.referer == c.referer &&
            fresh.name == c.name;
        if (!same) {
          upgraded = true;
          stored.add(fresh.copyWith(id: c.id, enabled: c.enabled, builtIn: true));
          continue;
        }
      }
      var cleaned = c;
      if (fresh != null && cleaned.builtIn) {
        if ((legacyNotes[cleaned.id] ?? const <String>{}).contains(cleaned.note)) {
          cleaned = cleaned.copyWith(note: fresh.note);
        }
        if ((legacyNames[cleaned.id] ?? const <String>{}).contains(cleaned.name)) {
          cleaned = cleaned.copyWith(name: fresh.name);
        }
        if (cleaned.note != c.note || cleaned.name != c.name) upgraded = true;
      }
      stored.add(cleaned);
    }

    final merged = <SourceEntry>[];
    for (final def in BuiltInSources.all) {
      SourceConfig? hit;
      for (final c in stored) {
        if (c.id == def.id) {
          hit = c.copyWith(builtIn: true);
          break;
        }
      }
      final cfg = hit ?? def;
      merged.add(SourceEntry(cfg, SourceFactory.build(cfg)));
    }
    for (final c in stored.where((c) => !c.builtIn)) {
      if (merged.any((m) => m.config.id == c.id)) continue;
      final clean = c.copyWith(builtIn: false);
      merged.add(SourceEntry(clean, SourceFactory.build(clean)));
    }

    final savedActive = store?.getString(_keyActive) ?? '';
    _probes = ProbeCache.decode(store?.getString(_keyProbeCache));

    var restored = '';
    for (final e in merged) {
      if (e.config.id == savedActive && e.config.enabled) {
        restored = e.config.id;
        break;
      }
    }
    if (restored.isEmpty) {
      for (final e in merged) {
        if (e.config.enabled) {
          restored = e.config.id;
          break;
        }
      }
    }
    _entries = merged;
    _activeId = _migrateToV3Primary(merged, restored);
    _revision++;
    notifyListeners();
    if (upgraded) _save();
  }

  String _migrateToV3Primary(List<SourceEntry> merged, String restored) {
    final store = _store;
    if (store == null) return restored;
    if (store.getString('flag_$_flagV3Primary') != null) return restored;
    store.setString('flag_$_flagV3Primary', '1');
    if (restored != BuiltInSources.webId) return restored;
    for (final e in merged) {
      if (e.config.id == BuiltInSources.v3Id && e.config.enabled) return e.config.id;
    }
    return restored;
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// 仅供调试/日志用。
  String summary() => _entries.map((e) => e.config.name).join(' / ');
}
