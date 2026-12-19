import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangaku/data/copymanga_source.dart';

void main() {
  test('v3 签名密钥为内置密钥（Base64 解码后 32 字节）', () {
    final decoded = utf8.decode(base64.decode('M2FmMDg1OTAzMTEwMzJlZmUwNjYwNTUwYTA1NjNhNTM='));
    expect(CopymangaSource.authSecret, decoded);
    expect(CopymangaSource.authSecret.length, 32);
  });

  test('x-auth-signature 向量：HMAC-SHA256(key, 秒级时间戳) 小写 hex', () {
    final sig = Hmac(sha256, utf8.encode(CopymangaSource.authSecret))
        .convert(utf8.encode('1700000000'))
        .toString();
    expect(sig, 'cb13a649c255e1eb386a35b8ee806404af85778d6ccc16f626eebf1d357c6eb0');
  });
}
