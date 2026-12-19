import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/comic_source.dart';
import '../data/http.dart';
import '../data/source_config.dart';
import '../data/source_registry.dart';

/// 新建 / 编辑数据源：选引擎、填节点，先测试再保存。
class SourceEditorPage extends StatefulWidget {
  /// null = 新建；非 null = 编辑该配置。
  final SourceConfig? existing;

  const SourceEditorPage({super.key, this.existing});

  @override
  State<SourceEditorPage> createState() => _SourceEditorPageState();
}

class _SourceEditorPageState extends State<SourceEditorPage> {
  final _registry = SourceRegistry.instance;
  late final TextEditingController _name;
  late final TextEditingController _hosts;
  late final TextEditingController _homepage;
  late final TextEditingController _referer;
  late final TextEditingController _coverBase;
  late final TextEditingController _note;
  late SourceEngine _engine;

  bool _testing = false;
  bool _saving = false;
  ProbeResult? _testResult;

  bool get _isEdit => widget.existing != null;
  bool get _engineLocked => widget.existing?.builtIn == true;

  /// 添加数据源时只区分「站点地址」与「接口地址」两种填法。
  /// 接口地址按域名自动识别引擎（含 mangadex 视为 MangaDex，否则为拷贝 v3 接口）。
  bool get _isSite => _engine == SourceEngine.copymangaWeb;

  SourceEngine _resolvedEngine(List<String> hosts) {
    if (_engine == SourceEngine.copymangaWeb) return SourceEngine.copymangaWeb;
    final first = hosts.isEmpty ? '' : hosts.first.toLowerCase();
    if (first.contains('mangadex')) return SourceEngine.mangadex;
    return SourceEngine.copymanga;
  }

  String get _addressHelp => _isSite
      ? '填漫画站点地址（站点域名），例如 https://www.copy5000.com'
      : '填漫画接口地址（API 域名），例如 https://api.copy-manga.com'
            '（MangaDex 填 https://api.mangadex.org）';

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _engine = e?.engine ?? SourceEngine.copymanga;
    _name = TextEditingController(text: e?.name ?? '');
    _hosts = TextEditingController(text: e?.hosts.join('\n') ?? '');
    _homepage = TextEditingController(text: e?.homepage ?? '');
    _referer = TextEditingController(text: e?.referer ?? '');
    _coverBase = TextEditingController(text: e?.coverBase ?? '');
    _note = TextEditingController(text: e?.note ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _hosts.dispose();
    _homepage.dispose();
    _referer.dispose();
    _coverBase.dispose();
    _note.dispose();
    super.dispose();
  }

  /// 用当前表单拼出一份草稿（不校验保存规则，只供测试与保存）。
  SourceConfig _draft() {
    final hosts = SourceConfig.parseHosts(_hosts.text);
    final engine = _resolvedEngine(hosts);
    final name = _name.text.trim();
    return SourceConfig(
      id: widget.existing?.id ?? 'draft',
      name: name.isEmpty
          ? (_isEdit ? widget.existing!.name : engine.label)
          : name,
      engine: engine,
      hosts: hosts,
      homepage: _homepage.text.trim(),
      referer: _referer.text.trim(),
      coverBase: _coverBase.text.trim(),
      note: _note.text.trim(),
      sourceUrl: widget.existing?.sourceUrl ?? '',
      builtIn: widget.existing?.builtIn ?? false,
      enabled: widget.existing?.enabled ?? true,
    );
  }

