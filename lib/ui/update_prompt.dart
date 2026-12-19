import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../app_info.dart';
import '../data/local_store.dart';
import '../data/platform_bridge.dart';
import '../data/update_checker.dart';

/// 居中显示的更新弹窗：更新说明 + 「不再提醒此版本」+ 取消 / 更新。
/// 返回 true 表示用户选择更新。
Future<bool> showUpdateDialog(
  BuildContext context,
  ReleaseInfo info, {
  required LocalStore store,
}) async {
  var mute = false;
  final chosen = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        key: const ValueKey('update-dialog'),
        title: Text('发现新版本 ${info.version}'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('当前版本 $appVersion，最新版本 ${info.version}'),
                if (info.notes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: SingleChildScrollView(
                      key: const ValueKey('update-notes'),
                      child: Text(
                        info.notes,
                        style: const TextStyle(fontSize: 13, height: 1.5),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                CheckboxListTile(
                  key: const ValueKey('update-mute'),
                  value: mute,
                  onChanged: (v) => setLocal(() => mute = v ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  title: const Text(
                    '不再提醒此版本',
                    style: TextStyle(fontSize: 13.5),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('update-cancel'),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('update-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(info.hasApk ? '更新' : '前往下载'),
          ),
        ],
      ),
    ),
  );
  if (mute) store.updateSkipVersion = info.version;
  return chosen ?? false;
}

/// 下载并安装更新；没有 APK 资产时改为打开发布页。
Future<void> runUpdateInstall(BuildContext context, ReleaseInfo info) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (!info.hasApk) {
    final ok = await PlatformBridge.openUrl(info.pageUrl);
    if (!ok) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text('无法打开浏览器，请手动访问 ${info.pageUrl}'),
          duration: const Duration(milliseconds: 1500),
        ),
      );
    }
    return;
  }
  final nav = Navigator.of(context, rootNavigator: true);
  final progress = ValueNotifier<double>(0);
  var dialogOpen = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('正在下载更新'),
        content: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (_, value, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(value: value <= 0 ? null : value),
              const SizedBox(height: 12),
              Text(
                value <= 0
                    ? '正在连接下载服务器…'
                    : '已下载 ${(value * 100).clamp(0, 100).toStringAsFixed(0)}%',
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  void closeDialog() {
    if (!dialogOpen) return;
    nav.pop();
    dialogOpen = false;
  }

  try {
    final file = await UpdateChecker.downloadApk(
      info,
      onProgress: (p) => progress.value = p,
    );
    closeDialog();
    await PlatformBridge.installApk(file.path);
    messenger?.showSnackBar(
      const SnackBar(
        content: Text('安装包已下载，请在系统安装界面完成更新'),
        duration: Duration(milliseconds: 1500),
      ),
    );
  } on UpdateException catch (e) {
    closeDialog();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(e.message),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  } on PlatformException catch (e) {
    closeDialog();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(e.message ?? '无法启动安装程序'),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  } catch (_) {
    closeDialog();
    messenger?.showSnackBar(
      const SnackBar(
        content: Text('更新失败，请稍后重试'),
        duration: Duration(milliseconds: 1500),
      ),
    );
  } finally {
    progress.dispose();
  }
}

/// 弹出更新提示，并在用户选择更新后下载安装。
Future<void> showUpdatePrompt(
  BuildContext context,
  ReleaseInfo info, {
  required LocalStore store,
}) async {
  final go = await showUpdateDialog(context, info, store: store);
  if (!go || !context.mounted) return;
  await runUpdateInstall(context, info);
}

/// 启动时检查更新：有新版且用户没有对当前版本勾选「不再提醒」时，才弹出提示。
/// 检查失败静默忽略，不打扰正常使用。
Future<void> checkUpdateOnStartup({
  required BuildContext context,
  required LocalStore store,
  Future<ReleaseInfo?> Function()? check,
}) async {
  ReleaseInfo? info;
  try {
    info = await (check ?? UpdateChecker.check)();
  } catch (_) {
    return;
  }
  if (info == null || !context.mounted) return;
  if (store.updateSkipVersion == info.version) return;
  await showUpdatePrompt(context, info, store: store);
}
