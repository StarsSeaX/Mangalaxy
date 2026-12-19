import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../data/file_picker.dart';
import '../data/source_bundle.dart';
import '../data/source_config.dart';
import '../data/source_import.dart';
import '../data/source_registry.dart';
import 'source_editor_page.dart';

/// 添加数据源：URL / 配置文件 / 剪贴板 / 手动填写，并支持导出当前配置。
class SourceImportPage extends StatefulWidget {
  const SourceImportPage({super.key});

  @override
  State<SourceImportPage> createState() => _SourceImportPageState();
}

class _SourceImportPageState extends State<SourceImportPage> {
  final SourceRegistry _registry = SourceRegistry.instance;
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _pasteCtrl = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _pasteCtrl.dispose();
    super.dispose();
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

  String _platformError(Object e) {
    if (e is PlatformException) return e.message ?? '读取文件失败';
    if (e is MissingPluginException) return '当前平台不支持选择文件';
    return describeSourceImportError(e);
  }

  Future<void> _importFromUrl() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      _snack('请输入链接');
      return;
    }
    setState(() => _busy = true);
    SourceBundle bundle;
    try {
      final text = await fetchSourceConfig(url);
      bundle = SourceBundleParser.parse(text);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('导入失败：${describeSourceImportError(e)}');
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _previewAndImport(bundle, originUrl: url, sourceLabel: url);
  }

  Future<void> _importFromPaste() async {
    final text = _pasteCtrl.text.trim();
    if (text.isEmpty) {
      _snack('请粘贴配置内容');
      return;
    }
    SourceBundle bundle;
    try {
      bundle = SourceBundleParser.parse(text);
    } catch (e) {
      _snack('解析失败：${describeSourceImportError(e)}');
      return;
    }
    await _previewAndImport(bundle);
  }

  Future<void> _pickFile() async {
    if (_busy) return;
    setState(() => _busy = true);
    PickedTextFile? file;
    try {
      file = await pickConfigFile();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('选择文件失败：${_platformError(e)}');
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (file == null) return;
    SourceBundle bundle;
    try {
      bundle = SourceBundleParser.parse(file.content);
    } catch (e) {
      _snack('解析失败：${describeSourceImportError(e)}');
      return;
    }
    await _previewAndImport(bundle, sourceLabel: file.name);
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (!mounted) return;
    if (text.trim().isEmpty) {
      _snack('剪贴板里没有文本');
      return;
    }
    _pasteCtrl.text = text;
    setState(() {});
  }

  Future<void> _exportAll() async {
    final configs = _registry.entries.map((e) => e.config).toList();
    final json = encodeSourceConfig(configs, version: appVersion);
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    _snack('已复制配置到剪贴板（${configs.length} 个源）');
  }

  Future<void> _previewAndImport(
    SourceBundle bundle, {
    String originUrl = '',
    String sourceLabel = '',
  }) async {
    final plan = planSourceImport(bundle, _registry);
    if (plan.isEmpty) {
      _snack('配置里没有可导入的源');
      return;
    }
    final selected = [for (final p in plan) p.importable];
    final picked = await showModalBottomSheet<List<SourceConfig>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final scheme = Theme.of(ctx).colorScheme;
          final count = [
            for (var i = 0; i < plan.length; i++)
              if (selected[i] && plan[i].importable) i,
          ].length;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.78,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                bundle.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ),
                            if (bundle.version.isNotEmpty)
                              Text(
                                bundle.version,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                        if (sourceLabel.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              sourceLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      itemCount: plan.length,
                      itemBuilder: (ctx, i) =>
                          _previewTile(plan[i], i, selected, setSheet),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: count == 0
                            ? null
                            : () {
                                final configs = [
                                  for (var i = 0; i < plan.length; i++)
                                    if (selected[i] && plan[i].importable)
                                      plan[i].config!,
                                ];
                                Navigator.of(ctx).pop(configs);
                              },
                        child: Text('导入 $count 个源'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    final res = _registry.importMany(picked, originUrl: originUrl);
    if (!mounted) return;
    _snack('导入完成：新增 ${res.added} 个，更新 ${res.updated} 个');
    Navigator.of(context).pop(true);
  }

  Widget _previewTile(
    ImportPlanItem item,
    int index,
    List<bool> selected,
    StateSetter setSheet,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final cfg = item.config;
    final importable = item.importable;
    final subtitle = importable
        ? '${cfg!.engine.label} · ${cfg.hosts.length} 个节点'
        : item.detail;
    final actionColor = switch (item.action) {
      ImportAction.add => Colors.green.shade600,
      ImportAction.update => scheme.primary,
      ImportAction.invalid => scheme.error,
    };
    return CheckboxListTile(
      value: importable && selected[index],
      onChanged: importable
          ? (v) => setSheet(() => selected[index] = v ?? false)
          : null,
      controlAffinity: ListTileControlAffinity.leading,
      dense: true,
      title: Text(
        item.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: importable ? scheme.onSurface : scheme.onSurfaceVariant,
        ),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11.5,
          color: importable ? scheme.onSurfaceVariant : scheme.error,
        ),
      ),
      secondary: Text(
        switch (item.action) {
          ImportAction.add => '新增',
          ImportAction.update => '更新',
          ImportAction.invalid => '跳过',
        },
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: actionColor,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sectionStyle = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w700,
      color: scheme.onSurface,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('添加数据源')),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Text('从链接导入', style: sectionStyle),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('import-url'),
                  controller: _urlCtrl,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _importFromUrl(),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.link),
                    hintText: 'https://example.com/sources.json',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _importFromUrl,
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('下载并导入'),
                  ),
                ),
                const SizedBox(height: 24),
                Text('粘贴配置', style: sectionStyle),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('import-text'),
                  controller: _pasteCtrl,
                  minLines: 4,
                  maxLines: 8,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    height: 1.4,
                  ),
                  decoration: const InputDecoration(
                    hintText: '粘贴 JSON 源配置',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _pickFile,
                        icon: const Icon(Icons.folder_open_outlined, size: 18),
                        label: const Text('选择文件'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _pasteFromClipboard,
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        label: const Text('粘贴剪贴板'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: _busy ? null : _importFromPaste,
                    icon: const Icon(Icons.playlist_add_check_rounded),
                    label: const Text('解析并导入'),
                  ),
                ),
                const SizedBox(height: 24),
                Card(
                  elevation: 0,
                  color: scheme.surfaceContainerHigh,
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      ListTile(
                        leading: Icon(
                          Icons.edit_outlined,
                          color: scheme.onSurfaceVariant,
                        ),
                        title: const Text('手动填写'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const SourceEditorPage(),
                          ),
                        ),
                      ),
                      Divider(
                        height: 1,
                        color: scheme.outlineVariant.withValues(alpha: 0.5),
                      ),
                      ListTile(
                        leading: Icon(
                          Icons.ios_share_outlined,
                          color: scheme.onSurfaceVariant,
                        ),
                        title: const Text('导出当前配置'),
                        subtitle: Text(
                          '${_registry.entries.length} 个源 · 复制为 JSON',
                        ),
                        onTap: _exportAll,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
