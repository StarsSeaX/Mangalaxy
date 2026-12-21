/// 与具体站点无关的模型。界面层只认这些类型，换源不需要改任何 UI 代码。
library;

class Comic {
  /// 源内唯一 id。MangaDex 是 UUID，其它源可能是 path_word 之类。
  final String pw;
  final String name;
  final String cover;
  final String author;

  /// 收藏 / 浏览时所在的源 id 与名称快照。空表示旧数据（按当前数据源处理）。
  final String sourceId;
  final String sourceName;

  /// 与 [author]（按 ` / ` 分隔）一一对应的源内作者标识（拷贝 v3 的 path_word），
  /// 用于详情页点作者名精确搜索该作者的全部作品；未知时为空。
  final List<String> authorKeys;

  /// 追读人数（拷贝接口的 popular）；其它源没有就是 0。
  final int popular;
  final String brief;
  final String status;
  final List<String> tags;
  final int year;

  /// 最近一次刷新目录时看到的最新话 id / 名称。
  final String latestChapterCid;
  final String latestChapterName;

  /// 加入书架时的最新话快照（基准）：之后出现更新的章节才算「有新章节」。
  final String addedLatestCid;
  final String addedLatestName;

  const Comic({
    required this.pw,
    required this.name,
    this.cover = '',
    this.author = '',
    this.sourceId = '',
    this.sourceName = '',
    this.authorKeys = const [],
    this.popular = 0,
    this.brief = '',
    this.status = '',
    this.tags = const [],
    this.year = 0,
    this.latestChapterCid = '',
    this.latestChapterName = '',
    this.addedLatestCid = '',
    this.addedLatestName = '',
  });

  /// 是否已知最新话（至少记录了章节 id 或名称）。
  bool get hasLatestChapter =>
      latestChapterCid.isNotEmpty || latestChapterName.isNotEmpty;

  /// 是否已记录加入书架时的最新话基准。
  bool get hasAddedLatest =>
      addedLatestCid.isNotEmpty || addedLatestName.isNotEmpty;

  /// 加入书架后是否出现比基准更新的章节（兼容章节 id 变化：id 或名称任一相同视为同一话）。
  bool get hasNewChapterSinceAdded {
    if (!hasLatestChapter || !hasAddedLatest) return false;
    final sameCid =
        addedLatestCid.isNotEmpty && addedLatestCid == latestChapterCid;
    final sameName =
        addedLatestName.isNotEmpty && addedLatestName == latestChapterName;
    return !(sameCid || sameName);
  }

  /// 阅读进度是否已经停在最新话（章节 id 一致；数据源迁移后按章节名兜底）。
  bool isLatestChapterRead(Progress? p) {
    if (p == null) return false;
    if (latestChapterCid.isNotEmpty && p.cid == latestChapterCid) return true;
    if (latestChapterName.isNotEmpty && p.chapterName == latestChapterName) {
      return true;
    }
    return false;
  }

  /// 是否有新章节：加入书架后出现更新的最新章节，且用户还没读到最新话；
  /// 读过最新话后自动消失。
  bool hasNewChapters(Progress? p) =>
      hasNewChapterSinceAdded && !isLatestChapterRead(p);

  /// 记录最新话快照（内容不变时返回自身，避免无意义的书架写盘）。
  Comic withLatestChapter({required String cid, required String chapterName}) {
    if (latestChapterCid == cid && latestChapterName == chapterName) {
      return this;
    }
    return Comic(
      pw: pw,
      name: name,
      cover: cover,
      author: author,
      sourceId: sourceId,
      sourceName: sourceName,
      authorKeys: authorKeys,
      popular: popular,
      brief: brief,
      status: status,
      tags: tags,
      year: year,
      latestChapterCid: cid,
      latestChapterName: chapterName,
      addedLatestCid: addedLatestCid,
      addedLatestName: addedLatestName,
    );
  }

