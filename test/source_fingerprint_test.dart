import 'package:flutter_test/flutter_test.dart';
import 'package:mangaku/data/source_fingerprint.dart';

void main() {
  group('SourceFingerprint.parseEnvelope', () {
    test('code 200 + results 对象 → ok 且 root 为 results', () {
      final r = SourceFingerprint.parseEnvelope(
        '{"code":200,"message":"OK","results":{"list":[1,2]}}',
      );
      expect(r.ok, isTrue);
      expect(r.root?['list'], [1, 2]);
    });

    test('带 BOM 的 JSON 也能解析', () {
      final r = SourceFingerprint.parseEnvelope(
        '\uFEFF{"code":200,"results":{"a":1}}',
      );
      expect(r.ok, isTrue);
    });

    test('HTTP 200 + code 200 + results:null → 敏感接口限流标记', () {
      final r = SourceFingerprint.parseEnvelope(
        '{"code":200,"message":"OK","results":null}',
      );
      expect(r.ok, isFalse);
      expect(r.riskControl, isTrue);
      expect(r.emptyResults, isTrue);
      expect(r.reason, contains('results=null'));
      expect(r.reason, contains('限流'));
    });

    test('code 210 → 风控', () {
      final r = SourceFingerprint.parseEnvelope(
        '{"code":210,"message":"请求过于频繁","results":{}}',
      );
      expect(r.ok, isFalse);
      expect(r.riskControl, isTrue);
      expect(r.emptyResults, isFalse);
      expect(r.reason, contains('风控'));
    });

    test('code 210 反盗版 / 旧版客户端限制 → 风控而非参数错误', () {
      final r = SourceFingerprint.parseEnvelope(
        '{"code":210,"message":"請到官網更新最新APP(https://www.copy4000.com/download), 您或您身邊的人曾經下載過破解版本的拷貝漫畫，請下載安裝正版之後等待1小時，限制會自動解除。","results":{"detail":"請到官網更新最新APP"}}',
      );
      expect(r.ok, isFalse);
      expect(r.riskControl, isTrue);
      expect(r.paramError, isFalse);
      expect(r.reason, contains('限制了访问'));
      expect(r.reason, contains('最新APP'));
    });

    test('code 210 参数校验错误（limit 超 30）→ 参数错误而非风控', () {
      final r = SourceFingerprint.parseEnvelope(
        '{"code":210,"message":"Error: 請確認輸入值小於或等於 30。","results":{"detail":"Error: 請確認輸入值小於或等於 30。"}}',
      );
      expect(r.ok, isFalse);
      expect(r.riskControl, isFalse);
      expect(r.paramError, isTrue);
      expect(r.reason, contains('请求参数'));
      expect(r.reason, isNot(contains('风控')));
    });

    test('code 非 200 → 带 code 与 message', () {
      final r = SourceFingerprint.parseEnvelope(
        '{"code":500,"message":"server error","results":{}}',
      );
      expect(r.ok, isFalse);
      expect(r.riskControl, isFalse);
      expect(r.reason, contains('code=500'));
    });

    test('HTML 响应 → notJson 且提示被劫持或填错地址', () {
      final r = SourceFingerprint.parseEnvelope(
        '<!DOCTYPE html><html><body>hello</body></html>',
      );
      expect(r.ok, isFalse);
      expect(r.notJson, isTrue);
      expect(r.reason, contains('网页'));
    });

    test('空响应 / 非 JSON 文本 / 截断 JSON', () {
      expect(SourceFingerprint.parseEnvelope('   ').notJson, isTrue);
      expect(
        SourceFingerprint.parseEnvelope('upstream timeout').notJson,
        isTrue,
      );
      final broken = SourceFingerprint.parseEnvelope('{"code":200,"results":{');
      expect(broken.notJson, isTrue);
      expect(broken.reason, contains('JSON 解析失败'));
    });

    test('缺 code / 缺 results / results 不是对象', () {
      expect(SourceFingerprint.parseEnvelope('{"results":{}}').ok, isFalse);
      expect(
        SourceFingerprint.parseEnvelope('{"results":{}}').reason,
        contains('缺 code'),
      );
      expect(SourceFingerprint.parseEnvelope('{"code":200}').ok, isFalse);
      expect(
        SourceFingerprint.parseEnvelope('{"code":200}').reason,
        contains('缺 results'),
      );
      expect(
        SourceFingerprint.parseEnvelope('{"code":200,"results":[]}').ok,
        isFalse,
      );
    });
  });

  test('looksLikeSiteHome 三条指纹缺一不可', () {
    const good = '<html>content-box ... swiperlist ... comicrank ...</html>';
    expect(SourceFingerprint.looksLikeSiteHome('x' * 220 + good), isTrue);
    expect(
      SourceFingerprint.looksLikeSiteHome('content-box swiperlist'),
      isFalse,
    );
    expect(SourceFingerprint.looksLikeSiteHome('comicrank'), isFalse);
  });
}
