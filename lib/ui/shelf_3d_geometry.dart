import 'dart:math' as math;
import 'dart:ui';

/// 等距 3D 书架几何（移植自 Wenku8 v2 `Bookshelf3dGeometry.kt`，按逻辑像素平铺）。
///
/// 每本书是三个共享物理顶点的面：
/// 1. 书脊面（宽 = spineWidth，高 = bodyHeight，向右下斜切 SPINE_SLOPE_Y）；
/// 2. 书顶页边（连接书脊顶部与封面顶部的平行四边形）；
/// 3. 斜投影封面（宽 = coverWidth，横向缩短 DEPTH_X、纵向抬升 DEPTH_Y）。
/// 书从左到右按 index 升序绘制（后画的在更右、盖住左边的），聚焦书按
/// 余弦平方钟形权重沿景深抽出并抬起。
class Shelf3dGeometry {
  Shelf3dGeometry._();

  static const double depthX = 0.66;
  static const double depthY = -0.30;
  static const double spineSlopeY = 0.10;
  static const double rowStepDp = 2.5;
  static const double rowCurveDp = 0.45;
  static const double extractionRadius = 1.48;
  static const double liftHeightFraction = 0.56;
  static const double pullCoverFraction = 0.84;

  static const double wideLayoutMinWidthDp = 720;
  static const double wideLayoutMinHeightDp = 300;
  static const double compactHeightThresholdDp = 480;

  /// 聚焦书左侧只预载 1 本、右侧预载 2 本（最末一本放宽到 4 本），
  /// 快速拖滚动条时收紧到 ±1，避免一次发太多封面请求。
  static const int coverLoadLeftRadius = 1;
  static const int coverLoadRightRadius = 2;
  static const int coverLoadScrubRightRadius = 1;
  static const int coverLoadLastItemRightRadius = 4;

  static bool shouldLoadBookCover({
    required int index,
    required int focusedIndex,
    required int itemCount,
    bool isScrubbing = false,
  }) {
    if (itemCount <= 0 || index < 0 || index >= itemCount) return false;
    final delta = index - focusedIndex;
    final rightRadius = isScrubbing ? coverLoadScrubRightRadius : coverLoadRightRadius;
    if (delta >= -coverLoadLeftRadius && delta <= rightRadius) return true;
    return index == itemCount - 1 &&
        delta >= 0 &&
        delta <= coverLoadLastItemRightRadius;
  }

  /// 根据可用区域计算响应式尺寸（单位：逻辑像素 ≈ dp）。
  static Shelf3dMetrics computeMetrics(double availableWidthDp, double availableHeightDp) {
    final safeWidth = math.max(availableWidthDp, 240.0);
    final safeHeight = math.max(availableHeightDp, 260.0);
    final isTwoPane = safeWidth >= wideLayoutMinWidthDp && safeHeight >= wideLayoutMinHeightDp;

    final stageWidth = isTwoPane
        ? _clamp((safeWidth - 32) * 0.54, 320, 520)
        : _clamp(safeWidth, 240, 540);

    final heightScale = safeHeight < compactHeightThresholdDp
        ? _clamp((safeHeight - 56) / 420, 0.62, 1.0)
        : 1.0;

    final spineWidth = _clamp(stageWidth * 0.045, 14, 19);
    final gap = _clamp(stageWidth * 0.028, 9, 12);
    final pitch = spineWidth + gap;
    final coverWidth = math.max(_clamp(stageWidth * 0.32, 88, 130) * heightScale, 72.0);
    final bodyHeight =
        _clamp(math.max(coverWidth - 20, 50.0) * 166 / 118 + 54 * heightScale, 116, 212);
    final footprint = spineWidth + coverWidth * depthX;
    final pullDistance = coverWidth * pullCoverFraction;
    final baseY = -coverWidth * depthY + bodyHeight * liftHeightFraction + 10 * heightScale;
    final stageHeight = baseY + bodyHeight + 32 * heightScale;
    final maxSideSlots =
        (((stageWidth / 2 + footprint + pullDistance * depthX) / pitch).ceil()) + 2;

    return Shelf3dMetrics(
      availableWidthDp: safeWidth,
      availableHeightDp: safeHeight,
      isTwoPane: isTwoPane,
      stageWidthDp: stageWidth,
      stageHeightDp: stageHeight,
      spineWidthDp: spineWidth,
      pitchDp: pitch,
      coverWidthDp: coverWidth,
      bodyHeightDp: bodyHeight,
      footprintDp: footprint,
      pullDistanceDp: pullDistance,
      baseYDp: baseY,
      maxVisibleSideSlots: maxSideSlots,
    );
  }