  Future<void> _test() async {
    if (_testing) return;
    final draft = _draft();
    if (draft.hosts.isEmpty) {
      _snack('请至少填写一个节点地址');
      return;
    }
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final budget = SourceRegistry.probeTimeoutMs(_engine);
    final sw = Stopwatch()..start();
    ProbeResult r;
    try {
      final source = SourceFactory.build(draft);
      r = await source.probe().timeout(Duration(milliseconds: budget));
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
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = r;
    });
  }

  Future<void> _save() async {
    if (_saving || _testing) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      _snack('名称不能为空');
      return;
    }
    final hosts = SourceConfig.parseHosts(_hosts.text);
    if (hosts.isEmpty) {
      _snack('请至少填写一个节点地址');
      return;
    }
    final engine = _resolvedEngine(hosts);
    if (engine == SourceEngine.copymanga && hosts.first.startsWith('http://')) {
      _snack('请使用 https 地址');
      return;
    }
    final existing = widget.existing;
    final cfg = SourceConfig(
      id: existing?.id ?? '',
      name: name,
      engine: engine,
      hosts: hosts,
      homepage: _homepage.text.trim(),
      referer: _referer.text.trim(),
      coverBase: _coverBase.text.trim(),
      note: _note.text.trim(),
      sourceUrl: existing?.sourceUrl ?? '',
      builtIn: existing?.builtIn ?? false,
      enabled: existing?.enabled ?? true,
    );
    setState(() => _saving = true);
    try {
      if (existing != null) {
        _registry.update(cfg);
        if (!mounted) return;
        _snack('已保存「$name」');
      } else {
        final entry = _registry.add(cfg);
        _registry.setActive(entry.config.id, user: true);
        if (!mounted) return;
        _snack('已添加「${entry.config.name}」');
      }
      Navigator.of(context).pop(true);
    } on ArgumentError catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack('${e.message}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack('保存失败：$e');
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(milliseconds: 1500),
        ),
      );
  }

  Widget _typeChip({required SourceEngine eng, required String label}) {
    final selected = eng == SourceEngine.copymangaWeb ? _isSite : !_isSite;
    return ChoiceChip(
      key: ValueKey('source-engine-${eng.key}'),
      label: Text(label),
      selected: selected,
      onSelected: _engineLocked || _testing
          ? null
          : (v) {
              if (!v) return;
              setState(() {
                if (eng == SourceEngine.copymangaWeb) {
                  _engine = SourceEngine.copymangaWeb;
                } else if (_engine == SourceEngine.copymangaWeb) {
                  _engine = SourceEngine.copymanga;
                }
                _testResult = null;
              });
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final result = _testResult;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? '编辑数据源' : '添加数据源'),
        actions: [
          TextButton(
            onPressed: _saving || _testing ? null : _save,
            child: Text(_saving ? '保存中…' : '保存'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          TextField(
            controller: _name,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '名称',
              hintText: '例如：我的数据源',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '类型（选择站点地址或接口地址）',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _typeChip(eng: SourceEngine.copymangaWeb, label: '站点地址'),
              _typeChip(eng: SourceEngine.copymanga, label: '接口地址'),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _addressHelp,
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('source-hosts-field'),
            controller: _hosts,
            minLines: 3,
            maxLines: 8,
            keyboardType: TextInputType.multiline,
            decoration: InputDecoration(
              labelText: _isSite ? '站点地址' : '接口地址',
              hintText:
                  '${_isSite ? 'https://www.copy5000.com' : (_engine == SourceEngine.mangadex ? 'https://api.mangadex.org' : 'https://api.copy-manga.com')}\n每行一个，按顺序尝试',
              alignLabelWithHint: true,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _homepage,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: '主页（可选）',
              hintText: _engine == SourceEngine.mangadex
                  ? 'https://mangadex.org'
                  : (_engine == SourceEngine.copymangaWeb
                        ? 'https://www.copy5000.com'
                        : 'https://www.copy20.com'),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _referer,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Referer（可选）',
              hintText: 'https://www.copy20.com/',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _coverBase,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: '封面地址（可选）',
              hintText: 'https://uploads.mangadex.org',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: '备注（可选）',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _testing || _saving ? null : _test,
                  icon: _testing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.wifi_tethering),
                  label: Text(_testing ? '测试中…' : '测试'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _testing || _saving ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? '保存中…' : '保存'),
                ),
              ),
            ],
          ),
          if (result != null) ...[
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              color: result.ok
                  ? Colors.green.withValues(alpha: 0.12)
                  : scheme.errorContainer.withValues(alpha: 0.4),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${result.ok ? '可用' : '不可用'} · ${result.elapsedMs} ms',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: result.ok ? Colors.green.shade600 : scheme.error,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      result.message,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        color: scheme.onSurface,
                      ),
                    ),
                    if (result.endpoint.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '命中节点：${result.endpoint}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