  /// 记录加入书架时（或首次同步时）的最新话基准。
  Comic withAddedLatest({required String cid, required String chapterName}) {
    if (addedLatestCid == cid && addedLatestName == chapterName) return this;
    return Comic(
      pw: pw,
      name: name,
      cover: cover,
      author: author,
      sourceId: sourceId,
      sourceName: sourceName,
      authorKeys: authorKeys,
      popular: popular,
      brief: brief,
      status: status,
      tags: tags,
      year: year,
      latestChapterCid: latestChapterCid,
      latestChapterName: latestChapterName,
      addedLatestCid: cid,
      addedLatestName: chapterName,
    );
  }

  /// 把详情补充信息（状态 / 简介 / 标签）合并进当前快照；详情缺的字段沿用已有值。
  Comic withDetail(ComicDetail d) {
    if (d.isEmpty) return this;
    return Comic(
      pw: pw,
      name: name,
      cover: cover,
      author: author,
      sourceId: sourceId,
      sourceName: sourceName,
      authorKeys: authorKeys,
      popular: popular,
      brief: d.brief.isNotEmpty ? d.brief : brief,
      status: d.status.isNotEmpty ? normalizeStatusText(d.status) : status,
      tags: d.tags.isNotEmpty ? d.tags : tags,
      year: year,
      latestChapterCid: latestChapterCid,
      latestChapterName: latestChapterName,
      addedLatestCid: addedLatestCid,
      addedLatestName: addedLatestName,
    );
  }

  /// 复制一份并绑定数据源（书架 / 浏览历史用）。
  Comic withSource(String sourceId, {String sourceName = ''}) => Comic(
    pw: pw,
    name: name,
    cover: cover,
    author: author,
    sourceId: sourceId,
    sourceName: sourceName,
    authorKeys: authorKeys,
    popular: popular,
    brief: brief,
    status: status,
    tags: tags,
    year: year,
    latestChapterCid: latestChapterCid,
    latestChapterName: latestChapterName,
    addedLatestCid: addedLatestCid,
    addedLatestName: addedLatestName,
  );

  Map<String, dynamic> toJson() => {
    'pw': pw,
    'name': name,
    'cover': cover,
    'author': author,
    'sourceId': sourceId,
    'sourceName': sourceName,
    'authorKeys': authorKeys,
    'popular': popular,
    'brief': brief,
    'status': status,
    'tags': tags,
    'year': year,
    'latestChapterCid': latestChapterCid,
    'latestChapterName': latestChapterName,
    'addedLatestCid': addedLatestCid,
    'addedLatestName': addedLatestName,
  };

  factory Comic.fromJson(Map<String, dynamic> o) => Comic(
    pw: '${o['pw'] ?? ''}',
    name: '${o['name'] ?? ''}',
    cover: '${o['cover'] ?? ''}',
    author: '${o['author'] ?? ''}',
    sourceId: '${o['sourceId'] ?? ''}',
    sourceName: '${o['sourceName'] ?? ''}',
    authorKeys: (o['authorKeys'] is List)
        ? (o['authorKeys'] as List).map((e) => '$e').toList()
        : const [],
    popular: _asInt(o['popular']),
    brief: '${o['brief'] ?? ''}',
    status: '${o['status'] ?? ''}',
    tags: (o['tags'] is List)
        ? (o['tags'] as List)
              .map((e) => '$e')
              .where((e) => e.isNotEmpty)
              .toList()
        : const [],
    year: _asInt(o['year']),
    latestChapterCid: '${o['latestChapterCid'] ?? ''}',
    latestChapterName: '${o['latestChapterName'] ?? ''}',
    addedLatestCid: '${o['addedLatestCid'] ?? ''}',
    addedLatestName: '${o['addedLatestName'] ?? ''}',
  );

  @override
  bool operator ==(Object other) =>
      other is Comic &&
      other.pw == pw &&
      other.name == name &&
      other.cover == cover;

  @override
  int get hashCode => Object.hash(pw, name, cover);
}

