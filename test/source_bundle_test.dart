import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangaku/data/source_bundle.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/data/source_import.dart';
import 'package:mangaku/data/source_registry.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/ui/source_import_page.dart';
import 'package:mangaku/ui/theme.dart';

void main() {
  group('SourceBundleParser', () {
    test('解析合集：字段、引擎别名、节点归一与字符串节点', () {
      final raw = jsonEncode({
        'schema': 1,
        'name': '社区源包',
        'version': '2026.12',
        'sources': [
          {
            'id': 'my-v3',
            'name': '我的拷贝',
            'engine': 'v3',
            'hosts': [' HTTPS://api.a.example/ ', 'api.a.example', 'https://api.b.example'],
            'homepage': 'https://www.copy20.com',
            'referer': 'https://www.copy20.com/',
            'note': '主线路',
          },
          {
            'id': 'my-web',
            'name': '我的网页版',
            'engine': 'web',
            'hosts': 'https://www.copy5000.com, https://www.copy4000.com',
            'enabled': false,
          },
          {
            'key': 'my-md',
            'name': '我的 MD',
            'type': 'md',
            'hosts': 'https://api.mangadex.org',
            'coverBase': 'https://uploads.mangadex.org',
          },
        ],
      });
      final b = SourceBundleParser.parse(raw);
      expect(b.name, '社区源包');
      expect(b.version, '2026.12');
      expect(b.validCount, 3);

      final v3 = b.items[0].config!;
      expect(v3.id, 'my-v3');
      expect(v3.engine, SourceEngine.copymanga);
      expect(v3.hosts, ['https://api.a.example', 'https://api.b.example']);
      expect(v3.note, '主线路');
      expect(v3.enabled, isTrue);

      final web = b.items[1].config!;
      expect(web.engine, SourceEngine.copymangaWeb);
      expect(web.hosts, ['https://www.copy5000.com', 'https://www.copy4000.com']);
      expect(web.enabled, isFalse);

      final md = b.items[2].config!;
      expect(md.id, 'my-md');
      expect(md.engine, SourceEngine.mangadex);
      expect(md.coverBase, 'https://uploads.mangadex.org');
    });

    test('接受单个源对象与纯数组', () {
      final single = jsonEncode({
        'id': 'one',
        'name': '单源',
        'engine': 'copymanga_web',
        'hosts': ['https://www.copy5000.com'],
      });
      final b1 = SourceBundleParser.parse(single);
      expect(b1.name, '源配置');
      expect(b1.items.single.config!.engine, SourceEngine.copymangaWeb);

      final arr = jsonEncode([
        {'id': 'a', 'name': 'A', 'engine': 'v3', 'hosts': ['https://api.a.example']},
        {'id': 'b', 'name': 'B', 'engine': 'mangadex', 'hosts': ['https://api.mangadex.org']},
      ]);
      final b2 = SourceBundleParser.parse(arr);
      expect(b2.items.map((e) => e.config!.id).toList(), ['a', 'b']);
    });

    test('无效条目给出原因，不影响同包里的有效条目', () {
      final raw = jsonEncode({
        'sources': [
          'not-a-map',
          {'name': '缺 id', 'engine': 'v3', 'hosts': ['https://api.a.example']},
          {'id': 'no-name', 'engine': 'v3', 'hosts': ['https://api.a.example']},
          {'id': 'no-engine', 'name': '缺引擎', 'hosts': ['https://api.a.example']},
          {'id': 'bad-engine', 'name': '怪引擎', 'engine': 'pixiv', 'hosts': ['https://api.a.example']},
          {'id': 'no-host', 'name': '没节点', 'engine': 'v3', 'hosts': '  ,  '},
          {'id': 'http-v3', 'name': '明文接口', 'engine': 'v3', 'hosts': ['http://api.a.example']},
          {'id': 'dup', 'name': '第一份', 'engine': 'v3', 'hosts': ['https://api.dup.example']},
          {'id': 'dup', 'name': '第二份', 'engine': 'v3', 'hosts': ['https://api.dup2.example']},
          {'id': 'ok', 'name': '正常', 'engine': 'mangadex', 'hosts': ['https://api.mangadex.org']},
        ],
      });
      final b = SourceBundleParser.parse(raw);
      expect(b.items.length, 10);
      expect(b.validCount, 2);
      final errors = b.items.where((e) => !e.isValid).map((e) => e.error!).toList();
      expect(errors, [
        '条目不是对象',
        '缺少 id',
        '缺少名称',
        '缺少 engine',
        '未知类型：pixiv',
        '没有有效的节点地址',
        '拷贝漫画接口请使用 https 地址',
        'id 重复：dup',
      ]);
      expect(b.items[7].config!.name, '第一份');
      expect(b.items[9].config!.id, 'ok');
    });

    test('顶层错误：空内容 / 非 JSON / JS 脚本源 / 高版本 / 无法识别', () {
      for (final raw in ['', '   ']) {
        expect(() => SourceBundleParser.parse(raw), throwsA(isA<SourceBundleException>()));
      }
      expect(
        () => SourceBundleParser.parse('not json'),
        throwsA(predicate((e) => e is SourceBundleException && e.message.contains('JSON'))),
      );
      expect(
        () => SourceBundleParser.parse('class CopyManga extends ComicSource {\n  name = "x";\n}'),
        throwsA(predicate((e) => e is SourceBundleException && e.message.contains('JS 脚本源'))),
      );
      expect(
        () => SourceBundleParser.parse('// ==MangaKu==\n{...}'),
        throwsA(predicate((e) => e is SourceBundleException && e.message.contains('JS 脚本源'))),
      );
      expect(
        () => SourceBundleParser.parse(jsonEncode({'schema': 2, 'sources': []})),
        throwsA(predicate((e) => e is SourceBundleException && e.message.contains('版本'))),
      );
      expect(
        () => SourceBundleParser.parse(jsonEncode({'schema': 1, 'sources': 'x'})),
        throwsA(predicate((e) => e is SourceBundleException && e.message.contains('数组'))),
      );
      expect(
        () => SourceBundleParser.parse(jsonEncode({'hello': 1})),
        throwsA(predicate((e) => e is SourceBundleException && e.message.contains('无法识别'))),
      );
    });

    test('导出配置可被重新解析，且不含订阅地址与内置标记', () {
      final configs = [
        const SourceConfig(
          id: 'a',
          name: '源 A',
          engine: SourceEngine.copymanga,
          hosts: ['https://api.a.example'],
          note: '备注 A',
          sourceUrl: 'https://example.com/src.json',
          builtIn: true,
        ),
        const SourceConfig(
          id: 'b',
          name: '源 B',
          engine: SourceEngine.mangadex,
          hosts: ['https://api.mangadex.org'],
          enabled: false,
        ),
      ];
      final text = encodeSourceConfig(configs, version: '0.13.0');
      final decoded = jsonDecode(text) as Map<String, dynamic>;
      expect(decoded['schema'], 1);
      expect(decoded['version'], '0.13.0');
      final exported = (decoded['sources'] as List).cast<Map<String, dynamic>>();
      expect(exported.first.containsKey('sourceUrl'), isFalse);
      expect(exported.first.containsKey('builtIn'), isFalse);
      final b = SourceBundleParser.parse(text);
      expect(b.validCount, 2);
      expect(b.items[0].config!.id, 'a');
      expect(b.items[0].config!.note, '备注 A');
      expect(b.items[1].config!.enabled, isFalse);
    });
  });

  group('SourceRegistry.importMany', () {
    setUp(() => SourceRegistry.instance.resetForTest());
    tearDown(() => SourceRegistry.instance.resetForTest());

    test('新增 / 更新自建源：记录来源、保留启用状态与来源', () {
      final kv = MemoryKeyValueStore();
      final r = SourceRegistry.instance..init(kv);
      const first = SourceConfig(
        id: 'my-v3',
        name: '我的线路',
        engine: SourceEngine.copymanga,
        hosts: ['https://api.a.example'],
      );
      var res = r.importMany([first], originUrl: 'https://example.com/src.json');
      expect(res.added, 1);
      expect(res.updated, 0);
      var saved = r.find('my-v3')!.config;
      expect(saved.sourceUrl, 'https://example.com/src.json');
      expect(saved.builtIn, isFalse);

      // 用户停用后从同一订阅刷新：恢复启用状态保留
      r.setEnabled('my-v3', false);
      res = r.importMany(
        [first.copyWith(name: '我的线路 2', hosts: ['https://api.b.example'], enabled: true)],
        originUrl: 'https://example.com/src.json',
      );
      expect(res.added, 0);
      expect(res.updated, 1);
      saved = r.find('my-v3')!.config;
      expect(saved.name, '我的线路 2');
      expect(saved.hosts, ['https://api.b.example']);
      expect(saved.enabled, isFalse);
      expect(saved.sourceUrl, 'https://example.com/src.json');

      // 本地导入（无来源 URL）不覆盖已有订阅地址
      res = r.importMany([first.copyWith(hosts: ['https://api.c.example'])]);
      expect(res.updated, 1);
      saved = r.find('my-v3')!.config;
      expect(saved.hosts, ['https://api.c.example']);
      expect(saved.sourceUrl, 'https://example.com/src.json');

      // 来源地址落盘：重启后仍在
      r.resetForTest();
      SourceRegistry.instance.init(kv);
      expect(SourceRegistry.instance.find('my-v3')!.config.sourceUrl, 'https://example.com/src.json');
    });

    test('内置源同类型可更新节点但保留内置/启用状态；换类型或校验失败跳过', () {
      final r = SourceRegistry.instance..init(MemoryKeyValueStore());
      r.setEnabled(BuiltInSources.v3Id, false);

      var res = r.importMany([
        BuiltInSources.copymanga.copyWith(
          name: '拷贝漫画（订阅）',
          hosts: ['https://api.new.example'],
          enabled: true,
        ),
      ], originUrl: 'https://example.com/src.json');
      expect(res.updated, 1);
      var cfg = r.find(BuiltInSources.v3Id)!.config;
      expect(cfg.builtIn, isTrue);
      expect(cfg.engine, SourceEngine.copymanga);
      expect(cfg.hosts, ['https://api.new.example']);
      expect(cfg.name, '拷贝漫画（订阅）');
      expect(cfg.enabled, isFalse);
      expect(cfg.sourceUrl, 'https://example.com/src.json');

      // 换类型：跳过
      res = r.importMany([
        const SourceConfig(
          id: BuiltInSources.v3Id,
          name: '想换引擎',
          engine: SourceEngine.mangadex,
          hosts: ['https://api.mangadex.org'],
        ),
      ]);
      expect(res.total, 0);
      expect(r.find(BuiltInSources.v3Id)!.config.engine, SourceEngine.copymanga);

      // 校验失败：不新增
      res = r.importMany([
        const SourceConfig(
          id: 'bad-http',
          name: '明文接口',
          engine: SourceEngine.copymanga,
          hosts: ['http://api.x.example'],
        ),
        const SourceConfig(
          id: '  ',
          name: '空 id',
          engine: SourceEngine.mangadex,
          hosts: ['https://api.mangadex.org'],
        ),
      ]);
      expect(res.total, 0);
      expect(r.find('bad-http'), isNull);
    });
  });

  group('planSourceImport', () {
    setUp(() => SourceRegistry.instance.resetForTest());
    tearDown(() => SourceRegistry.instance.resetForTest());

    test('区分新增 / 更新 / 内置冲突 / 无效项', () {
      final r = SourceRegistry.instance..init(MemoryKeyValueStore());
      r.add(const SourceConfig(
        id: 'existing',
        name: '已有自建',
        engine: SourceEngine.copymanga,
        hosts: ['https://api.old.example'],
      ));
      final bundle = SourceBundle(
        name: '测试包',
        version: 'v1',
        items: [
          SourceBundleItem.valid(const SourceConfig(
            id: 'fresh',
            name: '新源',
            engine: SourceEngine.mangadex,
            hosts: ['https://api.mangadex.org'],
          )),
          SourceBundleItem.valid(const SourceConfig(
            id: 'existing',
            name: '已有自建',
            engine: SourceEngine.copymanga,
            hosts: ['https://api.new.example'],
          )),
          SourceBundleItem.valid(BuiltInSources.copymanga.copyWith(hosts: ['https://api.builtin.example'])),
          SourceBundleItem.valid(const SourceConfig(
            id: BuiltInSources.v3Id,
            name: '冲突',
            engine: SourceEngine.mangadex,
            hosts: ['https://api.mangadex.org'],
          )),
          SourceBundleItem.invalid('坏条目', '缺少名称'),
        ],
      );
      final plan = planSourceImport(bundle, r);
      expect(plan.map((e) => e.action).toList(), [
        ImportAction.add,
        ImportAction.update,
        ImportAction.update,
        ImportAction.invalid,
        ImportAction.invalid,
      ]);
      expect(plan.map((e) => e.importable).toList(), [true, true, true, false, false]);
      expect(plan[0].detail, '新增');
      expect(plan[1].detail, '更新');
      expect(plan[2].detail, '更新');
      expect(plan[3].detail, contains('类型不同'));
      expect(plan[4].detail, '缺少名称');
      expect(plan[3].config, isNotNull);
    });
  });

  group('fetchSourceConfig', () {
    test('200 返回正文并带统一 UA', () async {
      late http.BaseRequest seen;
      final client = MockClient((req) async {
        seen = req;
        return http.Response(jsonEncode({'sources': []}), 200, headers: {'content-type': 'application/json'});
      });
      final text = await fetchSourceConfig('https://example.com/a.json', client: client);
      expect(jsonDecode(text), {'sources': []});
      expect(seen.url.toString(), 'https://example.com/a.json');
      expect(seen.headers['User-Agent'], contains('Mangalaxy/'));
    });

    test('非 2xx / 过大 / 空 / 非法地址 / 网络错误都抛出可读异常', () async {
      final notFound = MockClient((req) async => http.Response('nope', 404));
      await expectLater(
        fetchSourceConfig('https://example.com/missing.json', client: notFound),
        throwsA(predicate((e) => e is SourceBundleException && e.message.contains('HTTP 404'))),
      );

      final big = MockClient((req) async => http.Response('a' * (maxSourceConfigBytes + 1), 200));
      await expectLater(
        fetchSourceConfig('https://example.com/big.json', client: big),
        throwsA(predicate((e) => e is SourceBundleException && e.message.contains('过大'))),
      );

      final empty = MockClient((req) async => http.Response('   ', 200));
      await expectLater(
        fetchSourceConfig('https://example.com/empty.json', client: empty),
        throwsA(predicate((e) => e is SourceBundleException && e.message.contains('为空'))),
      );

      final failing = MockClient((req) async => throw http.ClientException('connection reset'));
      await expectLater(
        fetchSourceConfig('https://example.com/fail.json', client: failing),
        throwsA(predicate((e) => e is SourceBundleException && e.message.contains('网络请求失败'))),
      );

      for (final bad in ['', 'ftp://example.com/a.json', 'not a url']) {
        await expectLater(
          fetchSourceConfig(bad),
          throwsA(isA<SourceBundleException>()),
        );
      }
    });

    test('链接返回网页（HTML）时提示不是源配置而不是配置文件过大', () async {
      final page = MockClient((req) async => http.Response(
            '<!DOCTYPE html><html><head><title>某站</title></head><body>hi</body></html>',
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          ));
      await expectLater(
        fetchSourceConfig('https://example.com/?utm_source=ad', client: page),
        throwsA(predicate((e) =>
            e is SourceBundleException && e.message.contains('返回的是网页'))),
      );

      // 超过 512 KB 的网页同样按「网页」提示，而不是「配置文件过大」
      final bigPage = MockClient((req) async => http.Response(
            '<html>${'<div>广告</div>' * 80000}</html>',
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          ));
      await expectLater(
        fetchSourceConfig('https://example.com/?utm_source=ad', client: bigPage),
        throwsA(predicate((e) =>
            e is SourceBundleException && e.message.contains('返回的是网页'))),
      );

      // 没有 HTML 头但正文以 <!doctype html> 开头（content-type 不准）也能识别
      final plainHtml = MockClient((req) async => http.Response(
            '\n  <!doctype html>\n<html><body>page</body></html>',
            200,
            headers: {'content-type': 'text/plain'},
          ));
      await expectLater(
        fetchSourceConfig('https://example.com/index', client: plainHtml),
        throwsA(predicate((e) =>
            e is SourceBundleException && e.message.contains('返回的是网页'))),
      );
    });
  });

  testWidgets('添加数据源页展示链接 / 粘贴 / 文件 / 手动 / 导出入口', (tester) async {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    addTearDown(() => SourceRegistry.instance.resetForTest());

    await tester.pumpWidget(MaterialApp(
      theme: buildMangaKuTheme(dark: true),
      home: const SourceImportPage(),
    ));
    await tester.pump();

    expect(find.text('添加数据源'), findsOneWidget);
    expect(find.text('从链接导入'), findsOneWidget);
    expect(find.text('下载并导入'), findsOneWidget);
    expect(find.text('粘贴配置'), findsOneWidget);
    expect(find.text('选择文件'), findsOneWidget);
    expect(find.text('粘贴剪贴板'), findsOneWidget);
    expect(find.text('解析并导入'), findsOneWidget);
    expect(find.text('手动填写'), findsOneWidget);
    expect(find.text('导出当前配置'), findsOneWidget);
    expect(find.text('3 个源 · 复制为 JSON'), findsOneWidget);
  });

  testWidgets('粘贴配置 → 预览 → 确认导入后写入注册表', (tester) async {
    SourceRegistry.instance.resetForTest();
    SourceRegistry.instance.init(MemoryKeyValueStore());
    addTearDown(() => SourceRegistry.instance.resetForTest());

    await tester.pumpWidget(MaterialApp(
      theme: buildMangaKuTheme(dark: true),
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(ctx).push(
                MaterialPageRoute(builder: (_) => const SourceImportPage()),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    final text = jsonEncode({
      'sources': [
        {
          'id': 'imported-src',
          'name': '导入源',
          'engine': 'mangadex',
          'hosts': ['https://api.mangadex.org'],
        },
      ],
    });
    await tester.enterText(find.byKey(const ValueKey('import-text')), text);
    await tester.tap(find.text('解析并导入'));
    await tester.pumpAndSettle();

    expect(find.text('导入源'), findsOneWidget);
    expect(find.text('新增'), findsOneWidget);
    expect(find.text('导入 1 个源'), findsOneWidget);

    await tester.tap(find.text('导入 1 个源'));
    await tester.pumpAndSettle();

    final imported = SourceRegistry.instance.find('imported-src');
    expect(imported, isNotNull);
    expect(imported!.config.engine, SourceEngine.mangadex);
    expect(find.text('添加数据源'), findsNothing);
  });
}