  /// 余弦平方钟形曲线：delta == 0 时 1，|delta| ≥ 1.48 时 0。
  static double extractionWeight(double delta) {
    final distance = delta.abs();
    if (distance >= extractionRadius) return 0;
    final c = math.cos((distance / extractionRadius) * (math.pi / 2));
    return c * c;
  }

  /// 两侧书本的轻微弧线竖向偏移。
  static double railOffsetYDp(double delta) {
    final clamped = delta.clamp(-7.0, 7.0);
    return clamped * rowStepDp + clamped * clamped * rowCurveDp;
  }

  /// 需要绘制的可见书 index 范围（含两端）。
  static (int, int) visibleIndexRange({
    required int itemCount,
    required double focus,
    required Shelf3dMetrics metrics,
  }) {
    if (itemCount <= 0) return (0, -1);
    final center = focus.round().clamp(0, itemCount - 1);
    final start = math.max(center - metrics.maxVisibleSideSlots, 0);
    final end = math.min(center + metrics.maxVisibleSideSlots, itemCount - 1);
    return (start, end);
  }

  /// 计算所有与视口相交的书的姿态（逻辑像素）。
  static List<Shelf3dBookPose> computeVisiblePoses({
    required int itemCount,
    required double focus,
    required Shelf3dMetrics metrics,
    double density = 1.0,
  }) {
    final (start, end) = visibleIndexRange(itemCount: itemCount, focus: focus, metrics: metrics);
    if (end < start) return const [];
    final scale = math.max(density, 0.5);
    final stageWidth = metrics.stageWidthDp * scale;
    final margin = 2.0 * scale;
    final result = <Shelf3dBookPose>[];
    for (var idx = start; idx <= end; idx++) {
      final pose = computePose(
        index: idx,
        focus: focus,
        metrics: metrics,
        density: scale,
      );
      final b = pose.solidBounds;
      if (b.right >= -margin && b.left <= stageWidth + margin) {
        result.add(pose);
      }
    }
    return result;
  }