class Chapter {
  final String cid;
  final String name;
  final String volume;
  final String number;

  /// 章节语言：zh / zh-hk / en / ja …
  final String lang;
  final int pages;

  const Chapter({
    required this.cid,
    required this.name,
    this.volume = '',
    this.number = '',
    this.lang = '',
    this.pages = 0,
  });

  Map<String, dynamic> toJson() => {
    'cid': cid,
    'name': name,
    'volume': volume,
    'number': number,
    'lang': lang,
    'pages': pages,
  };

  factory Chapter.fromJson(Map<String, dynamic> o) => Chapter(
    cid: '${o['cid'] ?? ''}',
    name: '${o['name'] ?? ''}',
    volume: '${o['volume'] ?? ''}',
    number: '${o['number'] ?? ''}',
    lang: '${o['lang'] ?? ''}',
    pages: _asInt(o['pages']),
  );
}

class PageImage {
  final int index;
  final String url;

  /// 本地已下载页图路径（离线阅读时非空，此时 url 可为空）。
  final String localPath;

  const PageImage({required this.index, this.url = '', this.localPath = ''});
}

/// 浏览历史条目：某本漫画读到第几话第几页（只在阅读器真正加载出内容后记录）。
class RecentEntry {
  final Comic comic;
  final Chapter chapter;
  final int page;
  final int updatedAt;

  const RecentEntry({
    required this.comic,
    required this.chapter,
    this.page = 0,
    this.updatedAt = 0,
  });

  Map<String, dynamic> toJson() => {
    'comic': comic.toJson(),
    'chapter': chapter.toJson(),
    'page': page,
    'updatedAt': updatedAt,
  };

  static RecentEntry? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final o = Map<String, dynamic>.from(raw);
    final comicRaw = o['comic'];
    if (comicRaw is! Map) return null;
    final comic = Comic.fromJson(Map<String, dynamic>.from(comicRaw));
    if (comic.pw.isEmpty) return null;
    final chapterRaw = o['chapter'];
    final chapter = chapterRaw is Map
        ? Chapter.fromJson(Map<String, dynamic>.from(chapterRaw))
        : const Chapter(cid: '', name: '');
    final pageRaw = o['page'];
    final atRaw = o['updatedAt'];
    return RecentEntry(
      comic: comic,
      chapter: chapter,
      page: pageRaw is int ? pageRaw : int.tryParse('$pageRaw') ?? 0,
      updatedAt: atRaw is int ? atRaw : int.tryParse('$atRaw') ?? 0,
    );
  }
}

/// 阅读书签：记住某本漫画、某一话、某一页的位置，并带一个用户可编辑的名字。
class Bookmark {
  /// 唯一 id（本地生成，用于删除 / 列表 key）。
  final String id;
  final String name;
  final Comic comic;
  final Chapter chapter;

  /// 书签所在页码（0 起）。
  final int page;

  /// 创建时间（毫秒时间戳）。
  final int createdAt;

  const Bookmark({
    required this.id,
    required this.name,
    required this.comic,
    required this.chapter,
    this.page = 0,
    this.createdAt = 0,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'comic': comic.toJson(),
    'chapter': chapter.toJson(),
    'page': page,
    'createdAt': createdAt,
  };

  static Bookmark? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final o = Map<String, dynamic>.from(raw);
    final comicRaw = o['comic'];
    if (comicRaw is! Map) return null;
    final comic = Comic.fromJson(Map<String, dynamic>.from(comicRaw));
    if (comic.pw.isEmpty) return null;
    final chapterRaw = o['chapter'];
    final chapter = chapterRaw is Map
        ? Chapter.fromJson(Map<String, dynamic>.from(chapterRaw))
        : const Chapter(cid: '', name: '');
    final page = _asInt(o['page']);
    final id = '${o['id'] ?? ''}'.trim();
    final name = '${o['name'] ?? ''}'.trim();
    return Bookmark(
      id: id.isNotEmpty
          ? id
          : '${comic.sourceId}\u0001${comic.pw}\u0001${chapter.cid}\u0001${chapter.name}\u0001$page',
      name: name.isNotEmpty
          ? name
          : (chapter.name.isEmpty ? '书签' : chapter.name),
      comic: comic,
      chapter: chapter,
      page: page < 0 ? 0 : page,
      createdAt: _asInt(o['createdAt']),
    );
  }
}

