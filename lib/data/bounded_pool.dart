/// 有界并发执行：最多同时运行 [concurrency] 个 [action]，全部完成后返回。
///
/// 用于书架后台同步等逐条请求场景：比纯串行快，同时限制并发数避免触发源站限流。
Future<void> runBoundedPool<T>(
  List<T> items,
  Future<void> Function(T item) action, {
  int concurrency = 4,
  bool Function()? shouldContinue,
}) async {
  if (items.isEmpty) return;
  final limit = concurrency < 1 ? 1 : concurrency;
  final workers = limit > items.length ? items.length : limit;
  var next = 0;

  Future<void> worker() async {
    while (true) {
      if (shouldContinue != null && !shouldContinue()) return;
      if (next >= items.length) return;
      final item = items[next++];
      await action(item);
    }
  }

  await Future.wait([for (var i = 0; i < workers; i++) worker()]);
}
