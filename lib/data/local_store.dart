import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models.dart';
import 'reader_prefs.dart';
import 'storage.dart';

/// 极简本地存储：书架 + 阅读进度 + 显示设置 + 主题 + 搜索历史 + 浏览历史。
class LocalStore extends ChangeNotifier {
  LocalStore(this._kv, {bool autoLoad = true}) {
    if (autoLoad) _load();
  }

  final KeyValueStore _kv;

  static const _keyShelf = 'shelf';
  static const _keyProgress = 'progress';
  static const _keyDark = 'dark';
  static const _keyRtl = 'rtl';
  static const _keyTheme = 'theme';
  static const _keyReaderPrefs = 'reader_prefs';
  static const _keyShelfView = 'shelfView';
  static const _keySearchHistory = 'search_history';
  static const _keyRecentHistory = 'recent_history';
  static const _keyBookmarks = 'bookmarks';
  static const _keyUpdateSkip = 'update_skip_version';

  static const int searchHistoryLimit = 12;
  static const int recentHistoryLimit = 100;

  /// 进度存储键里的来源分隔符：`<sourceId>\u0001<pw>`；旧数据没有分隔符。
  static const String _sep = '\u0001';
  static String _progressKeyOf(String pw, String sourceId) =>
      sourceId.isEmpty ? pw : '$sourceId$_sep$pw';

  /// 浅色系主题 id（其余按深色处理）。
  static const Set<String> lightThemeIds = {
    'light',
    'pureWhite',
    'warmLight',
    'lightOrange',
    'softGreen',
    'bluePink',
    'lightBlueGreen',
  };

  List<Comic> _shelf = [];
  Map<String, Progress> _progress = {};
  bool _dark = true;
  String _themeId = 'dark';
  ReaderPrefs _readerPrefs = const ReaderPrefs();
  List<String> _searchHistory = [];
  List<RecentEntry> _recent = [];
  List<Bookmark> _bookmarks = [];
  int _bookmarkSeq = 0;
  String _updateSkipVersion = '';

  /// 书架视图：shelf（3D 书架）/ grid（网格）/ list（列表）。
  String _shelfView = 'shelf';

