import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/data/update_checker.dart';
import 'package:mangaku/ui/theme.dart';
import 'package:mangaku/ui/update_prompt.dart';

ReleaseInfo _release(
  String version, {
  String notes = '',
  String pageUrl = '',
  String downloadUrl = '',
}) => ReleaseInfo(
  version: version,
  title: 'Mangalaxy $version',
  notes: notes,
  pageUrl: pageUrl.isEmpty
      ? 'https://github.com/StarsSeaX/Mangalaxy/releases/tag/v$version'
      : pageUrl,
  downloadUrl: downloadUrl,
);

/// 模拟启动入口：点击按钮触发一次启动检查。
class _StartupHost extends StatelessWidget {
  final LocalStore store;
  final Future<ReleaseInfo?> Function() check;

  const _StartupHost({required this.store, required this.check});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: buildMangaKuTheme(dark: true),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              key: const ValueKey('start-check'),
              onPressed: () => checkUpdateOnStartup(
                context: context,
                store: store,
                check: check,
              ),
              child: const Text('启动'),
            ),
          ),
        ),
      ),
    );
  }
}

void main() {
  test('LocalStore 持久化跳过提醒的版本', () {
    final kv = MemoryKeyValueStore();
    final store = LocalStore(kv);
    expect(store.updateSkipVersion, isEmpty);
    store.updateSkipVersion = '1.1.0';
    expect(store.updateSkipVersion, '1.1.0');
    expect(LocalStore(kv).updateSkipVersion, '1.1.0');
  });

  testWidgets('启动发现新版本时居中弹窗，展示更新说明与按钮', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    await tester.pumpWidget(
      _StartupHost(
        store: store,
        check: () async => _release(
          '1.1.0',
          notes: '修复若干问题\n优化阅读体验',
          downloadUrl: 'https://example.com/Mangalaxy-1.1.0.apk',
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('start-check')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('update-dialog')), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('发现新版本 1.1.0'), findsOneWidget);
    expect(find.textContaining('修复若干问题'), findsOneWidget);
    expect(find.textContaining('优化阅读体验'), findsOneWidget);
    expect(find.byKey(const ValueKey('update-mute')), findsOneWidget);
    expect(find.text('不再提醒此版本'), findsOneWidget);
    expect(find.byKey(const ValueKey('update-cancel')), findsOneWidget);
    expect(find.byKey(const ValueKey('update-confirm')), findsOneWidget);
    expect(find.text('更新'), findsOneWidget);

    // 未勾选不再提醒：取消后不记录跳过版本
    await tester.tap(find.byKey(const ValueKey('update-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('update-dialog')), findsNothing);
    expect(store.updateSkipVersion, isEmpty);
  });

  testWidgets('勾选不再提醒后，该版本不再弹出；有新版本仍会弹出', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    var latest = _release('1.1.0', notes: '1.1.0 更新说明');
    await tester.pumpWidget(
      _StartupHost(store: store, check: () async => latest),
    );

    // 第一次启动：弹窗并勾选「不再提醒此版本」后取消
    await tester.tap(find.byKey(const ValueKey('start-check')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('update-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('update-mute')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('update-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('update-dialog')), findsNothing);
    expect(store.updateSkipVersion, '1.1.0');

    // 再次启动同一版本：不再弹出
    await tester.tap(find.byKey(const ValueKey('start-check')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('update-dialog')), findsNothing);

    // 发布 1.2.0 后启动：仍然弹出，并显示最新说明
    latest = _release('1.2.0', notes: '1.2.0 最新更新内容');
    await tester.tap(find.byKey(const ValueKey('start-check')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('update-dialog')), findsOneWidget);
    expect(find.text('发现新版本 1.2.0'), findsOneWidget);
    expect(find.textContaining('1.2.0 最新更新内容'), findsOneWidget);
  });

  testWidgets('无安装包资产时点击更新按钮改为打开发布页', (tester) async {
    const channel = MethodChannel('com.mangaku.reader/app');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    final store = LocalStore(MemoryKeyValueStore());
    final info = _release('1.3.0', notes: '说明文字');
    await tester.pumpWidget(
      _StartupHost(store: store, check: () async => info),
    );
    await tester.tap(find.byKey(const ValueKey('start-check')));
    await tester.pumpAndSettle();
    expect(find.text('前往下载'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('update-confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('update-dialog')), findsNothing);
    expect(calls.single.method, 'openUrl');
    expect(calls.single.arguments, info.pageUrl);
  });

  testWidgets('启动检查失败或没有新版本时不弹窗', (tester) async {
    final store = LocalStore(MemoryKeyValueStore());
    var fail = true;
    await tester.pumpWidget(
      _StartupHost(
        store: store,
        check: () async {
          if (fail) throw const UpdateException('网络异常');
          return null;
        },
      ),
    );
    await tester.tap(find.byKey(const ValueKey('start-check')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('update-dialog')), findsNothing);

    fail = false;
    await tester.tap(find.byKey(const ValueKey('start-check')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('update-dialog')), findsNothing);
  });
}
