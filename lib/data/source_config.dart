import 'comic_source.dart';
import 'copymanga_site_source.dart';
import 'copymanga_source.dart';
import 'mangadex_source.dart';

/// 源引擎 —— 决定「用哪一套协议去读」。
enum SourceEngine {
  copymangaWeb(
    key: 'copymanga_web',
    label: '拷贝漫画（网页版）',
    hostLabel: '站点地址',
    hostPlaceholder: 'https://www.copy5000.com',
  ),
  copymanga(
    key: 'copymanga',
    label: '拷贝漫画',
    hostLabel: '接口地址',
    hostPlaceholder: 'https://api.copy-manga.com',
  ),
  mangadex(
    key: 'mangadex',
    label: 'MangaDex',
    hostLabel: 'API 地址',
    hostPlaceholder: 'https://api.mangadex.org',
  );

  final String key;
  final String label;
  final String hostLabel;
  final String hostPlaceholder;

  const SourceEngine({
    required this.key,
    required this.label,
    required this.hostLabel,
    required this.hostPlaceholder,
  });

  static SourceEngine of(String key) =>
      SourceEngine.values.firstWhere((e) => e.key == key, orElse: () => SourceEngine.copymanga);

  /// 严格按 key 查找，找不到返回 null（导入配置校验用）。
  static SourceEngine? fromKey(String key) {
    final k = key.trim().toLowerCase();
    for (final e in SourceEngine.values) {
      if (e.key == k) return e;
    }
    return null;
  }
}

/// 一个数据源的完整配置。内置源和用户自建源用同一个结构。
class SourceConfig {
  /// 稳定 id，写进阅读进度的命名空间，不允许在编辑时改动。
  final String id;
  final String name;
  final SourceEngine engine;

  /// 节点池，按优先级排序。第一个是默认节点。
  final List<String> hosts;

  /// 源站主页。Referer 留空时用它兜底。
  final String homepage;

  /// 拷贝接口要求的 Referer。
  final String referer;

  /// MangaDex 兼容源的封面 CDN 前缀，留空用官方 uploads。
  final String coverBase;

  /// 界面上展示的一句话说明。
  final String note;

  /// 订阅来源 URL：从链接导入时记录，刷新时按它重新拉取配置；本地添加/导入为空。
  final String sourceUrl;

  /// 内置源不可删除，只能禁用或改节点。
  final bool builtIn;
  final bool enabled;

  const SourceConfig({
    required this.id,
    required this.name,
    required this.engine,
    required this.hosts,
    this.homepage = '',
    this.referer = '',
    this.coverBase = '',
    this.note = '',
    this.sourceUrl = '',
    this.builtIn = false,
    this.enabled = true,
  });

  SourceConfig copyWith({
    String? id,
    String? name,
    SourceEngine? engine,
    List<String>? hosts,
    String? homepage,
    String? referer,
    String? coverBase,
    String? note,
    String? sourceUrl,
    bool? builtIn,
    bool? enabled,
  }) =>
      SourceConfig(
        id: id ?? this.id,
        name: name ?? this.name,
        engine: engine ?? this.engine,
        hosts: hosts ?? this.hosts,
        homepage: homepage ?? this.homepage,
        referer: referer ?? this.referer,
        coverBase: coverBase ?? this.coverBase,
        note: note ?? this.note,
        sourceUrl: sourceUrl ?? this.sourceUrl,
        builtIn: builtIn ?? this.builtIn,
        enabled: enabled ?? this.enabled,
      );

