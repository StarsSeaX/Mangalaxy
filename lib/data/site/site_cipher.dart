import 'dart:convert';
import 'dart:typed_data';

/// 密文解不开时抛出。message 写人话，直接进界面上的错误提示。
class SiteDecryptException implements Exception {
  final String message;
  const SiteDecryptException(this.message);

  @override
  String toString() => message;
}

/// 拷贝漫画网页站的密文解密。
///
/// 站点把 JSON 加密成一段「自描述」字符串：
///
///     encrypted = <16 个 ASCII 字符的 IV 前缀><hex 或 base64 的 AES-128-CBC 密文>
///
/// 非常规点：IV 不是单独字段，而是密文的前 16 个「字符」按 ASCII 取字节；
/// key 来自页面变量（章节是 ccz，页图是 cct），也是 16 个 ASCII 字符。
class SiteCipher {
  static final RegExp _hexRe = RegExp(r'^[0-9a-fA-F]+$');

  /// 密文载荷自动判断编码：偶数长度且全是 hex 字符就当 hex，否则当 base64。
  static Uint8List decodeCipherText(String payload) {
    final s = payload.replaceAll(RegExp(r'\s+'), '');
    if (s.isEmpty) throw const SiteDecryptException('密文载荷为空');
    if (s.length.isEven && _hexRe.hasMatch(s)) {
      final out = Uint8List(s.length ~/ 2);
      for (var i = 0; i < out.length; i++) {
        out[i] = int.parse(s.substring(i * 2, i * 2 + 2), radix: 16);
      }
      return out;
    }
    try {
      return base64.decode(base64.normalize(s));
    } catch (_) {
      throw const SiteDecryptException('密文不是合法的 hex/base64');
    }
  }

  static Uint8List aesCbcDecrypt(String keyMaterial, String encrypted) {
    final s = encrypted.trim();
    if (s.length <= 16) throw const SiteDecryptException('密文长度不足（缺少 16 字符的 IV 前缀）');
    final key = _asciiBytes(keyMaterial);
    if (key.length != 16) throw SiteDecryptException('key 必须是 16 字节，实际 ${key.length} 字节');
    // 注意：是前 16 个「字符」的 ASCII，不是解密后的字节切片
    final iv = _asciiBytes(s.substring(0, 16));
    if (iv.length != 16) throw const SiteDecryptException('密文 IV 前缀不是 16 个 ASCII 字符');
    final data = decodeCipherText(s.substring(16));
    if (data.isEmpty || data.length % 16 != 0) {
      throw const SiteDecryptException('密文体长度不是 16 的倍数（hex/base64 判断错了？）');
    }
    return decryptCbcRaw(key, iv, data);
  }

  /// 原始 AES-128-CBC + PKCS7（供解密与单测使用）。
  static Uint8List decryptCbcRaw(List<int> key, List<int> iv, List<int> data) {
    if (key.length != 16) throw const SiteDecryptException('AES key 必须是 16 字节');
    if (iv.length != 16) throw const SiteDecryptException('AES iv 必须是 16 字节');
    if (data.isEmpty || data.length % 16 != 0) {
      throw const SiteDecryptException('密文体长度不是 16 的倍数');
    }
    final aes = _Aes128(key);
    final out = Uint8List(data.length);
    var prev = List<int>.from(iv);
    for (var off = 0; off < data.length; off += 16) {
      final block = data.sublist(off, off + 16);
      final dec = aes.decryptBlock(block);
      for (var i = 0; i < 16; i++) {
        out[off + i] = dec[i] ^ prev[i];
      }
      prev = block;
    }
    final pad = out.last;
    if (pad < 1 || pad > 16) {
      throw const SiteDecryptException('AES 解密失败：PKCS7 填充无效（key/iv 不对）');
    }
    for (var i = out.length - pad; i < out.length; i++) {
      if (out[i] != pad) {
        throw const SiteDecryptException('AES 解密失败：PKCS7 填充无效（key/iv 不对）');
      }
    }
    return Uint8List.sublistView(out, 0, out.length - pad);
  }

  /// 解密并去掉 UTF-8 BOM，返回明文串。
  static String decryptToText(String keyMaterial, String encrypted) {
    final bytes = aesCbcDecrypt(keyMaterial, encrypted);
    String text;
    try {
      text = utf8.decode(bytes);
    } catch (_) {
      throw const SiteDecryptException('解密结果不是合法 UTF-8（key 可能不对）');
    }
    return text.startsWith('\uFEFF') ? text.substring(1) : text;
  }

  /// 解密并解析 JSON。
  static dynamic decryptJson(String keyMaterial, String encrypted) {
    final plain = decryptToText(keyMaterial, encrypted);
    try {
      return jsonDecode(plain);
    } catch (_) {
      throw const SiteDecryptException('解密结果不是合法 JSON');
    }
  }