  /// 单本书的三维姿态。
  static Shelf3dBookPose computePose({
    required int index,
    required double focus,
    required Shelf3dMetrics metrics,
    double density = 1.0,
  }) {
    final scale = math.max(density, 0.5);
    final stageWidth = metrics.stageWidthDp * scale;
    final spinePx = metrics.spineWidthDp * scale;
    final pitchPx = metrics.pitchDp * scale;
    final coverPx = metrics.coverWidthDp * scale;
    final heightPx = metrics.bodyHeightDp * scale;
    final footprintPx = metrics.footprintDp * scale;
    final pullDistPx = metrics.pullDistanceDp * scale;
    final baseY = metrics.baseYDp * scale;

    final delta = index - focus;
    final weight = extractionWeight(delta);
    final pullPx = pullDistPx * weight * (1.24 - 0.24 * weight);
    final lift = weight * weight * (3 - 2 * weight);
    final railY = railOffsetYDp(delta) * scale;

    final anchorCenterX = stageWidth / 2 - footprintPx / 2 + pullDistPx * depthX;
    final slotBaseX = anchorCenterX + delta * pitchPx;
    final originX = slotBaseX - pullPx * depthX;
    final originY = baseY - pullPx * depthY - heightPx * liftHeightFraction * lift + railY;

    final spineSlopeDy = spinePx * spineSlopeY;
    final depthDx = coverPx * depthX;
    final depthDy = coverPx * depthY;

    final p0 = Offset(originX, originY);
    final p1 = Offset(originX + spinePx, originY + spineSlopeDy);
    final p2 = Offset(p1.dx + depthDx, p1.dy + depthDy);
    final p3 = Offset(p0.dx + depthDx, p0.dy + depthDy);
    final b0 = Offset(p0.dx, p0.dy + heightPx);
    final b1 = Offset(p1.dx, p1.dy + heightPx);
    final b2 = Offset(p2.dx, p2.dy + heightPx);

    // 地面投影阴影多边形
    final floorOrigin = Offset(slotBaseX, baseY + heightPx + railY);
    final floorFront = Offset(spinePx, 1.4 * scale);
    final floorDepth = Offset(depthDx, depthDy);
    final floorTail = Offset(-10 * scale, 10 * scale);
    final shadow = <Offset>[
      floorOrigin,
      floorOrigin + floorFront,
      floorOrigin + floorFront + floorDepth,
      floorOrigin + floorDepth,
      floorOrigin + floorDepth + floorTail,
      floorOrigin + floorTail,
    ];

    return Shelf3dBookPose(
      index: index,
      delta: delta,
      weight: weight,
      origin: p0,
      spineWidthPx: spinePx,
      coverWidthPx: coverPx,
      bodyHeightPx: heightPx,
      spineQuad: [p0, p1, b1, b0],
      coverQuad: [p1, p2, b2, b1],
      topCapQuad: [p0, p1, p2, p3],
      floorShadowPolygon: shadow,
      solidBounds: Rect.fromLTRB(
        p0.dx,
        p3.dy,
        p2.dx,
        b1.dy,
      ),
    );
  }

  /// 点是否在凸四边形内（对顺/逆时针顶点顺序都成立）。
  static bool isPointInConvexQuad(Offset point, List<Offset> quad) {
    if (quad.length != 4) return false;
    double? sign;
    for (var i = 0; i < 4; i++) {
      final a = quad[i];
      final b = quad[(i + 1) % 4];
      final cross = (b.dx - a.dx) * (point.dy - a.dy) - (b.dy - a.dy) * (point.dx - a.dx);
      if (cross.abs() < 1e-4) continue;
      final s = cross > 0 ? 1.0 : -1.0;
      if (sign == null) {
        sign = s;
      } else if (s != sign) {
        return false;
      }
    }
    return true;
  }

  /// 从最上层（后画）往下做命中测试，返回命中的书 index。
  static int? hitTestBookIndex(Offset point, List<Shelf3dBookPose> visiblePoses) {
    for (var i = visiblePoses.length - 1; i >= 0; i--) {
      final pose = visiblePoses[i];
      if (!pose.solidBounds.contains(point)) continue;
      if (isPointInConvexQuad(point, pose.spineQuad) ||
          isPointInConvexQuad(point, pose.coverQuad) ||
          isPointInConvexQuad(point, pose.topCapQuad)) {
        return pose.index;
      }
    }
    return null;
  }

  static double _clamp(num v, num lo, num hi) => v.clamp(lo, hi).toDouble();
}

/// 响应式 3D 书架尺寸（逻辑像素）。
class Shelf3dMetrics {
  final double availableWidthDp;
  final double availableHeightDp;
  final bool isTwoPane;
  final double stageWidthDp;
  final double stageHeightDp;
  final double spineWidthDp;
  final double pitchDp;
  final double coverWidthDp;
  final double bodyHeightDp;
  final double footprintDp;
  final double pullDistanceDp;
  final double baseYDp;
  final int maxVisibleSideSlots;

