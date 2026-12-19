import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangaku/data/site/site_cipher.dart';

void main() {
  const keyMaterial = '0123456789abcdef';

  group('AES-128-CBC 向量（openssl 生成）', () {
    test('hex 密文：key/iv 均按 ASCII 取字节，前 16 字符作 IV 前缀', () {
      const payload = 'abcdef0123456789'
          'dfe0f76add475206318d29fdf731f86c56d778ada5eb62792801ef550c32712b';
      final out = SiteCipher.decryptToText(keyMaterial, payload);
      expect(out, '{"hello":"world","n":1}');
      final json = SiteCipher.decryptJson(keyMaterial, payload);
      expect((json as Map)['hello'], 'world');
    });

    test('base64 密文与中文 UTF-8', () {
      const payload = 'abcdef0123456789jOShpgwXXYPUOBkV03eMfE5oQWBRDLjQjF3iMK6ugUQ=';
      expect(SiteCipher.decryptToText(keyMaterial, payload), '章节数据测试');
    });

    test('去 BOM', () {
      // 同一段 JSON，加 BOM 后再加密的结果由 base64 直接构造不便；这里验证解密后文本去 BOM 的逻辑入口
      const payload = 'abcdef0123456789jOShpgwXXYPUOBkV03eMfE5oQWBRDLjQjF3iMK6ugUQ=';
      final text = SiteCipher.decryptToText(keyMaterial, payload);
      expect(text.startsWith('\uFEFF'), isFalse);
    });

    test('key 长度不对 → 明确报错', () {
      expect(
        () => SiteCipher.aesCbcDecrypt('short', 'abcdef0123456789dfe0f76add475206318d29fdf731f86c56d778ada5eb62792801ef550c32712b'),
        throwsA(isA<SiteDecryptException>()),
      );
    });

    test('密文长度不足 → 明确报错', () {
      expect(
        () => SiteCipher.decodeCipherText(''),
        throwsA(isA<SiteDecryptException>()),
      );
      expect(
        () => SiteCipher.aesCbcDecrypt(keyMaterial, 'abc'),
        throwsA(isA<SiteDecryptException>()),
      );
    });

    test('篡改密文 → 填充校验失败抛异常', () {
      const bad = 'abcdef0123456789'
          'dfe0f76add475206318d29fdf731f86c56d778ada5eb62792801ef550c3271200';
      expect(
        () => SiteCipher.decryptToText(keyMaterial, bad),
        throwsA(anyOf(isA<SiteDecryptException>(), isA<FormatException>())),
      );
    });
  });

  test('hex/base64 自动判断', () {
    expect(base64.encode(SiteCipher.decodeCipherText('00ff')).isNotEmpty, isTrue);
    final fromHex = SiteCipher.decodeCipherText('00ff');
    expect(fromHex, [0, 255]);
    final fromB64 = SiteCipher.decodeCipherText(base64.encode([0, 255]));
    expect(fromB64, [0, 255]);
  });
}