/// 阅读进度：章节 id + 页码 + 章节名（章节名冗余存一份，书架不用回源就能显示）。
class Progress {
  final String cid;
  final int page;
  final String chapterName;

  /// 上次阅读时间（毫秒时间戳），用于书架「最近阅读」排序；老数据为 0。
  final int updatedAt;

  const Progress({
    required this.cid,
    required this.page,
    this.chapterName = '',
    this.updatedAt = 0,
  });
}

/// 漫画详情补充信息（详情页头部展示：连载状态 / 最后更新时间 / 简介 / 标签）。
/// 各源通过 `ComicSource.detail` 按需提供；源不提供时为 null。
class ComicDetail {
  /// 归一后的连载状态：连载中 / 已完结 / 休刊 …
  final String status;

  /// 最后更新时间文本，如 `2026-12-20`。
  final String updatedAt;

  /// 完整简介。
  final String brief;

  /// 题材标签（不带 `#`）。
  final List<String> tags;

  const ComicDetail({
    this.status = '',
    this.updatedAt = '',
    this.brief = '',
    this.tags = const [],
  });

  bool get isEmpty =>
      status.isEmpty && updatedAt.isEmpty && brief.isEmpty && tags.isEmpty;
}

/// 章节目录的可选版本分组：全部 / 单行本 / 其它汉化版 / 全彩版 等。
class ChapterGroup {
  /// 源内分组标识（拷贝 v3 为 path_word；网页版为分组名）。
  final String key;

  /// 展示用名称。
  final String name;

  /// 该分组下的章节数（源未提供时为 0）。
  final int count;

  const ChapterGroup({required this.key, required this.name, this.count = 0});
}

/// 目录加载结果：items 为空时 note 说明原因；lang 是实际采用的章节语言。
/// 源提供多个版本时 [groups] 列出全部版本，[activeGroup] 是 [items] 所属版本的 key。
class ChapterList {
  final List<Chapter> items;
  final String note;
  final String lang;
  final List<ChapterGroup> groups;
  final String activeGroup;

  const ChapterList({
    this.items = const [],
    this.note = '',
    this.lang = '',
    this.groups = const [],
    this.activeGroup = '',
  });
}

/// 章节读者评论（来源各数据源；不提供评论的源不会返回它）。
class ChapterComment {
  final String id;
  final String userName;
  final String message;
  final String avatarUrl;
  final String createdAt;

  const ChapterComment({
    required this.id,
    required this.message,
    this.userName = '',
    this.avatarUrl = '',
    this.createdAt = '',
  });

  /// 去重标识：优先评论 id，没有 id 时用头像 + 内容。
  String get identity => id.isNotEmpty ? id : '$avatarUrl\u0001$message';

  Map<String, dynamic> toJson() => {
    'id': id,
    'userName': userName,
    'message': message,
    'avatarUrl': avatarUrl,
    'createdAt': createdAt,
  };

  factory ChapterComment.fromJson(Map<String, dynamic> o) => ChapterComment(
    id: '${o['id'] ?? ''}',
    userName: '${o['userName'] ?? ''}',
    message: '${o['message'] ?? ''}',
    avatarUrl: '${o['avatarUrl'] ?? ''}',
    createdAt: '${o['createdAt'] ?? ''}',
  );
}

/// 某一话的评论分页：`total` 为评论总数，`comments` 为本页条目。
class ChapterCommentFeed {
  final int total;
  final List<ChapterComment> comments;

  const ChapterCommentFeed({required this.total, this.comments = const []});