  const Shelf3dMetrics({
    required this.availableWidthDp,
    required this.availableHeightDp,
    required this.isTwoPane,
    required this.stageWidthDp,
    required this.stageHeightDp,
    required this.spineWidthDp,
    required this.pitchDp,
    required this.coverWidthDp,
    required this.bodyHeightDp,
    required this.footprintDp,
    required this.pullDistanceDp,
    required this.baseYDp,
    required this.maxVisibleSideSlots,
  });
}

/// 单本书的三维姿态（逻辑像素）。
class Shelf3dBookPose {
  final int index;
  final double delta;
  final double weight;
  final Offset origin;
  final double spineWidthPx;
  final double coverWidthPx;
  final double bodyHeightPx;
  final List<Offset> spineQuad;
  final List<Offset> coverQuad;
  final List<Offset> topCapQuad;
  final List<Offset> floorShadowPolygon;
  final Rect solidBounds;

  const Shelf3dBookPose({
    required this.index,
    required this.delta,
    required this.weight,
    required this.origin,
    required this.spineWidthPx,
    required this.coverWidthPx,
    required this.bodyHeightPx,
    required this.spineQuad,
    required this.coverQuad,
    required this.topCapQuad,
    required this.floorShadowPolygon,
    required this.solidBounds,
  });
}

/// 横向拖拽释放后的吸附与点击翻页物理。
class Shelf3dSnapPhysics {
  Shelf3dSnapPhysics._();

  static const double _dragRate = 4.4;
  static const double _minRunwayRate = 12.0;

  /// 根据松手时的水平速度（px/s，手指左滑为负）计算应停靠的书 index。
  static int computeFlingTargetIndex({
    required double currentFocus,
    required double velocityPxPerSec,
    required double pitchPx,
    required int itemCount,
    double minFlingVelocityPxPerSec = 120,
  }) {
    if (itemCount <= 1) return 0;
    if (pitchPx <= 0) return currentFocus.round().clamp(0, itemCount - 1);

    // 左滑（负速度）→ index 增大
    final indexVelocity = -velocityPxPerSec / pitchPx;
    final isDirectional = velocityPxPerSec.abs() >= minFlingVelocityPxPerSec;

    int rawTarget;
    if (!isDirectional) {
      rawTarget = currentFocus.round();
    } else {
      final projected = currentFocus + indexVelocity / _dragRate;
      var candidate = projected.round();
      final minRunway = indexVelocity.abs() / _minRunwayRate;
      final dir = indexVelocity > 0 ? 1.0 : (indexVelocity < 0 ? -1.0 : 0.0);
      if ((candidate - currentFocus) * dir < minRunway) {
        final runwayFocus = currentFocus + indexVelocity / _minRunwayRate;
        candidate = dir > 0 ? runwayFocus.ceil() : runwayFocus.floor();
      }
      final currentRounded = currentFocus.round();
      if (candidate == currentRounded) {
        candidate = currentRounded + dir.toInt();
      }
      rawTarget = candidate;
    }
    return rawTarget.clamp(0, itemCount - 1);
  }

  /// 滚动条 0..1 比例 → 连续 focus。
  static double fractionToFocus(double fraction, int itemCount) {
    if (itemCount <= 1) return 0;
    return fraction.clamp(0.0, 1.0) * (itemCount - 1);
  }

  /// 连续 focus → 滚动条 0..1 比例。
  static double focusToFraction(double focus, int itemCount) {
    if (itemCount <= 1) return 0;
    return (focus / (itemCount - 1)).clamp(0.0, 1.0);
  }
}

/// 「最近在读」（3D 书架里绿色书脊）最多标记的本数。
///
/// 对齐 Wenku8 `BookshelfRepository.MAX_CONTINUE_READING_CAROUSEL_ITEMS = 8`：
/// 有阅读进度的作品按 `progress.updatedAt` 倒序，只取前 8 本；其余（包括更早读过、
/// 许久未读的）一律是普通黑色书脊。
const int shelfContinueReadingLimit = 8;

