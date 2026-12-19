import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../models.dart';
import 'comic_source.dart';
import 'http.dart';
import 'source_registry.dart';
import 'storage.dart';

typedef DownloadBytesFetcher = Future<List<int>> Function(String url, Map<String, String> headers);

Future<List<int>> _defaultDownloadFetcher(String url, Map<String, String> headers) =>
    httpGetBytes(url, headers: headers, timeout: const Duration(seconds: 30));

/// 下载状态：排队中 / 下载中 / 已完成 / 失败。
enum DownloadState { queued, downloading, done, failed }

/// 一话的离线下载任务（带漫画与章节元数据，断网也能进阅读器）。
class DownloadTask {
  final String id;
  final Comic comic;
  final Chapter chapter;
  final String sourceId;
  final DownloadState state;
  final int donePages;
  final int totalPages;
  final String error;
  final int updatedAt;

  const DownloadTask({
    required this.id,
    required this.comic,
    required this.chapter,
    required this.sourceId,
    this.state = DownloadState.queued,
    this.donePages = 0,
    this.totalPages = 0,
    this.error = '',
    this.updatedAt = 0,
  });

  DownloadTask copyWith({
    DownloadState? state,
    int? donePages,
    int? totalPages,
    String? error,
    int? updatedAt,
  }) =>
      DownloadTask(
        id: id,
        comic: comic,
        chapter: chapter,
        sourceId: sourceId,
        state: state ?? this.state,
        donePages: donePages ?? this.donePages,
        totalPages: totalPages ?? this.totalPages,
        error: error ?? this.error,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  double? get progress {
    if (state == DownloadState.done) return 1;
    if (state != DownloadState.downloading || totalPages <= 0) return null;
    final v = donePages / totalPages;
    return v.clamp(0.0, 1.0);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'comic': comic.toJson(),
        'chapter': chapter.toJson(),
        'sourceId': sourceId,
        'state': state.name,
        'donePages': donePages,
        'totalPages': totalPages,
        'error': error,
        'updatedAt': updatedAt,
      };

  static DownloadTask? fromJson(Map<String, dynamic> o) {
    final id = '${o['id'] ?? ''}'.trim();
    final comicRaw = o['comic'];
    final chapterRaw = o['chapter'];
    if (id.isEmpty || comicRaw is! Map || chapterRaw is! Map) return null;
    final comic = Comic.fromJson(Map<String, dynamic>.from(comicRaw));
    final chapter = Chapter.fromJson(Map<String, dynamic>.from(chapterRaw));
    if (comic.pw.isEmpty || chapter.cid.isEmpty) return null;
    DownloadState st = DownloadState.failed;
    for (final v in DownloadState.values) {
      if (v.name == '${o['state'] ?? ''}') {
        st = v;
        break;
      }
    }
    return DownloadTask(
      id: id,
      comic: comic,
      chapter: chapter,
      sourceId: '${o['sourceId'] ?? ''}',
      state: st,
      donePages: _int(o['donePages']),
      totalPages: _int(o['totalPages']),
      error: '${o['error'] ?? ''}',
      updatedAt: _int(o['updatedAt']),
    );
  }

  static int _int(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v) ?? 0;
    return 0;
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}

/// 离线下载管理器：串行下载队列 + 本地页图目录 + 元数据持久化。
///
/// 文件布局：`<应用文档目录>/downloads/<taskId>/<页码>.img`。
/// taskId = sha1(comic.pw + '|' + chapter.cid)，同一话重复点击不会重复下载。
class DownloadManager extends ChangeNotifier {
  DownloadManager._();

  static final DownloadManager instance = DownloadManager._();

  static const String _kvKey = 'downloads';

  KeyValueStore? _kv;
  Directory? _root;
  DownloadBytesFetcher _fetcher = _defaultDownloadFetcher;

  final Map<String, DownloadTask> _tasks = {};
  final Map<String, ComicSource> _sourceOverride = {};
  final List<String> _queue = [];
  final Set<String> _cancelled = {};
  bool _working = false;
  Completer<void>? _idle;

  bool get isReady => _root != null;
  int get doneCount => _tasks.values.where((t) => t.state == DownloadState.done).length;
  int get activeCount => _tasks.values
      .where((t) => t.state == DownloadState.queued || t.state == DownloadState.downloading)
      .length;