  bool get isEmpty => comments.isEmpty;
}

/// 搜索类型：按作品名、按作者名或按标签搜索。
enum SearchType {
  title('作品名'),
  author('作者名'),
  tag('标签');

  final String label;
  const SearchType(this.label);
}

/// 组合搜索条件：作者与标签均为「同时命中」（多标签取交集，越选越精准）。
class SearchCriteria {
  /// 已选作者名（与 [authorKeys] 一一对应，缺省为空串）。
  final List<String> authors;
  final List<String> authorKeys;

  /// 已选标签名。
  final List<String> tags;

  const SearchCriteria({
    this.authors = const [],
    this.authorKeys = const [],
    this.tags = const [],
  });

  bool get isEmpty => authors.isEmpty && tags.isEmpty;
  bool get hasAuthors => authors.isNotEmpty;
  bool get hasTags => tags.isNotEmpty;

  /// 只选了标签（没有作者条件）。
  bool get tagsOnly => authors.isEmpty && tags.isNotEmpty;

  /// 只选了作者（没有标签条件）。
  bool get authorsOnly => authors.isNotEmpty && tags.isEmpty;

  /// 缓存标识：不同条件的组合互不干扰。
  String get cacheKey {
    final keys = List<String>.generate(
      authors.length,
      (i) => i < authorKeys.length ? authorKeys[i] : '',
    );
    return 'a:${authors.join('\u0001')}|k:${keys.join('\u0001')}|t:${tags.join('\u0001')}';
  }
}

/// 标签名归一化：去空白、转小写，并把常见繁体字折成简体。
/// 用于跨接口匹配标签名称（如 v3 的「愛情」与网页版的「爱情」）。
String normalizeTagName(String raw) {
  final buf = StringBuffer();
  for (final ch in raw.trim().toLowerCase().split('')) {
    if (ch.trim().isEmpty) continue;
    buf.write(_tagTradToSimp[ch] ?? ch);
  }
  return buf.toString();
}

const Map<String, String> _tagTradToSimp = {
  '愛': '爱',
  '戀': '恋',
  '學': '学',
  '園': '园',
  '險': '险',
  '戰': '战',
  '鬥': '斗',
  '機': '机',
  '體': '体',
  '藝': '艺',
  '術': '术',
  '歷': '历',
  '醫': '医',
  '藥': '药',
  '靈': '灵',
  '異': '异',
  '時': '时',
  '間': '间',
  '書': '书',
  '畫': '画',
  '電': '电',
  '視': '视',
  '遊': '游',
  '戲': '戏',
  '運': '运',
  '動': '动',
  '軍': '军',
  '隊': '队',
  '偵': '侦',
  '殺': '杀',
  '爭': '争',
  '俠': '侠',
  '轉': '转',
  '溫': '温',
  '歡': '欢',
  '樂': '乐',
  '勵': '励',
  '親': '亲',
  '閒': '闲',
  '職': '职',
  '場': '场',
  '後': '后',
  '宮': '宫',
  '驚': '惊',
  '懸': '悬',
  '幫': '帮',
  '會': '会',
  '寫': '写',
  '實': '实',
  '災': '灾',
  '難': '难',
  '屍': '尸',
  '龍': '龙',
  '獸': '兽',
  '禪': '禅',
  '傳': '传',
  '記': '记',
  '純': '纯',
  '癒': '愈',
  '熱': '热',
  '劇': '剧',
  '編': '编',
  '輕': '轻',
  '說': '说',
  '連': '连',
  '載': '载',
  '結': '结',
  '斷': '断',
  '終': '终',
  '權': '权',
  '義': '义',
  '氣': '气',
  '風': '风',
  '雲': '云',
  '夢': '梦',
  '願': '愿',
  '憶': '忆',
  '歲': '岁',
  '華': '华',
  '國': '国',
  '東': '东',
  '馬': '马',
  '鳥': '鸟',
  '魚': '鱼',
  '貓': '猫',
  '個': '个',
  '們': '们',
  '這': '这',
  '邊': '边',
  '開': '开',
  '關': '关',
  '門': '门',
  '問': '问',
  '聽': '听',
  '見': '见',
  '覺': '觉',
  '認': '认',
  '識': '识',
  '讓': '让',
  '誰': '谁',
  '無': '无',
  '頭': '头',
  '養': '养',
  '鄉': '乡',
};