  void _load() {
    try {
      final raw = _kv.getString(_keyShelf);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _shelf = decoded
              .whereType<Map>()
              .map((e) => Comic.fromJson(Map<String, dynamic>.from(e)))
              .where((c) => c.pw.isNotEmpty)
              .toList();
        }
      }
    } catch (_) {
      _shelf = [];
    }
    try {
      final raw = _kv.getString(_keyProgress);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final out = <String, Progress>{};
          decoded.forEach((pw, v) {
            if (v is! Map) return;
            final cid = '${v['cid'] ?? ''}';
            final page = v['page'];
            if (cid.isEmpty || page is! int) return;
            final at = v['at'];
            out['$pw'] = Progress(
              cid: cid,
              page: page,
              chapterName: '${v['chapterName'] ?? ''}',
              updatedAt: at is int ? at : 0,
            );
          });
          _progress = out;
        }
      }
    } catch (_) {
      _progress = {};
    }
    _dark = _kv.getString(_keyDark) != 'false';
    final storedTheme = _kv.getString(_keyTheme);
    _themeId = (storedTheme != null && storedTheme.isNotEmpty)
        ? storedTheme
        : (_dark ? 'dark' : 'light');
    _dark = !lightThemeIds.contains(_themeId);
    try {
      final raw = _kv.getString(_keyReaderPrefs);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _readerPrefs = ReaderPrefs.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      } else {
        // 兼容旧版「右→左阅读」开关（默认开启）
        final rtl = _kv.getString(_keyRtl) != 'false';
        _readerPrefs = ReaderPrefs(
          readingDirection: rtl
              ? ReaderReadingDirection.rightToLeft
              : ReaderReadingDirection.leftToRight,
        );
      }
    } catch (_) {
      _readerPrefs = const ReaderPrefs();
    }
    _updateSkipVersion = _kv.getString(_keyUpdateSkip) ?? '';
    final view = _kv.getString(_keyShelfView);
    _shelfView = (view == 'grid' || view == 'list' || view == 'shelf')
        ? view!
        : 'shelf';
    try {
      final raw = _kv.getString(_keySearchHistory);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _searchHistory = decoded
              .map((e) => '$e'.trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .take(searchHistoryLimit)
              .toList();
        }
      }
    } catch (_) {
      _searchHistory = [];
    }
    try {
      final raw = _kv.getString(_keyRecentHistory);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final out = <RecentEntry>[];
          final seen = <String>{};
          for (final rawItem in decoded) {
            final entry = RecentEntry.fromJson(rawItem);
            if (entry == null) continue;
            if (!seen.add(entry.comic.pw)) continue;
            out.add(entry);
            if (out.length >= recentHistoryLimit) break;
          }
          _recent = out;
        }
      }
    } catch (_) {
      _recent = [];
    }
    try {
      final raw = _kv.getString(_keyBookmarks);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final out = <Bookmark>[];
          final seen = <String>{};
          for (final rawItem in decoded) {
            final b = Bookmark.fromJson(rawItem);
            if (b == null) continue;
            var id = b.id;
            if (!seen.add(id)) {
              id = '$id-${out.length}';
              seen.add(id);
            }
            out.add(
              id == b.id
                  ? b
                  : Bookmark(
                      id: id,
                      name: b.name,
                      comic: b.comic,
                      chapter: b.chapter,
                      page: b.page,
                      createdAt: b.createdAt,
                    ),
            );
          }
          _bookmarks = out;
        }
      }
    } catch (_) {
      _bookmarks = [];
    }
  }

  /// 测试用：重新从存储读取。
  void reload() {
    _load();
    notifyListeners();
  }

  List<Comic> get shelf => List.unmodifiable(_shelf);

  bool get dark => _dark;

  /// 兼容旧代码：切深色等价于切到默认深色主题，切浅色等价于默认浅色主题。
  set dark(bool v) {
    final next = v ? 'dark' : 'light';
    if (_themeId == next) return;
    _themeId = next;
    _dark = v;
    _kv.setString(_keyTheme, _themeId);
    _kv.setString(_keyDark, '$_dark');
    notifyListeners();
  }

  String get themeId => _themeId;
  set themeId(String v) {
    if (v.isEmpty || _themeId == v) return;
    _themeId = v;
    _dark = !lightThemeIds.contains(v);
    _kv.setString(_keyTheme, v);
    _kv.setString(_keyDark, '$_dark');
    notifyListeners();
  }

  ReaderPrefs get readerPrefs => _readerPrefs;

  /// 修改任意一项阅读设置并立即落盘（自动保存，不需要点确认）。
  void updateReaderPrefs(ReaderPrefs Function(ReaderPrefs) change) {
    final next = change(_readerPrefs);
    _readerPrefs = next;
    _kv.setString(_keyReaderPrefs, jsonEncode(next.toJson()));
    notifyListeners();
  }

  /// 兼容旧接口：右→左阅读 = 阅读方向为从右到左。
  bool get rtl =>
      _readerPrefs.readingDirection == ReaderReadingDirection.rightToLeft;
  set rtl(bool v) {
    final dir = v
        ? ReaderReadingDirection.rightToLeft
        : ReaderReadingDirection.leftToRight;
    if (_readerPrefs.readingDirection == dir) return;
    updateReaderPrefs((p) => p.copyWith(readingDirection: dir));
  }

  /// 用户选择「不再提醒此版本」的版本号；有更新的版本时仍会提示。
  String get updateSkipVersion => _updateSkipVersion;
  set updateSkipVersion(String v) {
    if (_updateSkipVersion == v) return;
    _updateSkipVersion = v;
    _kv.setString(_keyUpdateSkip, v);
    notifyListeners();
  }

  String get shelfView => _shelfView;
  set shelfView(String v) {
    if (v != 'grid' && v != 'list' && v != 'shelf') return;
    if (_shelfView == v) return;
    _shelfView = v;
    _kv.setString(_keyShelfView, v);
    notifyListeners();
  }

  bool inShelf(String pw, {String sourceId = ''}) => _shelf.any(
    (c) =>
        c.pw == pw &&
        (sourceId.isEmpty || c.sourceId.isEmpty || c.sourceId == sourceId),
  );

  /// 把旧版没有来源标记的书架 / 历史 / 进度归到当前数据源（启动时调用一次）。
  void migrateLegacySources(String activeId, {String sourceName = ''}) {
    if (activeId.isEmpty) return;
    var changed = false;
    for (var i = 0; i < _shelf.length; i++) {
      final c = _shelf[i];
      if (c.sourceId.isEmpty) {
        _shelf[i] = c.withSource(
          activeId,
          sourceName: c.sourceName.isEmpty ? sourceName : c.sourceName,
        );
        changed = true;
      }
    }
    final next = <String, Progress>{};
    _progress.forEach((k, v) {
      if (k.contains(_sep)) {
        next[k] = v;
      } else {
        next[_progressKeyOf(k, activeId)] = v;
        changed = true;
      }
    });
    if (changed) _progress = next;
    for (var i = 0; i < _recent.length; i++) {
      final e = _recent[i];
      if (e.comic.sourceId.isEmpty) {
        _recent[i] = RecentEntry(
          comic: e.comic.withSource(
            activeId,
            sourceName: e.comic.sourceName.isEmpty
                ? sourceName
                : e.comic.sourceName,
          ),
          chapter: e.chapter,
          page: e.page,
          updatedAt: e.updatedAt,
        );
        changed = true;
      }
    }
    for (var i = 0; i < _bookmarks.length; i++) {
      final b = _bookmarks[i];
      if (b.comic.sourceId.isNotEmpty) continue;
      final nextComic = b.comic.withSource(
        activeId,
        sourceName: b.comic.sourceName.isEmpty
            ? sourceName
            : b.comic.sourceName,
      );
      _bookmarks[i] = Bookmark(
        id: b.id,
        name: b.name,
        comic: nextComic,
        chapter: b.chapter,
        page: b.page,
        createdAt: b.createdAt,
      );
      changed = true;
    }
    if (changed) {
      _saveShelf();
      _saveProgress();
      _saveRecent();
      _saveBookmarks();
      notifyListeners();
    }
  }

  List<String> get searchHistory => List.unmodifiable(_searchHistory);

  /// 记录搜索词：去重后最近的在最前，最多保留 [searchHistoryLimit] 条。
  void addSearchHistory(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    _searchHistory.removeWhere((e) => e == q);
    _searchHistory.insert(0, q);
    if (_searchHistory.length > searchHistoryLimit) {
      _searchHistory = _searchHistory.sublist(0, searchHistoryLimit);
    }
    _saveSearchHistory();
    notifyListeners();
  }

  void removeSearchHistory(String query) {
    final before = _searchHistory.length;
    _searchHistory.removeWhere((e) => e == query);
    if (_searchHistory.length == before) return;
    _saveSearchHistory();
    notifyListeners();
  }

  void clearSearchHistory() {
    if (_searchHistory.isEmpty) return;
    _searchHistory = [];
    _saveSearchHistory();
    notifyListeners();
  }

  void _saveSearchHistory() {
    _kv.setString(_keySearchHistory, jsonEncode(_searchHistory));
  }

  // ---------------------------------------------------------------- 浏览历史

  List<RecentEntry> get recent => List.unmodifiable(_recent);

  /// 两条记录是否同一部作品：两边都有来源时要求来源也相同，否则按 pw 兼容旧数据。
  static bool _sameComic(Comic a, String pw, String sourceId) {
    if (a.pw != pw) return false;
    if (a.sourceId.isEmpty || sourceId.isEmpty) return true;
    return a.sourceId == sourceId;
  }

  RecentEntry? recentOf(String pw, {String sourceId = ''}) {
    for (final e in _recent) {
      if (_sameComic(e.comic, pw, sourceId)) return e;
    }
    return null;
  }

  /// 只在阅读器真正加载出内容后调用：记录/更新最近阅读，去重并保持最前，最多 100 本。
  void recordRecent(Comic comic, Chapter chapter, int page) {
    if (comic.pw.isEmpty) return;
    _recent.removeWhere((e) => _sameComic(e.comic, comic.pw, comic.sourceId));
    _recent.insert(
      0,
      RecentEntry(
        comic: comic,
        chapter: chapter,
        page: page < 0 ? 0 : page,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    if (_recent.length > recentHistoryLimit) {
      _recent = _recent.sublist(0, recentHistoryLimit);
    }
    _saveRecent();
    notifyListeners();
  }

  void removeRecent(String pw, {String sourceId = ''}) {
    final before = _recent.length;
    _recent.removeWhere((e) => _sameComic(e.comic, pw, sourceId));
    if (_recent.length == before) return;
    _saveRecent();
    notifyListeners();
  }

  void clearRecent() {
    if (_recent.isEmpty) return;
    _recent = [];
    _saveRecent();
    notifyListeners();
  }

  void _saveRecent() {
    _kv.setString(
      _keyRecentHistory,
      jsonEncode(_recent.map((e) => e.toJson()).toList()),
    );
  }

  // ---------------------------------------------------------------- 书签

  /// 全部书签，最新的在最前。
  List<Bookmark> get bookmarks => List.unmodifiable(_bookmarks);

  /// 新增一条书签（新的排在最前），返回写入后的书签。
  Bookmark addBookmark({
    required String name,
    required Comic comic,
    required Chapter chapter,
    required int page,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final trimmed = name.trim();
    final b = Bookmark(
      id: '$now-${_bookmarkSeq++}',
      name: trimmed.isEmpty
          ? (chapter.name.isEmpty ? '书签' : chapter.name)
          : trimmed,
      comic: comic,
      chapter: chapter,
      page: page < 0 ? 0 : page,
      createdAt: now,
    );
    _bookmarks.insert(0, b);
    _saveBookmarks();
    notifyListeners();
    return b;
  }

  void removeBookmark(String id) {
    final before = _bookmarks.length;
    _bookmarks.removeWhere((b) => b.id == id);
    if (_bookmarks.length == before) return;
    _saveBookmarks();
    notifyListeners();
  }

  void _saveBookmarks() {
    _kv.setString(
      _keyBookmarks,
      jsonEncode(_bookmarks.map((b) => b.toJson()).toList()),
    );
  }

  /// @return true 表示加入，false 表示移出
  bool toggleShelf(Comic c) {
    var i = _shelf.indexWhere((x) => x.pw == c.pw && x.sourceId == c.sourceId);
    if (i < 0) {
      i = _shelf.indexWhere(
        (x) => x.pw == c.pw && (x.sourceId.isEmpty || c.sourceId.isEmpty),
      );
    }
    final bool added;
    if (i >= 0) {
      _shelf.removeAt(i);
      added = false;
    } else {
      // 以加入书架这一刻的最新话为基准：之后出现更新的章节才会提示「有新章节」。
      final entry = c.hasLatestChapter
          ? c.withAddedLatest(
              cid: c.latestChapterCid,
              chapterName: c.latestChapterName,
            )
          : c;
      _shelf.insert(0, entry);
      added = true;
    }
    _saveShelf();
    notifyListeners();
    return added;
  }

  void removeFromShelf(String pw, {String sourceId = ''}) {
    final before = _shelf.length;
    _shelf.removeWhere(
      (c) =>
          c.pw == pw &&
          (sourceId.isEmpty || c.sourceId.isEmpty || c.sourceId == sourceId),
    );
    if (_shelf.length == before) return;
    _saveShelf();
    notifyListeners();
  }

  /// 用较新的作品快照（详情里的状态 / 简介 / 标签等）更新书架里的同一条记录。
  /// 空字段不覆盖已有值；内容没变化返回 false 且不触发通知。
  bool updateShelfComic(Comic updated) {
    var i = _shelf.indexWhere(
      (x) => x.pw == updated.pw && x.sourceId == updated.sourceId,
    );
    if (i < 0) {
      i = _shelf.indexWhere(
        (x) =>
            x.pw == updated.pw &&
            (x.sourceId.isEmpty || updated.sourceId.isEmpty),
      );
    }
    if (i < 0) return false;
    final old = _shelf[i];
    final merged = Comic(
      pw: old.pw,
      name: updated.name.isNotEmpty ? updated.name : old.name,
      cover: updated.cover.isNotEmpty ? updated.cover : old.cover,
      author: updated.author.isNotEmpty ? updated.author : old.author,
      sourceId: old.sourceId.isNotEmpty ? old.sourceId : updated.sourceId,
      sourceName: old.sourceName.isNotEmpty
          ? old.sourceName
          : updated.sourceName,
      authorKeys: updated.authorKeys.isNotEmpty
          ? updated.authorKeys
          : old.authorKeys,
      popular: updated.popular > 0 ? updated.popular : old.popular,
      brief: updated.brief.isNotEmpty ? updated.brief : old.brief,
      status: normalizeStatusText(
        updated.status.isNotEmpty ? updated.status : old.status,
      ),
      tags: updated.tags.isNotEmpty ? updated.tags : old.tags,
      year: updated.year > 0 ? updated.year : old.year,
      latestChapterCid: updated.hasLatestChapter
          ? updated.latestChapterCid
          : old.latestChapterCid,
      latestChapterName: updated.hasLatestChapter
          ? updated.latestChapterName
          : old.latestChapterName,
      // 基准一经写入不再变化；旧数据没有基准时用此前记录过的最新话（或本次最新话）补上，
      // 避免刚升级就把已有的「最新话」误报成新章节。
      addedLatestCid: old.hasAddedLatest
          ? old.addedLatestCid
          : (updated.hasAddedLatest
                ? updated.addedLatestCid
                : (old.latestChapterCid.isNotEmpty
                      ? old.latestChapterCid
                      : (updated.hasLatestChapter
                            ? updated.latestChapterCid
                            : ''))),
      addedLatestName: old.hasAddedLatest
          ? old.addedLatestName
          : (updated.hasAddedLatest
                ? updated.addedLatestName
                : (old.latestChapterName.isNotEmpty
                      ? old.latestChapterName
                      : (updated.hasLatestChapter
                            ? updated.latestChapterName
                            : ''))),
    );
    if (_sameComicSnapshot(old, merged)) return false;
    _shelf[i] = merged;
    _saveShelf();
    notifyListeners();
    return true;
  }

  static bool _sameComicSnapshot(Comic a, Comic b) =>
      a.pw == b.pw &&
      a.name == b.name &&
      a.cover == b.cover &&
      a.author == b.author &&
      a.sourceId == b.sourceId &&
      a.sourceName == b.sourceName &&
      a.popular == b.popular &&
      a.brief == b.brief &&
      a.status == b.status &&
      a.year == b.year &&
      a.authorKeys.join('\u0001') == b.authorKeys.join('\u0001') &&
      a.tags.join('\u0001') == b.tags.join('\u0001') &&
      a.latestChapterCid == b.latestChapterCid &&
      a.latestChapterName == b.latestChapterName &&
      a.addedLatestCid == b.addedLatestCid &&
      a.addedLatestName == b.addedLatestName;

  /// 把书架 / 历史 / 进度里属于 [from] 的记录迁移到 [to]（换源或重新关联数据源时用）。
  /// 返回是否真的改动了数据。
  bool migrateComic(Comic from, Comic to) {
    if (to.pw.isEmpty || to.sourceId.isEmpty) return false;
    var changed = false;

    var i = _shelf.indexWhere(
      (x) => x.pw == from.pw && x.sourceId == from.sourceId,
    );
    if (i < 0) {
      i = _shelf.indexWhere(
        (x) => x.pw == from.pw && (x.sourceId.isEmpty || from.sourceId.isEmpty),
      );
    }
    if (i >= 0) {
      // 换源后目录/最新话快照会随详情重新同步；这里先沿用旧快照避免闪一下丢失。
      final old = _shelf[i];
      var migrated = to.hasLatestChapter
          ? to
          : to.withLatestChapter(
              cid: old.latestChapterCid,
              chapterName: old.latestChapterName,
            );
      if (!migrated.hasAddedLatest && old.hasAddedLatest) {
        migrated = migrated.withAddedLatest(
          cid: old.addedLatestCid,
          chapterName: old.addedLatestName,
        );
      }
      _shelf[i] = migrated;
      changed = true;
    }

    final oldKey = _progressKeyOf(from.pw, from.sourceId);
    Progress? oldP = _progress.remove(oldKey);
    if (oldP == null && from.sourceId.isNotEmpty) {
      oldP = _progress.remove(from.pw);
    }
    if (oldP == null && oldKey != from.pw) oldP = _progress.remove(from.pw);
    if (oldP != null) {
      _progress[_progressKeyOf(to.pw, to.sourceId)] = oldP;
      changed = true;
    }

    final nextRecent = <RecentEntry>[];
    var recentChanged = false;
    for (final e in _recent) {
      if (!_sameComic(e.comic, from.pw, from.sourceId)) {
        nextRecent.add(e);
        continue;
      }
      nextRecent.add(
        RecentEntry(
          comic: to,
          chapter: Chapter(
            cid: '',
            name: e.chapter.name,
            volume: e.chapter.volume,
            number: e.chapter.number,
            lang: e.chapter.lang,
            pages: e.chapter.pages,
          ),
          page: e.page,
          updatedAt: e.updatedAt,
        ),
      );
      recentChanged = true;
    }
    if (recentChanged) {
      // 迁移后可能与新源已有历史重复：同一来源 + pw 只保留最新一条
      final seen = <String>{};
      final dedup = <RecentEntry>[];
      for (final e in nextRecent) {
        if (!seen.add('${e.comic.sourceId}\u0001${e.comic.pw}')) continue;
        dedup.add(e);
      }
      _recent = dedup;
      changed = true;
    }

    var bookmarkChanged = false;
    for (var j = 0; j < _bookmarks.length; j++) {
      final b = _bookmarks[j];
      if (!_sameComic(b.comic, from.pw, from.sourceId)) continue;
      _bookmarks[j] = Bookmark(
        id: b.id,
        name: b.name,
        comic: to,
        chapter: b.chapter,
        page: b.page,
        createdAt: b.createdAt,
      );
      bookmarkChanged = true;
    }
    if (bookmarkChanged) {
      _saveBookmarks();
      changed = true;
    }

    if (changed) {
      _saveShelf();
      _saveProgress();
      _saveRecent();
      notifyListeners();
    }
    return changed;
  }

  void saveProgress(
    String pw, {
    String sourceId = '',
    required String cid,
    required String chapterName,
    required int page,
    Comic? comic,
  }) {
    final key = _progressKeyOf(pw, sourceId);
    _progress[key] = Progress(
      cid: cid,
      page: page,
      chapterName: chapterName,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    if (sourceId.isNotEmpty) {
      // 旧版无来源键不再保留，避免别的数据源读到同一 pw 的旧进度
      _progress.remove(pw);
    }
    _saveProgress();
    if (comic != null) {
      recordRecent(comic, Chapter(cid: cid, name: chapterName), page);
    } else {
      // 没有漫画快照时也要通知界面（书架进度 / 有新章节状态依赖它刷新）
      notifyListeners();
    }
  }

  Progress? progress(String pw, {String sourceId = ''}) {
    final hit = _progress[_progressKeyOf(pw, sourceId)];
    if (hit != null) return hit;
    // 兼容旧版：迁移前保存的进度只按 pw 存
    if (sourceId.isNotEmpty) return _progress[pw];
    return null;
  }

  void _saveShelf() {
    _kv.setString(
      _keyShelf,
      jsonEncode(_shelf.map((c) => c.toJson()).toList()),
    );
  }

  void _saveProgress() {
    _kv.setString(
      _keyProgress,
      jsonEncode(
        _progress.map(
          (k, v) => MapEntry(k, {
            'cid': v.cid,
            'page': v.page,
            'chapterName': v.chapterName,
            'at': v.updatedAt,
          }),
        ),
      ),
    );
  }
}
