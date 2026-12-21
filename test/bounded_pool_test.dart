import 'package:flutter_test/flutter_test.dart';

import 'package:mangaku/data/bounded_pool.dart';

void main() {
  test('runBoundedPool：限制并发上限并完成全部任务', () async {
    var active = 0;
    var maxActive = 0;
    var done = 0;
    await runBoundedPool(List.generate(20, (i) => i), (i) async {
      active++;
      if (active > maxActive) maxActive = active;
      await Future<void>.delayed(const Duration(milliseconds: 2));
      done++;
      active--;
    }, concurrency: 4);
    expect(done, 20);
    expect(maxActive, 4);
    expect(active, 0);
  });

  test('runBoundedPool：空列表直接完成，shouldContinue 为 false 时停止', () async {
    var calls = 0;
    await runBoundedPool<int>([], (_) async => calls++);
    expect(calls, 0);

    await runBoundedPool(
      [1, 2, 3, 4],
      (_) async => calls++,
      concurrency: 2,
      shouldContinue: () => false,
    );
    expect(calls, 0);
  });
}