/// 排行榜受众分栏（男频 / 女频）。
enum RankAudience {
  male('男频', '漫画排行榜(男频)'),
  female('女频', '漫画排行榜(女频)');

  final String label;
  final String title;
  const RankAudience(this.label, this.title);
}

/// 榜单周期（决定接口的 date_type）。
enum RankPeriod { day, week, month, total, other }

/// 榜单类型，各源按能力选用（`ComicSource.rankBoards`）。
///
/// 拷贝 v3 提供 男频/女频 × 日/周/月/总 共 8 个榜单；
/// 其它源沿用 general 榜单（popular / rating / latest 等，无受众分栏）。
enum RankBoard {
  day('日榜', period: RankPeriod.day, hint: '上升最快'),
  week('周榜', period: RankPeriod.week, hint: '最近7天'),
  month('月榜', period: RankPeriod.month, hint: '最近30天'),
  total('总榜单', period: RankPeriod.total),
  maleDay(
    '日榜',
    period: RankPeriod.day,
    hint: '上升最快',
    audience: RankAudience.male,
  ),
  maleWeek(
    '周榜',
    period: RankPeriod.week,
    hint: '最近7天',
    audience: RankAudience.male,
  ),
  maleMonth(
    '月榜',
    period: RankPeriod.month,
    hint: '最近30天',
    audience: RankAudience.male,
  ),
  maleTotal('总榜单', period: RankPeriod.total, audience: RankAudience.male),
  femaleDay(
    '日榜',
    period: RankPeriod.day,
    hint: '上升最快',
    audience: RankAudience.female,
  ),
  femaleWeek(
    '周榜',
    period: RankPeriod.week,
    hint: '最近7天',
    audience: RankAudience.female,
  ),
  femaleMonth(
    '月榜',
    period: RankPeriod.month,
    hint: '最近30天',
    audience: RankAudience.female,
  ),
  femaleTotal('总榜单', period: RankPeriod.total, audience: RankAudience.female),
  popular('人气榜'),
  rating('评分榜'),
  latest('更新榜');

  final String label;

  /// 面板上的补充说明，如「日榜(上升最快)」里的「上升最快」。
  final String hint;
  final RankPeriod period;
  final RankAudience? audience;

  const RankBoard(
    this.label, {
    this.period = RankPeriod.other,
    this.hint = '',
    this.audience,
  });

  /// 榜单选择面板上显示的完整名字。
  String get chipLabel => hint.isEmpty ? label : '$label($hint)';
}

/// 榜单名次升降状态。
enum RankTrend {
  up('上升'),
  down('下降'),
  flat('持平');

  final String label;
  const RankTrend(this.label);
}

/// 榜单条目：漫画 + 当前名次 / 上期名次 / 升降 / 热度。
class RankItem {
  final Comic comic;

  /// 当前名次（1 起；0 表示接口未给）。
  final int sort;

  /// 上期名次（0 表示新上榜）。
  final int sortLast;

  /// 名次变化：正 = 上升，负 = 下降，0 = 持平。
  final int riseSort;

  /// 热度增长值。
  final int riseNum;

  /// 榜单统计周期内的热度（接口 item.popular，用于展示 1903.7W 这类数值）。
  final int popular;

  /// 作者总数（网页版榜单只列第一作者并标注「等N位」，0 表示按 [comic.author] 推断）。
  final int authorCount;

  const RankItem({
    required this.comic,
    this.sort = 0,
    this.sortLast = 0,
    this.riseSort = 0,
    this.riseNum = 0,
    this.popular = 0,
    this.authorCount = 0,
  });