/// 3D 书架上排好序的一个书位。
class Shelf3dOrderedEntry<T> {
  final T item;

  /// 在排序结果里的 0 起位置（参考实现里显示的 `shelfOrderNumber = sortedIndex + 1`）。
  final int sortedIndex;

  /// 是否属于「最近在读」：绿色书脊 + 顶部书签条 + 提到书架最前。
  final bool isContinueReading;

  const Shelf3dOrderedEntry({
    required this.item,
    required this.sortedIndex,
    required this.isContinueReading,
  });
}

/// 对齐 Wenku8 `build3dShelfEntries`：把 [continueReadingIds] 里的作品（按给定先后 =
/// 最近阅读时间倒序）提到 3D 书架最前并标记 [Shelf3dOrderedEntry.isContinueReading]，
/// 其余作品保持 [sortedItems] 原顺序；不重复、不遗漏，不在当前筛选结果里的 id 直接跳过。
List<Shelf3dOrderedEntry<T>> buildShelf3dShelfEntries<T>({
  required List<T> sortedItems,
  required List<String> continueReadingIds,
  required String Function(T item) idOf,
}) {
  if (sortedItems.isEmpty) return const [];
  if (continueReadingIds.isEmpty) {
    return [
      for (var i = 0; i < sortedItems.length; i++)
        Shelf3dOrderedEntry(item: sortedItems[i], sortedIndex: i, isContinueReading: false),
    ];
  }

  final indexById = <String, int>{};
  for (var i = 0; i < sortedItems.length; i++) {
    indexById[idOf(sortedItems[i])] = i;
  }

  final promoted = <Shelf3dOrderedEntry<T>>[];
  final promotedIds = <String>{};
  for (final id in continueReadingIds) {
    if (!promotedIds.add(id)) continue;
    final idx = indexById[id];
    if (idx == null) continue;
    promoted.add(Shelf3dOrderedEntry(
      item: sortedItems[idx],
      sortedIndex: idx,
      isContinueReading: true,
    ));
  }

  return [
    ...promoted,
    for (var i = 0; i < sortedItems.length; i++)
      if (!promotedIds.contains(idOf(sortedItems[i])))
        Shelf3dOrderedEntry(item: sortedItems[i], sortedIndex: i, isContinueReading: false),
  ];
}

/// 书脊上的竖排文字单元：
/// - CJK 等非 ASCII 字符保持直立、逐字竖排；
/// - 连续的 ASCII 可打印字符（英文/数字）合并成一段，顺时针旋转 90°。
class SpineTitleRun {
  final String text;
  final bool rotatedLatin;

  const SpineTitleRun({required this.text, required this.rotatedLatin});
}

/// 把书名拆成书脊竖排文字段（最多 [maxRuns] 段）。
({List<SpineTitleRun> runs, bool truncated}) parseSpineTitleRuns(
  String title, {
  int maxRuns = 7,
}) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return (runs: const <SpineTitleRun>[], truncated: false);

  final all = <SpineTitleRun>[];
  final latin = StringBuffer();

  void flushLatin() {
    final flushed = latin.toString().trim();
    if (flushed.isNotEmpty) {
      final clipped = flushed.length > 20 ? '${flushed.substring(0, 19)}…' : flushed;
      all.add(SpineTitleRun(text: clipped, rotatedLatin: true));
    }
    latin.clear();
  }

  for (final rune in trimmed.runes) {
    final isAsciiPrintable = rune >= 0x20 && rune <= 0x7E;
    if (isAsciiPrintable) {
      latin.writeCharCode(rune);
    } else {
      flushLatin();
      final ch = String.fromCharCode(rune);
      if (ch.trim().isNotEmpty) {
        all.add(SpineTitleRun(text: ch, rotatedLatin: false));
      }
    }
  }
  flushLatin();

  final truncated = all.length > maxRuns;
  return (runs: all.take(maxRuns).toList(), truncated: truncated);
}
