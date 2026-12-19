// 阅读器显示设置，全部本地持久化。

enum ReaderScreenOrientation {
  portrait('竖屏'),
  landscape('横屏');

  final String label;
  const ReaderScreenOrientation(this.label);

  static ReaderScreenOrientation parse(String? raw, ReaderScreenOrientation fallback) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return fallback;
  }
}

enum ReaderReadingDirection {
  topToBottom('从上到下'),
  leftToRight('从左到右'),
  rightToLeft('从右到左');

  final String label;
  const ReaderReadingDirection(this.label);

  bool get isPaged => this != topToBottom;

  static ReaderReadingDirection parse(String? raw, ReaderReadingDirection fallback) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return fallback;
  }
}

enum ReaderPageFit {
  fitWidth('匹配宽度'),
  fitScreen('适应屏幕');

  final String label;
  const ReaderPageFit(this.label);

  static ReaderPageFit parse(String? raw, ReaderPageFit fallback) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return fallback;
  }
}

enum ReaderOpeningPosition {
  top('顶部'),
  center('中心');

  final String label;
  const ReaderOpeningPosition(this.label);

  static ReaderOpeningPosition parse(String? raw, ReaderOpeningPosition fallback) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return fallback;
  }
}

class ReaderPrefs {
  final ReaderScreenOrientation screenOrientation;
  final ReaderReadingDirection readingDirection;
  final ReaderPageFit pageFit;
  final ReaderOpeningPosition openingPosition;
  final int autoPageTurnSeconds;
  final bool keepScreenOn;
  final bool showClock;
  final bool showProgress;
  final bool showBattery;
  final bool showPageGap;
  final bool useVolumeKeysForPaging;
  final bool fullscreen;
  final bool disablePageTransitionAnimation;
  final bool tapToTurnPage;

  const ReaderPrefs({
    this.screenOrientation = ReaderScreenOrientation.portrait,
    this.readingDirection = ReaderReadingDirection.rightToLeft,
    this.pageFit = ReaderPageFit.fitWidth,
    this.openingPosition = ReaderOpeningPosition.center,
    this.autoPageTurnSeconds = 0,
    this.keepScreenOn = false,
    this.showClock = false,
    this.showProgress = true,
    this.showBattery = true,
    this.showPageGap = true,
    this.useVolumeKeysForPaging = false,
    this.fullscreen = true,
    this.disablePageTransitionAnimation = false,
    this.tapToTurnPage = false,
  });

  ReaderPrefs copyWith({
    ReaderScreenOrientation? screenOrientation,
    ReaderReadingDirection? readingDirection,
    ReaderPageFit? pageFit,
    ReaderOpeningPosition? openingPosition,
    int? autoPageTurnSeconds,
    bool? keepScreenOn,
    bool? showClock,
    bool? showProgress,
    bool? showBattery,
    bool? showPageGap,
    bool? useVolumeKeysForPaging,
    bool? fullscreen,
    bool? disablePageTransitionAnimation,
    bool? tapToTurnPage,
  }) =>
      ReaderPrefs(
        screenOrientation: screenOrientation ?? this.screenOrientation,
        readingDirection: readingDirection ?? this.readingDirection,
        pageFit: pageFit ?? this.pageFit,
        openingPosition: openingPosition ?? this.openingPosition,
        autoPageTurnSeconds: autoPageTurnSeconds ?? this.autoPageTurnSeconds,
        keepScreenOn: keepScreenOn ?? this.keepScreenOn,
        showClock: showClock ?? this.showClock,
        showProgress: showProgress ?? this.showProgress,
        showBattery: showBattery ?? this.showBattery,
        showPageGap: showPageGap ?? this.showPageGap,
        useVolumeKeysForPaging: useVolumeKeysForPaging ?? this.useVolumeKeysForPaging,
        fullscreen: fullscreen ?? this.fullscreen,
        disablePageTransitionAnimation:
            disablePageTransitionAnimation ?? this.disablePageTransitionAnimation,
        tapToTurnPage: tapToTurnPage ?? this.tapToTurnPage,
      );

  Map<String, dynamic> toJson() => {
        'screenOrientation': screenOrientation.name,
        'readingDirection': readingDirection.name,
        'pageFit': pageFit.name,
        'openingPosition': openingPosition.name,
        'autoPageTurnSeconds': autoPageTurnSeconds.clamp(0, 10),
        'keepScreenOn': keepScreenOn,
        'showClock': showClock,
        'showProgress': showProgress,
        'showBattery': showBattery,
        'showPageGap': showPageGap,
        'useVolumeKeysForPaging': useVolumeKeysForPaging,
        'fullscreen': fullscreen,
        'disablePageTransitionAnimation': disablePageTransitionAnimation,
        'tapToTurnPage': tapToTurnPage,
      };

  factory ReaderPrefs.fromJson(Map<String, dynamic> o) {
    final autoRaw = o['autoPageTurnSeconds'];
    final auto = autoRaw is num ? autoRaw.round() : int.tryParse('$autoRaw') ?? 0;
    bool b(String key, bool fallback) => o[key] is bool ? o[key] as bool : fallback;
    return ReaderPrefs(
      screenOrientation:
          ReaderScreenOrientation.parse(o['screenOrientation']?.toString(), ReaderScreenOrientation.portrait),
      readingDirection:
          ReaderReadingDirection.parse(o['readingDirection']?.toString(), ReaderReadingDirection.rightToLeft),
      pageFit: ReaderPageFit.parse(o['pageFit']?.toString(), ReaderPageFit.fitWidth),
      openingPosition:
          ReaderOpeningPosition.parse(o['openingPosition']?.toString(), ReaderOpeningPosition.center),
      autoPageTurnSeconds: auto.clamp(0, 10),
      keepScreenOn: b('keepScreenOn', false),
      showClock: b('showClock', false),
      showProgress: b('showProgress', true),
      showBattery: b('showBattery', true),
      showPageGap: b('showPageGap', true),
      useVolumeKeysForPaging: b('useVolumeKeysForPaging', false),
      fullscreen: b('fullscreen', true),
      disablePageTransitionAnimation: b('disablePageTransitionAnimation', false),
      tapToTurnPage: b('tapToTurnPage', false),
    );
  }
}
