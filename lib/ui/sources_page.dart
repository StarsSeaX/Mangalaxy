import 'package:material_ui/material_ui.dart';

import '../data/comic_source.dart';
import '../data/source_bundle.dart';
import '../data/source_config.dart';
import '../data/source_import.dart';
import '../data/source_registry.dart';
import 'source_editor_page.dart';
import 'source_import_page.dart';

/// 数据源管理页：看当前源、测试连通性、切换、启停、编辑、删除、恢复默认、自建源。
class SourcesPage extends StatefulWidget {
  const SourcesPage({super.key});

  @override
  State<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends State<SourcesPage> {
  final _registry = SourceRegistry.instance;

  /// 本次页面内点「测试」得到的最新结论（按源 id 记）。
  final Map<String, ProbeResult> _lastTests = {};
  String? _testingId;
  String? _refreshingId;

  Future<void> _test(SourceEntry e) async {
    if (_testingId != null) return;
    setState(() => _testingId = e.config.id);
    final r = await _registry.probe(e.config.id);
    if (!mounted) return;
    setState(() {
      _testingId = null;
      _lastTests[e.config.id] = r;
    });
  }

  /// 订阅源：按记录的来源 URL 重新拉取配置，只更新当前这一项。
  Future<void> _refreshSource(SourceEntry e) async {
    if (_refreshingId != null) return;
    final url = e.config.sourceUrl;
    if (url.isEmpty) return;
    setState(() => _refreshingId = e.config.id);
    String msg;
    try {
      final text = await fetchSourceConfig(url);
      final bundle = SourceBundleParser.parse(text);
      SourceConfig? match;
      String? invalidReason;
      for (final item in bundle.items) {
        if (item.config?.id == e.config.id) {
          match = item.config;
          break;
        }
        if (!item.isValid &&
            (item.title == e.config.name || item.title == e.config.id)) {
          invalidReason = item.error;
        }
      }
      if (match == null) {
        msg = invalidReason != null
            ? '更新失败：$invalidReason'
            : '来源配置里没有「${e.config.name}」';
      } else {
        final res = _registry.importMany([match], originUrl: url);
        msg = res.total > 0 ? '已更新「${match.name}」' : '更新失败：类型不匹配或配置无效';
      }
    } catch (err) {
      msg = '更新失败：${describeSourceImportError(err)}';
    }
    if (!mounted) return;
    setState(() => _refreshingId = null);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(milliseconds: 1500),
        ),
      );
  }

  Future<void> _openImport() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const SourceImportPage()));
  }

  Future<void> _edit([SourceConfig? existing]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SourceEditorPage(existing: existing)),
    );
  }

  Future<void> _confirmRemove(SourceEntry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除数据源'),
        content: Text('确定删除「${e.config.name}」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final removed = _registry.remove(e.config.id);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(removed ? '已删除「${e.config.name}」' : '内置源不可删除'),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  }

  void _resetBuiltIn(SourceEntry e) {
    final ok = _registry.resetBuiltIn(e.config.id);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? '已恢复默认' : '恢复失败'),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  }

  String _hostsLine(List<String> hosts) {
    if (hosts.isEmpty) return '（没有节点）';
    String hostName(String h) {
      final p = Uri.tryParse(h);
      return (p != null && p.host.isNotEmpty) ? p.host : h;
    }

    if (hosts.length == 1) return hostName(hosts.first);
    return '${hostName(hosts.first)} 等 ${hosts.length} 个节点';
  }

  String _ago(int ms) {
    final d = DateTime.now().millisecondsSinceEpoch - ms;
    if (d < 0) return '刚刚';
    if (d < 60 * 1000) return '${d ~/ 1000} 秒前';
    if (d < 3600 * 1000) return '${d ~/ 60000} 分钟前';
    if (d < 24 * 3600 * 1000) return '${d ~/ 3600000} 小时前';
    return '${d ~/ 86400000} 天前';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('数据源')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _testingId == null && _refreshingId == null
            ? _openImport
            : null,
        icon: const Icon(Icons.add),
        label: const Text('添加数据源'),
      ),
      body: AnimatedBuilder(
        animation: _registry,
        builder: (context, _) {
          final active = _registry.activeEntry;
          final list = _registry.entries;
          final builtIns = list.where((e) => e.config.builtIn).toList();
          final customs = list.where((e) => !e.config.builtIn).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              if (active != null) _activeCard(context, active),
              const SizedBox(height: 18),
              Text(
                '内置源',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              ...builtIns.map((e) => _sourceTile(context, e)),
              if (customs.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(
                  '自建源',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                ...customs.map((e) => _sourceTile(context, e)),
              ],
              const SizedBox(height: 24),
            ],
          );
        },
      ),
    );
  }

  Widget _activeCard(BuildContext context, SourceEntry active) {
    final scheme = Theme.of(context).colorScheme;
    final testing = _testingId == active.config.id;
    final test = _lastTests[active.config.id];
    final cached = _registry.cachedProbe(active.config.id);
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.hub_outlined, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '当前数据源 · ${active.config.name}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '引擎：${SourceEngine.of(active.config.engine.key).label}',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 2),
            Text(
              '节点：${_hostsLine(active.config.hosts)}',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
            if (active.config.note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                active.config.note,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                FilledButton.tonalIcon(
                  onPressed: _testingId != null ? null : () => _test(active),
                  icon: testing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.wifi_tethering),
                  label: Text(testing ? '测试中…' : '测试当前源'),
                ),
                const SizedBox(width: 10),
                if (test != null)
                  Expanded(
                    child: Text(
                      '${test.ok ? '可用' : '不可用'} · ${test.elapsedMs} ms · ${test.message}',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: test.ok ? Colors.green.shade600 : scheme.error,
                      ),
                    ),
                  )
                else if (cached != null)
                  Expanded(
                    child: Text(
                      '上次探活（${_ago(cached.checkedAt)}）：${cached.ok ? '可用' : '不可用'} · ${cached.latencyMs} ms · ${cached.message}',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: cached.ok
                            ? Colors.green.shade600
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
            if (test != null && test.endpoint.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '命中节点：${test.endpoint}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sourceTile(BuildContext context, SourceEntry e) {
    final scheme = Theme.of(context).colorScheme;
    final cfg = e.config;
    final isActive = _registry.activeId == cfg.id;
    final testing = _testingId == cfg.id;
    final test = _lastTests[cfg.id];
    final cached = _registry.cachedProbe(cfg.id);
    final engine = SourceEngine.of(cfg.engine.key);
    final customized = cfg.builtIn && _registry.isCustomized(cfg.id);

    String? statusText;
    Color? statusColor;
    if (test != null) {
      statusText =
          '${test.ok ? '可用' : '不可用'} · ${test.elapsedMs} ms · ${test.message}';
      statusColor = test.ok ? Colors.green.shade600 : scheme.error;
    } else if (cached != null) {
      statusText =
          '${_ago(cached.checkedAt)}探活：${cached.ok ? '可用' : '不可用'} · ${cached.latencyMs} ms · ${cached.message}';
      statusColor = cached.ok ? Colors.green.shade600 : scheme.onSurfaceVariant;
    }

    return Card(
      elevation: 0,
      color: isActive
          ? scheme.surfaceContainerHighest
          : scheme.surfaceContainerHigh,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        cfg.name,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: cfg.enabled
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                      if (isActive)
                        _badge('当前', scheme.primary, scheme.onPrimary),
                      if (customized)
                        _badge('已自定义', scheme.secondary, scheme.onSecondary),
                      if (cfg.sourceUrl.isNotEmpty)
                        _badge(
                          '订阅',
                          scheme.tertiaryContainer,
                          scheme.onTertiaryContainer,
                        ),
                      if (!cfg.enabled)
                        _badge('已停用', scheme.outline, scheme.onSurfaceVariant),
                    ],
                  ),
                ),
                Switch(
                  value: cfg.enabled,
                  onChanged: (v) {
                    if (!v && isActive) {
                      // 允许禁用当前源：注册表会自动把当前切到下一个启用源
                      _registry.setEnabled(cfg.id, false);
                    } else {
                      _registry.setEnabled(cfg.id, v);
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '${engine.label} · ${_hostsLine(cfg.hosts)}',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            if (cfg.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  cfg.note,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (statusText != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  statusText,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: statusColor,
                  ),
                ),
              ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 0,
              children: [
                if (cfg.sourceUrl.isNotEmpty)
                  TextButton(
                    onPressed: _testingId != null || _refreshingId != null
                        ? null
                        : () => _refreshSource(e),
                    child: Text(_refreshingId == cfg.id ? '更新中…' : '更新'),
                  ),
                if (!isActive)
                  TextButton(
                    onPressed: cfg.enabled && _testingId == null
                        ? () {
                            final ok = _registry.setActive(cfg.id, user: true);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  ok ? '已切换到「${cfg.name}」' : '切换失败（源已停用？）',
                                ),
                                duration: const Duration(milliseconds: 1500),
                              ),
                            );
                          }
                        : null,
                    child: const Text('设为当前'),
                  ),
                TextButton(
                  onPressed: _testingId != null ? null : () => _test(e),
                  child: Text(testing ? '测试中…' : '测试'),
                ),
                TextButton(
                  onPressed: _testingId != null ? null : () => _edit(cfg),
                  child: const Text('编辑'),
                ),
                if (customized)
                  TextButton(
                    onPressed: _testingId != null
                        ? null
                        : () => _resetBuiltIn(e),
                    child: const Text('恢复默认'),
                  ),
                if (!cfg.builtIn)
                  TextButton(
                    onPressed: _testingId != null
                        ? null
                        : () => _confirmRemove(e),
                    child: Text('删除', style: TextStyle(color: scheme.error)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _badge(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}