  RankTrend get trend {
    if (riseSort > 0) return RankTrend.up;
    if (riseSort < 0) return RankTrend.down;
    return RankTrend.flat;
  }

  /// 展示用热度：优先榜单热度，其次漫画总热度。
  int get displayPopular => popular > 0 ? popular : comic.popular;
}

/// 热度格式化：19037375 → 1903.7W；小于 1 万原样显示。
String formatPopular(int value) {
  if (value <= 0) return '';
  if (value >= 100000000) return '${(value / 100000000).toStringAsFixed(1)}亿';
  if (value >= 10000) return '${(value / 10000).toStringAsFixed(1)}W';
  return '$value';
}

/// 把 `作者A / 作者B` 拆成作者名列表。
List<String> splitAuthors(String author) => author
    .split(RegExp(r'\s*/\s*'))
    .map((e) => e.trim())
    .where((e) => e.isNotEmpty)
    .toList();

/// 作者名命中判断：把多作者字段拆开后按归一化名称比较
/// （忽略大小写、空白与常见繁简差异，如「樫風」与「樫风」）。
bool authorNameMatches(String authorField, String query) {
  final q = normalizeTagName(query);
  if (q.isEmpty) return false;
  return splitAuthors(authorField).any((n) => normalizeTagName(n) == q);
}

/// 榜单作者展示：单作者原样；多作者显示「第一作者 等N位」。
String formatRankAuthor(String author) {
  final names = splitAuthors(author);
  if (names.isEmpty) return '佚名';
  if (names.length == 1) return names.first;
  return '${names.first} 等${names.length}位';
}

/// 标签 / 筛选菜单里的一个可选项。
class FilterOption {
  final String label;
  final String value;

  const FilterOption({required this.label, required this.value});
}

/// 一组筛选项（如：题材 / 分类 / 排序 / 标签）。
class FilterGroup {
  final String key;
  final String label;
  final List<FilterOption> options;

  /// 是否提供「全部」空选项（排序类分组通常不需要）。
  final bool allowEmpty;

  const FilterGroup({
    required this.key,
    required this.label,
    this.options = const [],
    this.allowEmpty = true,
  });
}

/// 某个源提供的筛选菜单目录，以及默认选中的选项（分组 key → option value）。
class FilterCatalog {
  final List<FilterGroup> groups;
  final Map<String, String> defaults;

  const FilterCatalog({this.groups = const [], this.defaults = const {}});

  bool get isEmpty =>
      groups.every((g) => g.options.isEmpty || g.key == 'ordering');
}

/// 章节语言的人类可读名。
String langName(String code) => switch (code) {
  'zh' || 'zh-hk' || 'zh-tw' => '中文',
  'en' => '英文',
  'ja' => '日文',
  'ko' => '韩文',
  'es' || 'es-la' => '西班牙文',
  'fr' => '法文',
  'ru' => '俄文',
  'pt-br' => '葡萄牙文',
  _ => code.isEmpty ? '未知' : code,
};

/// 把 MangaDex 的英文 status 转成中文。
String statusName(String raw) => switch (raw.toLowerCase()) {
  'ongoing' => '连载中',
  'completed' => '已完结',
  'hiatus' => '休载',
  'cancelled' => '停止连载',
  _ => raw,
};

/// 把各源返回的连载状态统一成简体中文：
/// 連載中 → 连载中，已完結 → 已完结，英文状态也一并归一；空值返回空串。
String normalizeStatusText(Object? raw) {
  final s = raw == null ? '' : '$raw'.trim();
  if (s.isEmpty) return '';
  return statusName(s)
      .replaceAll('連', '连')
      .replaceAll('載', '载')
      .replaceAll('結', '结')
      .replaceAll('終', '终')
      .replaceAll('斷', '断');
}

int _asInt(Object? v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? 0;
  return 0;
}