  /// 去掉协议和路径后的主机名，用于图片请求头匹配。
  String get primaryHost => hostOf(hosts.isEmpty ? '' : hosts.first);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'engine': engine.key,
        'hosts': hosts,
        'homepage': homepage,
        'referer': referer,
        'coverBase': coverBase,
        'note': note,
        'sourceUrl': sourceUrl,
        'builtIn': builtIn,
        'enabled': enabled,
      };

  static SourceConfig? fromJson(Map<String, dynamic> o) {
    final id = '${o['id'] ?? ''}'.trim();
    if (id.isEmpty) return null;
    final hosts = (o['hosts'] is List)
        ? (o['hosts'] as List)
            .map((e) => normalizeHost('$e'))
            .whereType<String>()
            .toList()
        : <String>[];
    if (hosts.isEmpty) return null;
    final name = '${o['name'] ?? ''}';
    return SourceConfig(
      id: id,
      name: name.isEmpty ? id : name,
      engine: SourceEngine.of('${o['engine'] ?? ''}'),
      hosts: hosts,
      homepage: '${o['homepage'] ?? ''}',
      referer: '${o['referer'] ?? ''}',
      coverBase: '${o['coverBase'] ?? ''}',
      note: '${o['note'] ?? ''}',
      sourceUrl: '${o['sourceUrl'] ?? ''}',
      builtIn: o['builtIn'] == true,
      enabled: o['enabled'] != false,
    );
  }

  /// 规范化节点地址：补协议、统一小写主机名、去尾斜杠、必须是可解析的域名。
  static String? normalizeHost(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    if (!s.toLowerCase().startsWith('http://') && !s.toLowerCase().startsWith('https://')) {
      s = 'https://$s';
    }
    s = s.replaceFirst(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(s);
    final host = uri?.host ?? '';
    if (uri == null || host.isEmpty || !host.contains('.')) return null;
    final b = StringBuffer('${uri.scheme.toLowerCase()}://${host.toLowerCase()}');
    if (uri.hasPort) b.write(':${uri.port}');
    if (uri.path.isNotEmpty && uri.path != '/') b.write(uri.path);
    if (uri.hasQuery) b.write('?${uri.query}');
    return b.toString();
  }

  /// 多行 / 逗号 / 空格 / 分号分隔都接受，去重保序；`#` 之后当注释丢掉。
  static List<String> parseHosts(String raw) {
    final out = <String>[];
    final seen = <String>{};
    for (final line in raw.split('\n')) {
      final body = line.split('#').first.trim();
      if (body.isEmpty) continue;
      for (final piece in body.split(RegExp(r'[,，、\s\t;；]+'))) {
        final h = normalizeHost(piece);
        if (h != null && seen.add(h)) out.add(h);
      }
    }
    return out;
  }

  /// 主机名，用于判断「这张图是不是这个源的」。
  static String hostOf(String url) {
    final s = url.trim();
    if (s.isEmpty) return '';
    final p = Uri.tryParse(s);
    if (p != null && p.host.isNotEmpty) return p.host;
    final q = Uri.tryParse('https://$s');
    return q?.host ?? '';
  }
}

/// 内置源的出厂配置。
class BuiltInSources {
  static const String webId = 'copymanga_web';
  static const String v3Id = 'copymanga';

  /// 旧版内置接口节点池（已基本失效，仅用于旧配置迁移）。
  static const List<String> legacyCopyHosts = [
    'https://api.copy-manga.com',
    'https://api.mangacopy.com',
    'https://api.copy202602.com',
    'https://api.manga2026.xyz',
    'https://api.copymanga.site',
    'https://api.copymanga.org',
    'https://api.copymanga.tv',
    'https://api.copymanga.info',
    'https://api.copymanga.net',
    'https://api.xsskc.com',
  ];

  /// 内置接口节点，按顺序尝试；Network2 动态节点会插到它们前面。
  static const List<String> copyHosts = [
    'https://api.copy-manga.com',
    'https://api.copy202601.com',
    'https://api.copy2000.online',
  ];

  /// 旧版内置网页节点池（已基本失效，仅用于旧配置迁移）。
  static const List<String> legacyCopySiteHosts = [
    'https://www.2026copy.com',
    'https://2026copy.com',
    'https://www.2025copy.com',
    'https://2025copy.com',
    'https://www.mangacopy.com',
    'https://mangacopy.com',
    'https://www.copy3000.com',
    'https://www.2027copy.com',
    'https://2027copy.com',
  ];

  /// 内置网页节点池；目录发现节点排在静态池前面。
  static const List<String> copySiteHosts = [
    'https://www.copy5000.com',
    'https://copy5000.com',
    'https://www.copy4000.com',
    'https://copy4000.com',
  ];

  static const SourceConfig copymanga = SourceConfig(
    id: v3Id,
    name: '拷贝漫画',
    engine: SourceEngine.copymanga,
    hosts: copyHosts,
    homepage: 'https://www.copy20.com',
    referer: 'https://www.copy20.com/',
    builtIn: true,
  );

  static const SourceConfig copymangaWeb = SourceConfig(
    id: webId,
    name: '拷贝漫画（网页版）',
    engine: SourceEngine.copymangaWeb,
    hosts: copySiteHosts,
    homepage: 'https://www.copy5000.com',
    builtIn: true,
  );

  static const SourceConfig mangadex = SourceConfig(
    id: 'mangadex',
    name: 'MangaDex',
    engine: SourceEngine.mangadex,
    hosts: ['https://api.mangadex.org'],
    homepage: 'https://mangadex.org',
    coverBase: 'https://uploads.mangadex.org',
    builtIn: true,
  );

  /// 顺序即自动选源的优先级：v3 接口源第一。
  static const List<SourceConfig> all = [copymanga, copymangaWeb, mangadex];

  static SourceConfig? defaultFor(String id) {
    for (final c in all) {
      if (c.id == id) return c;
    }
    return null;
  }
}

/// 由配置构造实现。加一个引擎 = 这里加一行。
class SourceFactory {
  static ComicSource build(SourceConfig cfg) => switch (cfg.engine) {
        SourceEngine.copymanga => CopymangaSource(cfg),
        SourceEngine.copymangaWeb => CopymangaSiteSource(cfg),
        SourceEngine.mangadex => MangaDexSource(cfg),
      };
}