  static List<int> _asciiBytes(String s) {
    final out = <int>[];
    for (final c in s.codeUnits) {
      if (c > 0x7F) return const [];
      out.add(c);
    }
    return out;
  }
}

/// 纯 Dart 的 AES-128 解密（GF(2^8) 上现场生成 S 盒，避免手抄表出错）。
class _Aes128 {
  final List<int> _rk;

  _Aes128(List<int> key16) : _rk = _expand(key16);

  static final List<int> _sbox = _makeSbox();
  static final List<int> _invSbox = _makeInvSbox(_sbox);

  static int _gmul(int a, int b) {
    var p = 0;
    var x = a & 0xFF;
    var y = b & 0xFF;
    for (var i = 0; i < 8; i++) {
      if ((y & 1) != 0) p ^= x;
      final hi = x & 0x80;
      x = (x << 1) & 0xFF;
      if (hi != 0) x ^= 0x1B;
      y >>= 1;
    }
    return p;
  }

  static int _inv(int a) {
    if (a == 0) return 0;
    var r = 1;
    var b = a;
    var e = 254;
    while (e > 0) {
      if ((e & 1) != 0) r = _gmul(r, b);
      b = _gmul(b, b);
      e >>= 1;
    }
    return r;
  }

  static int _rotl8(int x, int s) => ((x << s) | (x >> (8 - s))) & 0xFF;

  static List<int> _makeSbox() {
    final s = List<int>.filled(256, 0);
    for (var i = 0; i < 256; i++) {
      final x = _inv(i);
      s[i] = (x ^ _rotl8(x, 1) ^ _rotl8(x, 2) ^ _rotl8(x, 3) ^ _rotl8(x, 4) ^ 0x63) & 0xFF;
    }
    return s;
  }

  static List<int> _makeInvSbox(List<int> sbox) {
    final inv = List<int>.filled(256, 0);
    for (var i = 0; i < 256; i++) {
      inv[sbox[i]] = i;
    }
    return inv;
  }

  static List<int> _expand(List<int> key) {
    final w = List<int>.filled(176, 0);
    for (var i = 0; i < 16; i++) {
      w[i] = key[i] & 0xFF;
    }
    var rcon = 1;
    for (var i = 16; i < 176; i += 4) {
      var t0 = w[i - 4];
      var t1 = w[i - 3];
      var t2 = w[i - 2];
      var t3 = w[i - 1];
      if (i % 16 == 0) {
        final t = t0;
        t0 = _sbox[t1] ^ rcon;
        t1 = _sbox[t2];
        t2 = _sbox[t3];
        t3 = _sbox[t];
        rcon = _gmul(rcon, 2);
      }
      w[i] = w[i - 16] ^ t0;
      w[i + 1] = w[i - 15] ^ t1;
      w[i + 2] = w[i - 14] ^ t2;
      w[i + 3] = w[i - 13] ^ t3;
    }
    return w;
  }

  List<int> decryptBlock(List<int> input) {
    final st = List.generate(4, (_) => List<int>.filled(4, 0));
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 4; c++) {
        st[r][c] = input[r + 4 * c];
      }
    }

    void addRK(int round) {
      for (var r = 0; r < 4; r++) {
        for (var c = 0; c < 4; c++) {
          st[r][c] ^= _rk[round * 16 + r + 4 * c];
        }
      }
    }

    void invShiftRows() {
      for (var r = 1; r < 4; r++) {
        final row = List<int>.from(st[r]);
        for (var c = 0; c < 4; c++) {
          st[r][(c + r) % 4] = row[c];
        }
      }
    }

    void invSubBytes() {
      for (var r = 0; r < 4; r++) {
        for (var c = 0; c < 4; c++) {
          st[r][c] = _invSbox[st[r][c]];
        }
      }
    }

    void invMixColumns() {
      for (var c = 0; c < 4; c++) {
        final a0 = st[0][c];
        final a1 = st[1][c];
        final a2 = st[2][c];
        final a3 = st[3][c];
        st[0][c] = _gmul(a0, 14) ^ _gmul(a1, 11) ^ _gmul(a2, 13) ^ _gmul(a3, 9);
        st[1][c] = _gmul(a0, 9) ^ _gmul(a1, 14) ^ _gmul(a2, 11) ^ _gmul(a3, 13);
        st[2][c] = _gmul(a0, 13) ^ _gmul(a1, 9) ^ _gmul(a2, 14) ^ _gmul(a3, 11);
        st[3][c] = _gmul(a0, 11) ^ _gmul(a1, 13) ^ _gmul(a2, 9) ^ _gmul(a3, 14);
      }
    }

    addRK(10);
    for (var round = 9; round >= 1; round--) {
      invShiftRows();
      invSubBytes();
      addRK(round);
      invMixColumns();
    }
    invShiftRows();
    invSubBytes();
    addRK(0);

    final out = List<int>.filled(16, 0);
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 4; c++) {
        out[r + 4 * c] = st[r][c];
      }
    }
    return out;
  }
}
