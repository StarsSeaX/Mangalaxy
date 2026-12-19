// ignore_for_file: avoid_print
// 真网冒烟：dart run tool/live_probe.dart（只读探测三个内置源，不做任何写入）
import 'package:mangaku/data/comic_source.dart';
import 'package:mangaku/data/source_config.dart';

Future<void> main() async {
  for (final cfg in BuiltInSources.all) {
    final src = SourceFactory.build(cfg);
    final sw = Stopwatch()..start();
    ProbeResult r;
    try {
      r = await src.probe().timeout(const Duration(seconds: 25),
          onTimeout: () => ProbeResult(false, 'timeout(25s)', elapsedMs: sw.elapsedMilliseconds));
    } catch (e) {
      r = ProbeResult(false, '$e', elapsedMs: sw.elapsedMilliseconds);
    }
    print('[${cfg.name}] ok=${r.ok} ${r.elapsedMs}ms ${r.message} endpoint=${r.endpoint}');
    if (!r.ok) continue;
    try {
      final list = await src.discover(0, 3, true).timeout(const Duration(seconds: 15));
      print('  discover: ${list.map((c) => '${c.pw}|${c.name}').join(' , ')}');
      if (list.isEmpty) continue;
      final c = list.first;
      final ch = await src.chapters(c).timeout(const Duration(seconds: 20));
      print('  chapters(${c.name}): n=${ch.items.length} note=${ch.note}');
      if (ch.items.isEmpty) continue;
      final pg = await src.pages(c, ch.items.first).timeout(const Duration(seconds: 20));
      print('  pages(${ch.items.first.name}): n=${pg.length} first=${pg.isEmpty ? '' : pg.first.url}');
    } catch (e) {
      print('  detail error: $e');
    }
  }
}
