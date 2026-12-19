import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 最简键值存储抽象（单测用内存实现，真机落一个 JSON 文件）。
abstract class KeyValueStore {
  String? getString(String key);
  Future<void> setString(String key, String value);
}

class MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _map = {};

  @override
  String? getString(String key) => _map[key];

  @override
  Future<void> setString(String key, String value) async {
    _map[key] = value;
  }
}

/// 落盘到应用私有目录 `mangaku_kv.json`（写操作 120ms 合并防抖，退出前可 flush）。
class FileKeyValueStore implements KeyValueStore {
  final Map<String, String> _map = {};
  File? _file;
  Timer? _timer;
  bool _dirty = false;

  Future<void> init() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/mangaku_kv.json');
      if (await _file!.exists()) {
        final raw = await _file!.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            _map['$k'] = '$v';
          });
        }
      }
    } catch (_) {
      _file = null;
    }
  }

  @override
  String? getString(String key) => _map[key];

  @override
  Future<void> setString(String key, String value) {
    _map[key] = value;
    _dirty = true;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 120), () {
      flush();
    });
    return Future.value();
  }

  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    final f = _file;
    if (!_dirty || f == null) return;
    _dirty = false;
    try {
      await f.writeAsString(jsonEncode(_map), flush: true);
    } catch (_) {
      // 写盘失败不阻塞界面；下一次写入会重试
    }
  }
}
