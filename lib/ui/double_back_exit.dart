import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 顶层页面（底部导航标签页）的返回键拦截：第一次返回在底部弹出提示，
/// 有效时间内再次返回才退出应用；超时后提示消失，再按重新计时。
///
/// 只包在应用首页外壳上：栈顶有其它页面（搜索、详情、阅读等）时，
/// 返回键先由那些页面正常出栈，不会触发这里的逻辑。
class DoubleBackToExit extends StatefulWidget {
  final Widget child;

  /// 退出应用的方式，默认 [SystemNavigator.pop]；测试可注入。
  final VoidCallback? onExit;

  /// 两次返回之间的有效时间，也是提示的显示时长。
  final Duration window;

  const DoubleBackToExit({
    super.key,
    required this.child,
    this.onExit,
    this.window = const Duration(milliseconds: 1500),
  });

  static const String exitHint = '退出请再戳一下返回键哦~(｡･ω･｡)ﾉ♡';

  @override
  State<DoubleBackToExit> createState() => _DoubleBackToExitState();
}

class _DoubleBackToExitState extends State<DoubleBackToExit> {
  Timer? _windowTimer;

  bool get _armed => _windowTimer != null;

  void _onPop(bool didPop, Object? result) {
    if (didPop) return;
    if (_armed) {
      _windowTimer?.cancel();
      _windowTimer = null;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      (widget.onExit ?? SystemNavigator.pop)();
      return;
    }
    _windowTimer = Timer(widget.window, () => _windowTimer = null);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text(DoubleBackToExit.exitHint),
          duration: widget.window,
        ),
      );
  }

  @override
  void dispose() {
    _windowTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _onPop,
      child: widget.child,
    );
  }
}
