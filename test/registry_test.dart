import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangaku/data/copymanga_source.dart';
import 'package:mangaku/data/probe_cache.dart';
import 'package:mangaku/data/source_config.dart';
import 'package:mangaku/data/source_registry.dart';
import 'package:mangaku/data/storage.dart';

void main() {
  group('ProbeCache', () {
    test('hostsKey 去尾斜杠、忽略大小写、顺序保留', () {
      expect(
        ProbeCache.hostsKey(['HTTPS://Api.Copy-Manga.com/', 'https://api.copy202601.com']),
        ProbeCache.hostsKey(['https://api.copy-manga.com', 'https://api.copy202601.com/']),
      );
      expect(
        ProbeCache.hostsKey(['https://a.com', 'https://b.com']),
        isNot(ProbeCache.hostsKey(['https://b.com', 'https://a.com'])),
      );
    });

    test('只复用成功且未过期的结论', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final hosts = ['https://api.copy-manga.com'];
      final ok = CachedProbe(host: '', ok: true, checkedAt: now - 1000, latencyMs: 120, hostsKey: ProbeCache.hostsKey(hosts), message: '可用');
      expect(ProbeCache.isReusable(ok, hosts, now), isTrue);
      expect(ProbeCache.isReusable(ok, ['https://other.com'], now), isFalse);
      expect(ProbeCache.isReusable(null, hosts, now), isFalse);
      final failed = CachedProbe(host: '', ok: false, checkedAt: now - 1000, latencyMs: 120, hostsKey: ProbeCache.hostsKey(hosts), message: '不可用');
      expect(ProbeCache.isReusable(failed, hosts, now), isFalse);
      final stale = CachedProbe(
        host: '',
        ok: true,
        checkedAt: now - const Duration(hours: 13).inMilliseconds,
        latencyMs: 120,
        hostsKey: ProbeCache.hostsKey(hosts),
        message: '可用',
      );
      expect(ProbeCache.isReusable(stale, hosts, now), isFalse);
    });

    test('encode/decode 往返', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final map = {
        'copymanga': CachedProbe(host: 'https://api.copy-manga.com', ok: true, checkedAt: now, latencyMs: 321, hostsKey: 'k', message: '可用'),
        'mangadex': CachedProbe(host: '', ok: false, checkedAt: now, latencyMs: 8000, hostsKey: 'm', message: '探活超时（8 秒）'),
      };
      final back = ProbeCache.decode(ProbeCache.encode(map));
      expect(back.length, 2);
      expect(back['copymanga']!.ok, isTrue);
      expect(back['copymanga']!.latencyMs, 321);
      expect(back['mangadex']!.ok, isFalse);
      expect(back['mangadex']!.message, '探活超时（8 秒）');
      expect(ProbeCache.decode('not json').isEmpty, isTrue);
      expect(ProbeCache.decode(null).isEmpty, isTrue);
    });
  });

  group('SourceRegistry', () {
    setUp(() => SourceRegistry.instance.resetForTest());
    tearDown(() => SourceRegistry.instance.resetForTest());

    test('首次启动：三个内置源，默认选中 v3 接口', () {
      final kv = MemoryKeyValueStore();
      final r = SourceRegistry.instance..init(kv);
      expect(r.entries.map((e) => e.config.id).toList(), [BuiltInSources.v3Id, BuiltInSources.webId, 'mangadex']);
      expect(r.activeId, BuiltInSources.v3Id);
      expect(r.find(BuiltInSources.v3Id)!.config.hosts, BuiltInSources.copyHosts);
      expect(r.find(BuiltInSources.v3Id)!.config.enabled, isTrue);
    });

    test('旧出厂节点池自动升级为新出厂池（保留启用状态）', () {
      final kv = MemoryKeyValueStore();
      final legacyV3 = BuiltInSources.copymanga
          .copyWith(hosts: BuiltInSources.legacyCopyHosts, enabled: true)
          .toJson();
      final legacyWeb = BuiltInSources.copymangaWeb
          .copyWith(hosts: BuiltInSources.legacyCopySiteHosts, enabled: true)
          .toJson();
      kv.setString('sources_list', jsonEncode([legacyV3, legacyWeb]));
      kv.setString('sources_active', BuiltInSources.webId);
      final r = SourceRegistry.instance..init(kv);
      expect(r.find(BuiltInSources.v3Id)!.config.hosts, BuiltInSources.copyHosts);
      expect(r.find(BuiltInSources.webId)!.config.hosts, BuiltInSources.copySiteHosts);
      expect(r.isCustomized(BuiltInSources.v3Id), isFalse);
    });

    test('用户改过节点的不覆盖', () {
      final kv = MemoryKeyValueStore();
      final custom = BuiltInSources.copymanga
          .copyWith(hosts: [...BuiltInSources.copyHosts, 'https://api.my-mirror.example'])
          .toJson();
      kv.setString('sources_list', jsonEncode([custom]));
      final r = SourceRegistry.instance..init(kv);
      expect(r.find(BuiltInSources.v3Id)!.config.hosts, contains('https://api.my-mirror.example'));
      expect(r.isCustomized(BuiltInSources.v3Id), isTrue);
    });

    test('旧版出厂长说明与旧内置源名自动清理，用户自填备注保留', () {
      final kv = MemoryKeyValueStore();
      final legacyV3 = BuiltInSources.copymanga
          .copyWith(note: '拷贝漫画 v3 接口（默认主通道）· 官方 App 完整安全头（HMAC 签名 + 设备信息）· 动态节点 + 并发降级')
          .toJson();
      final legacyWeb = BuiltInSources.copymangaWeb
          .copyWith(
            name: '拷贝漫画 · 网页通道',
            note: '拷贝漫画网页通道（备用）：搜索走站内接口，章节/页图走页面变量密文解密 · 动态节点优先 · 失败节点冷却 · 网络受限时优先用 v3 接口源',
          )
          .toJson();
      final customNote = BuiltInSources.mangadex.copyWith(note: '我自己写的备注').toJson();
      kv.setString('sources_list', jsonEncode([legacyV3, legacyWeb, customNote]));
      final r = SourceRegistry.instance..init(kv);
      expect(r.find(BuiltInSources.v3Id)!.config.note, '');
      expect(r.find(BuiltInSources.webId)!.config.name, '拷贝漫画（网页版）');
      expect(r.find(BuiltInSources.webId)!.config.note, '');
      expect(r.find('mangadex')!.config.note, '我自己写的备注');
      // 清理结果已写回，重启不反弹
      r.resetForTest();
      SourceRegistry.instance.init(kv);
      expect(SourceRegistry.instance.find(BuiltInSources.webId)!.config.name, '拷贝漫画（网页版）');
    });

    test('一次性迁移：上次选的是网页通道且 v3 启用 → 切回 v3', () {
      final kv = MemoryKeyValueStore();
      kv.setString('sources_list', jsonEncode(BuiltInSources.all.map((c) => c.toJson()).toList()));
      kv.setString('sources_active', BuiltInSources.webId);
      final r = SourceRegistry.instance..init(kv);
      expect(r.activeId, BuiltInSources.v3Id);
      // 标记已写入：用户之后再手动切回网页通道，重启也不会被再切走
      expect(kv.getString('flag_migrate_v3_primary_v3'), isNotNull);
      kv.setString('sources_active', BuiltInSources.webId);
      r.resetForTest();
      SourceRegistry.instance.init(kv);
      expect(SourceRegistry.instance.activeId, BuiltInSources.webId);
    });

    test('v3 被停用时迁移不生效', () {
      final kv = MemoryKeyValueStore();
      final list = BuiltInSources.all.map((c) => c.id == BuiltInSources.v3Id ? c.copyWith(enabled: false).toJson() : c.toJson()).toList();
      kv.setString('sources_list', jsonEncode(list));
      kv.setString('sources_active', BuiltInSources.webId);
      final r = SourceRegistry.instance..init(kv);
      expect(r.activeId, BuiltInSources.webId);
    });

    test('自建源的增删改查与校验', () {
      final r = SourceRegistry.instance..init(MemoryKeyValueStore());
      final custom = SourceConfig(
        id: '',
        name: '我的反代',
        engine: SourceEngine.mangadex,
        hosts: ['https://mangadex.example.org/', 'mangadex.example.org', '  https://mangadex.example.org  '],
        note: '自建',
      );
      final entry = r.add(custom);
      expect(entry.config.id, startsWith('mangadex-'));
      expect(entry.config.builtIn, isFalse);
      // 去重 + 规范化
      expect(entry.config.hosts, ['https://mangadex.example.org']);

      expect(() => r.add(custom.copyWith(name: '  ')), throwsArgumentError);
      expect(() => r.add(custom.copyWith(hosts: [])), throwsArgumentError);

      // 不可删内置源，可删自建源
      expect(r.remove(BuiltInSources.v3Id), isFalse);
      expect(r.remove(entry.config.id), isTrue);
      expect(r.find(entry.config.id), isNull);
    });

    test('setActive 不切到已停用的源；停用当前源后自动回落到下一个启用源', () {
      final kv = MemoryKeyValueStore();
      final r = SourceRegistry.instance..init(kv);
      r.setEnabled(BuiltInSources.webId, false);
      expect(r.setActive(BuiltInSources.webId), isFalse);
      expect(r.activeId, BuiltInSources.v3Id);
      r.setEnabled(BuiltInSources.v3Id, false);
      expect(r.activeId, 'mangadex');
      expect(r.activeEntry!.config.id, 'mangadex');
    });

    test('恢复默认内置源', () {
      final r = SourceRegistry.instance..init(MemoryKeyValueStore());
      r.update(BuiltInSources.copymanga.copyWith(hosts: ['https://api.only-one.example'], name: '改过'));
      expect(r.isCustomized(BuiltInSources.v3Id), isTrue);
      expect(r.resetBuiltIn(BuiltInSources.v3Id), isTrue);
      expect(r.find(BuiltInSources.v3Id)!.config.hosts, BuiltInSources.copyHosts);
      expect(r.find(BuiltInSources.v3Id)!.config.name, BuiltInSources.copymanga.name);
      expect(r.isCustomized(BuiltInSources.v3Id), isFalse);
    });

    test('持久化：修改后重新 init 仍保留', () {
      final kv = MemoryKeyValueStore();
      final r = SourceRegistry.instance..init(kv);
      final entry = r.add(const SourceConfig(id: 'my-src', name: '自定义', engine: SourceEngine.copymanga, hosts: ['https://api.x.example']));
      r.setActive(entry.config.id, user: true);
      // 等写盘（内存实现同步完成）
      r.resetForTest();
      SourceRegistry.instance.init(kv);
      final back = SourceRegistry.instance.find('my-src');
      expect(back, isNotNull);
      expect(back!.config.name, '自定义');
      expect(back.config.hosts, ['https://api.x.example']);
      expect(SourceRegistry.instance.activeId, 'my-src');
    });

    test('图片请求头兜底：默认 UA 不缺', () {
      final r = SourceRegistry.instance..init(MemoryKeyValueStore());
      final h = r.imageHeadersFor('https://unknown.example/1.jpg');
      expect(h['User-Agent'], isNotEmpty);
    });
  });

  group('CopymangaSource.orderPageUrls', () {
    test('按 words 升序排列页图', () {
      final contents = ['c1', 'c2', 'c3', 'c4'];
      final words = [3, 1, 4, 2];
      expect(CopymangaSource.orderPageUrls(contents, words), ['c2', 'c4', 'c1', 'c3']);
    });

    test('words 与 contents 长度不同取较小值', () {
      expect(CopymangaSource.orderPageUrls(['a', 'b', 'c'], [2, 1]), ['b', 'a']);
      expect(CopymangaSource.orderPageUrls(['a'], [3, 2, 1]), ['a']);
      expect(CopymangaSource.orderPageUrls([], []), isEmpty);
    });
  });
}
