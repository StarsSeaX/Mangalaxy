import 'dart:convert';

import 'source_config.dart';

/// 导入配置解析失败：message 直接显示给用户。
class SourceBundleException implements Exception {
  final String message;

  const SourceBundleException(this.message);

  @override
  String toString() => message;
}

/// 配置包里的一个条目：要么解析成功（[config]），要么带着一句错误原因。
class SourceBundleItem {
  final SourceConfig? config;
  final String? error;
  final String title;

  const SourceBundleItem._(this.config, this.error, this.title);

  factory SourceBundleItem.valid(SourceConfig config) =>
      SourceBundleItem._(config, null, config.name);

  factory SourceBundleItem.invalid(String title, String error) =>
      SourceBundleItem._(null, error, title);

  bool get isValid => config != null;
}

/// 一份可导入的源配置包：单个源、数组或多源合集。
class SourceBundle {
  final String name;
  final String version;
  final List<SourceBundleItem> items;

  const SourceBundle({required this.name, required this.version, required this.items});

  int get validCount => items.where((e) => e.isValid).length;
}

/// 导入结果计数。
class ImportApplyResult {
  final int added;
  final int updated;

  const ImportApplyResult({required this.added, required this.updated});

  int get total => added + updated;
}

/// 解析 JSON 源配置，支持三种形态：
/// - 合集：`{ "schema": 1, "name": "...", "version": "...", "sources": [...] }`
/// - 数组：`[ {...}, {...} ]`
/// - 单个源：`{ "id": "...", "name": "...", "engine": "...", "hosts": [...] }`
class SourceBundleParser {
  static SourceBundle parse(String raw) {
    var text = raw;
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    text = text.trim();
    if (text.isEmpty) throw const SourceBundleException('配置内容为空');
    if (_looksLikeJs(text)) {
      throw const SourceBundleException('这是 JS 脚本源，当前版本仅支持 JSON 源配置');
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (e) {
      throw SourceBundleException('不是有效的 JSON：${e.message}');
    }
    if (decoded is List) {
      return SourceBundle(name: '源配置', version: '', items: _parseItems(decoded));
    }
    if (decoded is Map) {
      final root = Map<String, dynamic>.from(decoded);
      if (root.containsKey('sources')) {
        final rawSources = root['sources'];
        if (rawSources is! List) throw const SourceBundleException('sources 必须是数组');
        final schema = root['schema'];
        if (schema != null) {
          final n = schema is num ? schema.toInt() : int.tryParse('$schema');
          if (n == null || n > 1) {
            throw SourceBundleException('不支持的配置版本：$schema');
          }
        }
        final name = _str(root['name']);
        final version = _str(root['version']).isNotEmpty ? _str(root['version']) : _str(root['updatedAt']);
        return SourceBundle(
          name: name.isEmpty ? '源配置' : name,
          version: version,
          items: _parseItems(rawSources),
        );
      }
      if (root.containsKey('engine') || root.containsKey('type') || root.containsKey('hosts')) {
        return SourceBundle(
          name: '源配置',
          version: '',
          items: [_parseItem(root, 0, <String>{})],
        );
      }
    }
    throw const SourceBundleException('无法识别的配置格式');
  }

  static bool _looksLikeJs(String text) {
    final lower = text.toLowerCase();
    return text.startsWith('//') ||
        text.startsWith('/*') ||
        text.startsWith('class ') ||
        text.startsWith('const ') ||
        text.startsWith('import ') ||
        lower.contains('extends comicsource');
  }

  static List<SourceBundleItem> _parseItems(List rawList) {
    final seen = <String>{};
    final out = <SourceBundleItem>[];
    for (var i = 0; i < rawList.length; i++) {
      out.add(_parseItem(rawList[i], i, seen));
    }
    return out;
  }

  static SourceBundleItem _parseItem(dynamic raw, int index, Set<String> seen) {
    if (raw is! Map) {
      return SourceBundleItem.invalid('第 ${index + 1} 项', '条目不是对象');
    }
    final m = Map<String, dynamic>.from(raw);
    final name = _str(m['name']);
    final id = _str(m['id']).isNotEmpty ? _str(m['id']) : _str(m['key']);
    final title = name.isNotEmpty ? name : (id.isNotEmpty ? id : '第 ${index + 1} 项');
    if (id.isEmpty) return SourceBundleItem.invalid(title, '缺少 id');
    if (name.isEmpty) return SourceBundleItem.invalid(title, '缺少名称');
    final rawEngine = _str(m['engine']).isNotEmpty ? _str(m['engine']) : _str(m['type']);
    if (rawEngine.isEmpty) return SourceBundleItem.invalid(title, '缺少 engine');
    final engine = _parseEngine(rawEngine);
    if (engine == null) return SourceBundleItem.invalid(title, '未知类型：$rawEngine');

    final rawHosts = m['hosts'];
    String hostText = '';
    if (rawHosts is String) {
      hostText = rawHosts;
    } else if (rawHosts is List) {
      hostText = rawHosts.map((e) => '$e').join('\n');
    }
    final hosts = SourceConfig.parseHosts(hostText);
    if (hosts.isEmpty) return SourceBundleItem.invalid(title, '没有有效的节点地址');
    if (engine == SourceEngine.copymanga && hosts.first.startsWith('http://')) {
      return SourceBundleItem.invalid(title, '拷贝漫画接口请使用 https 地址');
    }
    if (!seen.add(id)) return SourceBundleItem.invalid(title, 'id 重复：$id');

    return SourceBundleItem.valid(SourceConfig(
      id: id,
      name: name,
      engine: engine,
      hosts: hosts,
      homepage: _str(m['homepage']),
      referer: _str(m['referer']),
      coverBase: _str(m['coverBase']),
      note: _str(m['note']),
      enabled: m['enabled'] != false,
    ));
  }

  static SourceEngine? _parseEngine(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'copymanga':
      case 'v3':
      case 'copy_v3':
      case 'copymanga_v3':
        return SourceEngine.copymanga;
      case 'copymanga_web':
      case 'copymanga-web':
      case 'copymangaweb':
      case 'web':
      case 'copy_web':
      case 'web_v2':
        return SourceEngine.copymangaWeb;
      case 'mangadex':
      case 'md':
        return SourceEngine.mangadex;
      default:
        return null;
    }
  }

  static String _str(dynamic v) => v == null ? '' : '$v'.trim();
}

/// 把当前源导出成可分享、可再次导入的 JSON 配置（不含订阅地址与内置标记）。
String encodeSourceConfig(Iterable<SourceConfig> configs, {String version = ''}) {
  final sources = [
    for (final c in configs)
      {
        'id': c.id,
        'name': c.name,
        'engine': c.engine.key,
        'hosts': c.hosts,
        'homepage': c.homepage,
        'referer': c.referer,
        'coverBase': c.coverBase,
        'note': c.note,
        'enabled': c.enabled,
      },
  ];
  final root = <String, dynamic>{
    'schema': 1,
    'app': 'Mangalaxy',
    if (version.isNotEmpty) 'version': version,
    'sources': sources,
  };
  return const JsonEncoder.withIndent('  ').convert(root);
}