  List<DownloadTask> get tasks {
    final list = _tasks.values.toList();
    int rank(DownloadTask t) => switch (t.state) {
          DownloadState.downloading => 0,
          DownloadState.queued => 1,
          DownloadState.failed => 2,
          DownloadState.done => 3,
        };
    list.sort((a, b) {
      final c = rank(a).compareTo(rank(b));
      if (c != 0) return c;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return list;
  }

  static String taskId(String comicPw, String chapterCid) =>
      sha1.convert(utf8.encode('$comicPw|$chapterCid')).toString();

  String _dirPath(String id) =>
      '${_root!.path}${Platform.pathSeparator}$id';

  Future<void> init(
    KeyValueStore kv,
    Directory documentsRoot, {
    DownloadBytesFetcher? fetcher,
  }) async {
    _kv = kv;
    _fetcher = fetcher ?? _defaultDownloadFetcher;
    _root = Directory('${documentsRoot.path}${Platform.pathSeparator}downloads');
    _tasks.clear();
    _queue.clear();
    _cancelled.clear();
    _sourceOverride.clear();
    _working = false;
    _idle = null;
    await _root!.create(recursive: true);
    try {
      final raw = kv.getString(_kvKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          var changed = false;
          for (final e in decoded.whereType<Map>()) {
            final task = DownloadTask.fromJson(Map<String, dynamic>.from(e));
            if (task == null) continue;
            if (task.state == DownloadState.queued || task.state == DownloadState.downloading) {
              // 上次进程被杀/退出：标记中断，保留已下载的部分文件供重试
              _tasks[task.id] = task.copyWith(
                state: DownloadState.failed,
                error: '下载中断',
                updatedAt: DateTime.now().millisecondsSinceEpoch,
              );
              changed = true;
            } else {
              _tasks[task.id] = task;
            }
          }
          if (changed) _persist();
        }
      }
    } catch (_) {
      _tasks.clear();
    }
    notifyListeners();
  }

  @visibleForTesting
  Future<void> resetForTest() async {
    _kv = null;
    _root = null;
    _fetcher = _defaultDownloadFetcher;
    _tasks.clear();
    _queue.clear();
    _cancelled.clear();
    _sourceOverride.clear();
    _working = false;
    _idle?.complete();
    _idle = null;
    notifyListeners();
  }

  DownloadTask? taskFor(String comicPw, String chapterCid) =>
      _tasks[taskId(comicPw, chapterCid)];

  bool isDone(String comicPw, String chapterCid) =>
      taskFor(comicPw, chapterCid)?.state == DownloadState.done;

  /// 加入下载队列；已完成 / 下载中 / 排队中返回 false，失败任务可重新入队。
  bool enqueue(Comic comic, Chapter chapter, {ComicSource? source}) {
    final root = _root;
    if (root == null) return false;
    final id = taskId(comic.pw, chapter.cid);
    final existing = _tasks[id];
    if (existing != null &&
        (existing.state == DownloadState.done ||
            existing.state == DownloadState.downloading ||
            existing.state == DownloadState.queued)) {
      return false;
    }
    final src = source ?? SourceRegistry.instance.active();
    final dir = Directory(_dirPath(id));
    if (existing != null) {
      // 重试：清掉上次可能不完整的文件
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } catch (_) {}
    }
    _sourceOverride[id] = src;
    _cancelled.remove(id);
    _tasks[id] = DownloadTask(
      id: id,
      comic: comic,
      chapter: chapter,
      sourceId: src.id,
      state: DownloadState.queued,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _queue.add(id);
    _persist();
    notifyListeners();
    // ignore: discarded_futures
    _process();
    return true;
  }

  ComicSource _sourceOf(DownloadTask task) {
    final captured = _sourceOverride[task.id];
    if (captured != null) return captured;
    final entry = SourceRegistry.instance.find(task.sourceId);
    return entry?.source ?? SourceRegistry.instance.active();
  }

  Future<void> _process() async {
    if (_working) return;
    _working = true;
    try {
      while (_queue.isNotEmpty) {
        final id = _queue.removeAt(0);
        final task = _tasks[id];
        if (task == null || task.state != DownloadState.queued) continue;
        await _run(task);
      }
    } finally {
      _working = false;
      final idle = _idle;
      _idle = null;
      if (idle != null && !idle.isCompleted) idle.complete();
    }
  }

  Future<void> _run(DownloadTask initial) async {
    final id = initial.id;
    final root = _root;
    if (root == null) return;
    final dir = Directory(_dirPath(id));
    var task = initial.copyWith(
      state: DownloadState.downloading,
      error: '',
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _put(task);
    try {
      if (_cancelled.contains(id)) throw const _Cancelled();
      final src = _sourceOf(task);
      final pages = await src.pages(task.comic, task.chapter);
      if (_cancelled.contains(id) || !_tasks.containsKey(id)) throw const _Cancelled();
      if (pages.isEmpty) throw const SourceException('这一话没有可下载的页图');
      task = task.copyWith(
        totalPages: pages.length,
        donePages: 0,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      _put(task);
      await dir.create(recursive: true);
      for (var i = 0; i < pages.length; i++) {
        if (_cancelled.contains(id) || !_tasks.containsKey(id)) throw const _Cancelled();
        final url = pages[i].url;
        if (url.isEmpty) throw SourceException('第 ${i + 1} 页没有图片地址');
        final headers = src.imageHeaders(url) ?? const <String, String>{};
        final bytes = await _fetcher(url, headers);
        if (bytes.isEmpty) throw FormatException('第 ${i + 1} 页内容为空');
        if (_cancelled.contains(id) || !_tasks.containsKey(id)) throw const _Cancelled();
        final target = File('${dir.path}${Platform.pathSeparator}$i.img');
        final tmp = File('${target.path}.tmp');
        await tmp.writeAsBytes(bytes, flush: true);
        if (await target.exists()) {
          try {
            await target.delete();
          } catch (_) {}
        }
        await tmp.rename(target.path);
        if (!_tasks.containsKey(id)) throw const _Cancelled();
        task = task.copyWith(
          donePages: i + 1,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        );
        _put(task);
        _persist();
      }
      if (_cancelled.contains(id) || !_tasks.containsKey(id)) throw const _Cancelled();
      task = task.copyWith(
        state: DownloadState.done,
        error: '',
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      _put(task);
      _persist();
    } on _Cancelled {
      // 已删除 / 取消，忽略
    } catch (e) {
      if (_cancelled.contains(id) || !_tasks.containsKey(id)) return;
      final msg = e is SourceException ? e.message : describeError(e);
      task = task.copyWith(
        state: DownloadState.failed,
        error: msg,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      _put(task);
      _persist();
    }
  }

  void _put(DownloadTask task) {
    _tasks[task.id] = task;
    notifyListeners();
  }

  /// 取消 / 删除一话的下载并清理本地页图。
  Future<void> delete(String id) async {
    _cancelled.add(id);
    _queue.remove(id);
    _tasks.remove(id);
    _sourceOverride.remove(id);
    _persist();
    notifyListeners();
    final root = _root;
    if (root != null) {
      try {
        final dir = Directory(_dirPath(id));
        if (await dir.exists()) await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<void> deleteAll() async {
    for (final id in _tasks.keys.toList()) {
      await delete(id);
    }
  }

  /// 该话已下载完成时返回按序排列的本地页图路径，否则返回 null。
  List<String>? localPages(String comicPw, String chapterCid) {
    final root = _root;
    if (root == null) return null;
    final task = taskFor(comicPw, chapterCid);
    if (task == null || task.state != DownloadState.done || task.totalPages <= 0) return null;
    return localPagesOf(task);
  }

  /// 已完成任务对应的本地文件路径列表（缺页返回 null）。
  List<String>? localPagesOf(DownloadTask task) {
    final root = _root;
    if (root == null || task.state != DownloadState.done || task.totalPages <= 0) return null;
    final dir = _dirPath(task.id);
    final out = <String>[];
    for (var i = 0; i < task.totalPages; i++) {
      final path = '$dir${Platform.pathSeparator}$i.img';
      if (!File(path).existsSync()) return null;
      out.add(path);
    }
    return out;
  }

  void _persist() {
    final kv = _kv;
    if (kv == null) return;
    kv.setString(
      _kvKey,
      jsonEncode(_tasks.values.map((t) => t.toJson()).toList()),
    );
  }

  /// 等待当前队列全部处理完（测试 / 退出前用）。
  Future<void> whenIdle() {
    if (!_working && _queue.isEmpty) return Future.value();
    _idle ??= Completer<void>();
    return _idle!.future;
  }
}
