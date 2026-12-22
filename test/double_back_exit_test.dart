import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangaku/ui/double_back_exit.dart';
import 'package:mangaku/ui/theme.dart';

void main() {
  Future<void> pressBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
  }

  Widget wrap(DoubleBackToExit widget) =>
      MaterialApp(theme: buildMangaKuTheme(dark: true), home: widget);

  testWidgets('顶层页面：第一次返回提示，1.5 秒内再按一次退出', (tester) async {
    var exits = 0;
    await tester.pumpWidget(
      wrap(
        DoubleBackToExit(
          onExit: () => exits++,
          child: const Scaffold(body: Center(child: Text('发现页'))),
        ),
      ),
    );

    await pressBack(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(DoubleBackToExit.exitHint), findsOneWidget);
    expect(exits, 0);

    await pressBack(tester);
    await tester.pumpAndSettle();
    expect(exits, 1);
  });

  testWidgets('提示 1.5 秒后消失；超时后再按只重新提示，不退出', (tester) async {
    var exits = 0;
    await tester.pumpWidget(
      wrap(
        DoubleBackToExit(
          onExit: () => exits++,
          child: const Scaffold(body: Center(child: Text('排行页'))),
        ),
      ),
    );

    await pressBack(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(DoubleBackToExit.exitHint), findsOneWidget);

    // 超过有效时间：提示消失，状态复位
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    expect(find.text(DoubleBackToExit.exitHint), findsNothing);
    expect(exits, 0);

    // 此时按返回：重新提示，仍然只有一次，不退出
    await pressBack(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(DoubleBackToExit.exitHint), findsOneWidget);
    expect(exits, 0);

    // 再一次超时后按下，仍不退出
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    await pressBack(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(DoubleBackToExit.exitHint), findsOneWidget);
    expect(exits, 0);
  });

  testWidgets('子页面（搜索等）返回只出栈到上一级，不触发退出提示', (tester) async {
    var exits = 0;
    await tester.pumpWidget(
      wrap(
        DoubleBackToExit(
          onExit: () => exits++,
          child: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            const Scaffold(body: Center(child: Text('搜索结果'))),
                      ),
                    );
                  },
                  child: const Text('去搜索'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('去搜索'));
    await tester.pumpAndSettle();
    expect(find.text('搜索结果'), findsOneWidget);

    // 返回键先关闭搜索页，回到发现首页；不提示也不退出
    await pressBack(tester);
    await tester.pumpAndSettle();
    expect(find.text('搜索结果'), findsNothing);
    expect(find.text('去搜索'), findsOneWidget);
    expect(find.text(DoubleBackToExit.exitHint), findsNothing);
    expect(exits, 0);
  });
}
