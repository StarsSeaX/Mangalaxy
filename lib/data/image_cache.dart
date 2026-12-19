import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'http.dart';

/// 图片字节下载函数（测试可注入假实现）。
typedef BytesFetcher = Future<List<int>> Function(String url, Map<String, String> headers);

Future<List<int>> _defaultBytesFetcher(String url, Map<String, String> headers) =>
    httpGetBytes(url, headers: headers);

/// 图片磁盘缓存：封面、页图统一先落盘再显示，重复浏览 / 再次阅读不再走网络。
///
/// 目录里按 URL 的 SHA-1 存成 `<key>.img`，总容量超过上限时按最近使用时间淘汰最旧的。
class ImageCacheManager extends ChangeNotifier {
  ImageCacheManager._();

  static final ImageCacheManager instance = ImageCacheManager._();

  static const int defaultMaxBytes = 256 * 1024 * 1024;

  Directory? _dir;
  BytesFetcher _fetcher = _defaultBytesFetcher;
  int _maxBytes = defaultMaxBytes;

  /// key → 大小 / 最近使用时间；Map 顺序即 LRU 顺序（最旧在前）。
  final Map<String, _CacheEntry> _entries = {};
  final Map<String, Future<File>> _inflight = {};
  int _totalBytes = 0;
  int _epoch = 0;
  Timer? _notifyTimer;
  int _lastNotifiedEpoch = -1;

  bool get isReady => _dir != null;
  int get totalBytes => _totalBytes;
  int get fileCount => _entries.length;
  int get epoch => _epoch;
  int get maxBytes => _maxBytes;

  static String keyFor(String url) => sha1.convert(utf8.encode(url)).toString();

  String _pathOf(Directory dir, String key) =>
      '${dir.path}${Platform.pathSeparator}$key.img';

  Future<void> init(
    Directory dir, {
    BytesFetcher? fetcher,
    int maxBytes = defaultMaxBytes,
  }) async {
    _dir = dir;
    if (fetcher != null) _fetcher = fetcher;
    _maxBytes = maxBytes;
    _entries.clear();
    _inflight.clear();
    _totalBytes = 0;
    _epoch++;
    await dir.create(recursive: true);
    final found = <MapEntry<String, _CacheEntry>>[];
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isEmpty ? '' : entity.uri.pathSegments.last;
        if (!name.endsWith('.img')) continue;
        final key = name.substring(0, name.length - 4);
        try {
          final st = await entity.stat();
          if (st.size <= 0) {
            await entity.delete();
            continue;
          }
          found.add(MapEntry(key, _CacheEntry(st.size, st.modified.millisecondsSinceEpoch)));
        } catch (_) {
          // 读不到的文件忽略
        }
      }
    } catch (_) {
      // 缓存目录不可读时当空缓存
    }
    found.sort((a, b) => a.value.at.compareTo(b.value.at));
    for (final e in found) {
      _entries[e.key] = e.value;
      _totalBytes += e.value.size;
    }
    notifyListeners();
  }

  @visibleForTesting
  Future<void> resetForTest() async {
    _notifyTimer?.cancel();
    _notifyTimer = null;
    _dir = null;
    _entries.clear();
    _inflight.clear();
    _totalBytes = 0;
    _maxBytes = defaultMaxBytes;
    _fetcher = _defaultBytesFetcher;
    _epoch++;
  }

  /// 同步查已缓存的本地文件（命中时立即返回，避免列表闪烁）。
  File? syncFile(String url) {
    final dir = _dir;
    if (dir == null || url.isEmpty) return null;
    final key = keyFor(url);
    final entry = _entries[key];
    if (entry == null) return null;
    final file = File(_pathOf(dir, key));
    if (!file.existsSync()) {
      _entries.remove(key);
      _totalBytes -= entry.size;
      if (_totalBytes < 0) _totalBytes = 0;
      return null;
    }
    // 移到 LRU 末尾
    _entries.remove(key);
    _entries[key] = _CacheEntry(entry.size, DateTime.now().millisecondsSinceEpoch);
    return file;
  }

  /// 取图片文件：已缓存直接返回；否则下载后落盘再返回。
  Future<File> fileFor(String url, {Map<String, String> headers = const {}}) async {
    final dir = _dir;
    if (dir == null) throw StateError('缓存目录尚未初始化');
    if (url.isEmpty) throw const FormatException('图片地址为空');
    final cached = syncFile(url);
    if (cached != null) return cached;
    final key = keyFor(url);
    final pending = _inflight[key];
    if (pending != null) return pending;
    final future = _download(dir, key, url, headers);
    _inflight[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inflight[key], future)) _inflight.remove(key);
    }
  }

  Future<File> _download(
    Directory dir,
    String key,
    String url,
    Map<String, String> headers,
  ) async {
    final epochAtStart = _epoch;
    final bytes = await _fetcher(url, headers);
    if (bytes.isEmpty) throw const FormatException('图片内容为空');
    await dir.create(recursive: true);
    final target = File(_pathOf(dir, key));
    final tmp = File('${target.path}.tmp-${DateTime.now().microsecondsSinceEpoch}');
    await tmp.writeAsBytes(bytes, flush: true);
    if (await target.exists()) {
      try {
        await target.delete();
      } catch (_) {}
    }
    await tmp.rename(target.path);
    if (epochAtStart != _epoch) {
      // 下载途中缓存被清空：文件可继续用于当前显示，但不写回索引
      return target;
    }
    final size = bytes.length;
    final before = _entries.remove(key);
    if (before != null) _totalBytes -= before.size;
    _entries[key] = _CacheEntry(size, DateTime.now().millisecondsSinceEpoch);
    _totalBytes += size;
    await _evict(dir);
    _scheduleNotify();
    return target;
  }

  Future<void> _evict(Directory dir) async {
    while (_totalBytes > _maxBytes && _entries.length > 1) {
      final oldestKey = _entries.keys.first;
      final removed = _entries.remove(oldestKey);
      if (removed == null) break;
      _totalBytes -= removed.size;
      try {
        final f = File(_pathOf(dir, oldestKey));
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    if (_totalBytes < 0) _totalBytes = 0;
  }

  void _scheduleNotify() {
    if (_notifyTimer != null) return;
    _notifyTimer = Timer(const Duration(milliseconds: 450), () {
      _notifyTimer = null;
      if (_lastNotifiedEpoch == _epoch && _entries.isEmpty) return;
      _lastNotifiedEpoch = _epoch;
      notifyListeners();
    });
  }

  /// 清空全部图片缓存（同时通知界面刷新统计）。
  Future<void> clear() async {
    final dir = _dir;
    _epoch++;
    _entries.clear();
    _totalBytes = 0;
    if (dir != null) {
      try {
        if (await dir.exists()) await dir.delete(recursive: true);
      } catch (_) {}
      try {
        await dir.create(recursive: true);
      } catch (_) {}
    }
    notifyListeners();
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(kb < 10 ? 1 : 0)} KB';
    final mb = kb / 1024;
    if (mb < 1024) return '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB';
    final gb = mb / 1024;
    return '${gb.toStringAsFixed(2)} GB';
  }
}

class _CacheEntry {
  final int size;
  final int at;

  const _CacheEntry(this.size, this.at);
}
