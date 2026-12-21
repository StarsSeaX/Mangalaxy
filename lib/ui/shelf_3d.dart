import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../data/source_registry.dart';
import '../models.dart';
import 'shelf_3d_geometry.dart';

/// 书架上的一本书（模型 + 展示用元数据）。
class Shelf3dBookItem {
  final Comic comic;

  /// 书架里的原始序号（1 起，不随筛选/排序变化）。
  final int orderNumber;

  /// 阅读进度 0..1（未读为 0）。
  final double progressFraction;
  final bool hasProgress;

  /// 是否「最近在读」：3D 书架里绿色书脊 + 顶部书签条（对齐 Wenku8 `isContinueReading`）。
  final bool isContinueReading;

  const Shelf3dBookItem({
    required this.comic,
    required this.orderNumber,
    this.progressFraction = 0,
    this.hasProgress = false,
    this.isContinueReading = false,
  });
}

/// 书架 3D 视图的配色（深绿书脊 + 薄荷绿强调，随深/浅色主题切换）。
class ShelfPalette {
  final bool dark;
  final Color accent;
  final Color accentSoft;
  final Color chipBg;
  final Color chipFg;
  final Color track;
  final Color pill;
  final Color pillFg;
  final Color sleeve;
  final Color placeholder;
  final Color shadow;
  final Color capStart;
  final Color capEnd;
  final Color capLine;
  final Color capStroke;
  final Color edge;
  final Color spineText;
  final Color spineNumber;
  final Color crease;

  const ShelfPalette({
    required this.dark,
    required this.accent,
    required this.accentSoft,
    required this.chipBg,
    required this.chipFg,
    required this.track,
    required this.pill,
    required this.pillFg,
    required this.sleeve,
    required this.placeholder,
    required this.shadow,
    required this.capStart,
    required this.capEnd,
    required this.capLine,
    required this.capStroke,
    required this.edge,
    required this.spineText,
    required this.spineNumber,
    required this.crease,
  });

  static const ShelfPalette _dark = ShelfPalette(
    dark: true,
    accent: Color(0xFF8FD9C4),
    accentSoft: Color(0xFF6DB9A4),
    chipBg: Color(0xFF20473F),
    chipFg: Color(0xFFD9F3EA),
    track: Color(0xFF1E2C28),
    pill: Color(0xFF1B2725),
    pillFg: Color(0xFFD5E2DD),
    sleeve: Color(0xFF183B35),
    placeholder: Color(0xFF21433D),
    shadow: Color(0x5C000000),
    capStart: Color(0xFF3F7F70),
    capEnd: Color(0xFF1D463F),
    capLine: Color(0x22FFFFFF),
    capStroke: Color(0x57FFFFFF),
    edge: Color(0x24FFFFFF),
    spineText: Color(0xFFF0F7F3),
    spineNumber: Color(0xB3FFFFFF),
    crease: Color(0x24FFFFFF),
  );

  static const ShelfPalette _light = ShelfPalette(
    dark: false,
    accent: Color(0xFF1F6B58),
    accentSoft: Color(0xFF3C8574),
    chipBg: Color(0xFFCFE7DE),
    chipFg: Color(0xFF0D3A2E),
    track: Color(0xFFCBDAD4),
    pill: Color(0xFFE2ECE7),
    pillFg: Color(0xFF33443E),
    sleeve: Color(0xFFDCEBE4),
    placeholder: Color(0xFFC9DCD4),
    shadow: Color(0x22000000),
    capStart: Color(0xFFF0F6F3),
    capEnd: Color(0xFFC6DAD2),
    capLine: Color(0x1A000000),
    capStroke: Color(0x33000000),
    edge: Color(0x1F000000),
    spineText: Color(0xFFF4FAF7),
    spineNumber: Color(0xB3FFFFFF),
    crease: Color(0x24FFFFFF),
  );

  static ShelfPalette of(bool dark) => dark ? _dark : _light;
}

/// 单本书的完整配色（源自 Wenku8 `Bookshelf3dBookVolume` 的 `isContinueReading` 分支）。
///
/// 规则（和参考工程一致）：
/// - **最近在读**（`continueReading == true`，即全书架有进度里最近阅读的前 8 本）：
///   绿色书脊（`tertiaryContainer` 语义）+ 顶部绿色书签条 + 薄荷绿描边/序号。
/// - **许久未读 / 从未读过**（`false`）：近黑中性色书脊（`surfaceContainerHigh` 语义）+
///   灰白细描边 + 低饱和序号；只有成为当前聚焦书时才略微提亮并使用浅色高亮描边。
class Shelf3dSpineStyle {
  /// 书脊渐变（上 → 下）。
  final List<Color> spineColors;

  /// 封面书套底色与书脊底色协调。
  final Color sleeveColor;

  final Color borderColor;
  final double borderWidth;
  final Color numberColor;
  final Color titleColor;

  /// 顶部书签条（仅最近在读有，参考工程里是 3.5dp 的 `tertiary` 条）。
  final Color? ribbonColor;

  final Color capStart;
  final Color capEnd;
  final Color capLine;
  final Color capStroke;
  final double capStrokeWidth;

  final Color progressTrack;
  final Color progressFill;
  final Color idleDotBorder;

  const Shelf3dSpineStyle({
    required this.spineColors,
    required this.sleeveColor,
    required this.borderColor,
    required this.borderWidth,
    required this.numberColor,
    required this.titleColor,
    required this.ribbonColor,
    required this.capStart,
    required this.capEnd,
    required this.capLine,
    required this.capStroke,
    required this.capStrokeWidth,
    required this.progressTrack,
    required this.progressFill,
    required this.idleDotBorder,
  });
}

// —— 最近在读（绿色）调色板 ——
const Color _recentMint = Color(0xFF8FD9C4);
const Color _recentSpineTop = Color(0xFF2E7D6C);
const Color _recentSpineBottom = Color(0xFF0E3D34);

// —— 许久未读（黑色）调色板 ——
const Color _idleSpineTop = Color(0xFF343941);
const Color _idleSpineBottom = Color(0xFF17191D);

/// 根据是否最近在读 + 是否聚焦给出单本书的配色（纯函数，方便单测）。
Shelf3dSpineStyle shelf3dSpineStyle({
  required bool continueReading,
  required bool focused,
}) {
  if (continueReading) {
    return Shelf3dSpineStyle(
      spineColors: [
        if (focused)
          Color.lerp(_recentSpineTop, Colors.white, 0.08)!
        else
          _recentSpineTop,
        if (focused)
          Color.lerp(_recentSpineBottom, _recentMint, 0.10)!
        else
          _recentSpineBottom,
      ],
      sleeveColor: const Color(0xFF1A5346),
      borderColor: focused ? _recentMint : _recentMint.withValues(alpha: 0.72),
      borderWidth: focused ? 1.6 : 1.1,
      numberColor: _recentMint,
      titleColor: const Color(0xFFEEF8F4),
      ribbonColor: _recentMint,
      capStart: focused ? const Color(0xFF3A8B79) : const Color(0xFF2F7D6D),
      capEnd: const Color(0xFF17453C),
      capLine: const Color(0x38FFFFFF),
      capStroke: focused ? _recentMint : _recentMint.withValues(alpha: 0.58),
      capStrokeWidth: focused ? 1.5 : 1.1,
      progressTrack: const Color(0x59000000),
      progressFill: _recentMint,
      idleDotBorder: const Color(0x66FFFFFF),
    );
  }
  return Shelf3dSpineStyle(
    spineColors: [
      if (focused)
        Color.lerp(_idleSpineTop, Colors.white, 0.09)!
      else
        _idleSpineTop,
      if (focused)
        Color.lerp(_idleSpineBottom, Colors.white, 0.05)!
      else
        _idleSpineBottom,
    ],
    sleeveColor: focused ? const Color(0xFF262A30) : const Color(0xFF1D2025),
    borderColor: focused ? const Color(0xCCFFFFFF) : const Color(0x59FFFFFF),
    borderWidth: focused ? 1.4 : 0.9,
    numberColor: focused ? const Color(0xFFF2F6FA) : const Color(0xFF9AA3AD),
    titleColor: focused ? const Color(0xFFEDF2F7) : const Color(0xFFD5DCE3),
    ribbonColor: null,
    capStart: focused ? const Color(0xFF555B64) : const Color(0xFF4A4F57),
    capEnd: const Color(0xFF202328),
    capLine: const Color(0x26FFFFFF),
    capStroke: focused ? const Color(0xCCFFFFFF) : const Color(0x66FFFFFF),
    capStrokeWidth: focused ? 1.4 : 1.0,
    progressTrack: const Color(0x73000000),
    progressFill: focused ? const Color(0xFFB8C2CC) : const Color(0xFF7E8792),
    idleDotBorder: const Color(0x4DFFFFFF),
  );
}

/// 3D 书架舞台：渲染所有可见书本、处理横向拖拽 / 惯性吸附 / 点击命中。
class Shelf3dStage extends StatelessWidget {
  static final Matrix4 _spineMatrix = Matrix4.identity()
    ..setEntry(1, 0, Shelf3dGeometry.spineSlopeY);
  static final Matrix4 _coverMatrix = Matrix4.identity()
    ..setEntry(0, 0, Shelf3dGeometry.depthX)
    ..setEntry(1, 0, Shelf3dGeometry.depthY);

  final List<Shelf3dBookItem> items;
  final double focus;
  final int focusedIndex;
  final Shelf3dMetrics metrics;
  final ShelfPalette palette;
  final bool isScrubbing;

  /// 拖拽时 focus 变化量（已经除以 pitch）。
  final ValueChanged<double> onDragFocusDelta;

  /// 松手后应吸附到的整数 index。
  final ValueChanged<int> onFlingTarget;
  final ValueChanged<int> onTapBook;
  final ValueChanged<int> onLongPressBook;

  const Shelf3dStage({
    super.key,
    required this.items,
    required this.focus,
    required this.focusedIndex,
    required this.metrics,
    required this.palette,
    required this.isScrubbing,
    required this.onDragFocusDelta,
    required this.onFlingTarget,
    required this.onTapBook,
    required this.onLongPressBook,
  });

  @override
  Widget build(BuildContext context) {
    final poses = Shelf3dGeometry.computeVisiblePoses(
      itemCount: items.length,
      focus: focus,
      metrics: metrics,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) {
        final idx = Shelf3dGeometry.hitTestBookIndex(d.localPosition, poses);
        if (idx != null) onTapBook(idx);
      },
      onLongPressStart: (d) {
        final idx = Shelf3dGeometry.hitTestBookIndex(d.localPosition, poses);
        if (idx != null) onLongPressBook(idx);
      },
      onHorizontalDragUpdate: (d) {
        if (items.length > 1 && metrics.pitchDp > 0) {
          onDragFocusDelta(-d.delta.dx / metrics.pitchDp);
        }
      },
      onHorizontalDragEnd: (d) {
        if (items.length <= 1) return;
        final target = Shelf3dSnapPhysics.computeFlingTargetIndex(
          currentFocus: focus,
          velocityPxPerSec: d.velocity.pixelsPerSecond.dx,
          pitchPx: metrics.pitchDp,
          itemCount: items.length,
        );
        onFlingTarget(target);
      },
      child: SizedBox(
        width: metrics.stageWidthDp,
        height: metrics.stageHeightDp,
        child: ClipRect(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _ShelfShadowPainter(poses, palette),
                  ),
                ),
              ),
              for (final pose in poses)
                _BookVolume(
                  key: ValueKey(
                    'book-${items[pose.index].comic.pw}-${pose.index}',
                  ),
                  item: items[pose.index],
                  pose: pose,
                  focusedIndex: focusedIndex,
                  itemCount: items.length,
                  metrics: metrics,
                  palette: palette,
                  isScrubbing: isScrubbing,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookVolume extends StatelessWidget {
  final Shelf3dBookItem item;
  final Shelf3dBookPose pose;
  final int focusedIndex;
  final int itemCount;
  final Shelf3dMetrics metrics;
  final ShelfPalette palette;
  final bool isScrubbing;

  const _BookVolume({
    super.key,
    required this.item,
    required this.pose,
    required this.focusedIndex,
    required this.itemCount,
    required this.metrics,
    required this.palette,
    required this.isScrubbing,
  });

  @override
  Widget build(BuildContext context) {
    final focused = pose.index == focusedIndex;
    final loadCover = Shelf3dGeometry.shouldLoadBookCover(
      index: pose.index,
      focusedIndex: focusedIndex,
      itemCount: itemCount,
      isScrubbing: isScrubbing,
    );
    final coverAnchor = pose.spineQuad[1];
    final style = shelf3dSpineStyle(
      continueReading: item.isContinueReading,
      focused: focused,
    );
    final maxRuns = ((metrics.bodyHeightDp - 44) / 10.0).floor().clamp(3, 7);

    return Positioned.fill(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 1. 斜投影封面
          Positioned(
            left: coverAnchor.dx,
            top: coverAnchor.dy,
            width: metrics.coverWidthDp,
            height: metrics.bodyHeightDp,
            child: Transform(
              transform: Shelf3dStage._coverMatrix,
              transformHitTests: false,
              child: _CoverFace(
                item: item,
                focused: focused,
                loadCover: loadCover,
                weight: pose.weight,
                palette: palette,
                style: style,
              ),
            ),
          ),
          // 2. 书顶页边
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _TopCapPainter(
                  pose.topCapQuad,
                  style,
                  focused: focused,
                ),
              ),
            ),
          ),
          // 3. 书脊
          Positioned(
            left: pose.origin.dx,
            top: pose.origin.dy,
            width: metrics.spineWidthDp,
            height: metrics.bodyHeightDp,
            child: Transform(
              transform: Shelf3dStage._spineMatrix,
              transformHitTests: false,
              child: _SpineFace(
                item: item,
                focused: focused,
                style: style,
                maxRuns: maxRuns,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CoverFace extends StatelessWidget {
  final Shelf3dBookItem item;
  final bool focused;
  final bool loadCover;
  final double weight;
  final ShelfPalette palette;
  final Shelf3dSpineStyle style;

  const _CoverFace({
    required this.item,
    required this.focused,
    required this.loadCover,
    required this.weight,
    required this.palette,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    final number = item.orderNumber.toString().padLeft(3, '0');
    final numberColor = style.numberColor;
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(
          decoration: BoxDecoration(
            color: style.sleeveColor,
            border: Border.all(
              color: style.borderColor,
              width: style.borderWidth,
            ),
            // 封面右上角与书顶右端相接：书顶倒圆后若这里仍是直角，会留下一个
            // 探出圆角之外的小尖角，所以右上角同步倒圆。
            borderRadius: const BorderRadius.only(topRight: Radius.circular(5)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 12,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'NO.$number',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.clip,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 7.5,
                          height: 1.1,
                          letterSpacing: 0.4,
                          fontWeight: focused
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: numberColor,
                        ),
                      ),
                    ),
                    if (focused || item.hasProgress)
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: item.isContinueReading
                              ? style.numberColor
                              : (focused ? palette.accent : palette.accentSoft),
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 3),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2.5),
                  child: ColoredBox(
                    color: palette.placeholder,
                    child: SizedBox.expand(
                      child: loadCover && item.comic.cover.isNotEmpty
                          ? _ShelfCoverArt(item.comic.cover)
                          : Center(
                              child: Icon(
                                Icons.auto_stories_outlined,
                                size: 20,
                                color: palette.spineText.withValues(
                                  alpha: 0.38,
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              SizedBox(
                height: 10,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'MK-${item.orderNumber.toString().padLeft(5, '0')}',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 6.5,
                      height: 1.1,
                      letterSpacing: 0.3,
                      color: numberColor.withValues(alpha: 0.8),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        // 越靠后（越深）的书越暗一点，制造纵深
        if (weight < 0.99)
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                color: Colors.black.withValues(
                  alpha: ((1 - weight) * 0.14).clamp(0.0, 0.14),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ShelfCoverArt extends StatelessWidget {
  final String url;

  const _ShelfCoverArt(this.url);

  @override
  Widget build(BuildContext context) {
    return Image.network(
      url,
      headers: SourceRegistry.instance.imageHeadersFor(url),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
      errorBuilder: (context, error, stack) => Center(
        child: Icon(
          Icons.broken_image_outlined,
          size: 18,
          color: Colors.white.withValues(alpha: 0.45),
        ),
      ),
    );
  }
}

class _SpineFace extends StatelessWidget {
  final Shelf3dBookItem item;
  final bool focused;
  final Shelf3dSpineStyle style;
  final int maxRuns;

  const _SpineFace({
    required this.item,
    required this.focused,
    required this.style,
    required this.maxRuns,
  });

  @override
  Widget build(BuildContext context) {
    final fraction = item.progressFraction.clamp(0.0, 1.0);
    final hasRibbon = style.ribbonColor != null;
    return ClipRRect(
      // 书脊左上角与书顶左端相接：同步倒圆，避免留下小尖角。
      borderRadius: const BorderRadius.only(topLeft: Radius.circular(4)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: style.spineColors,
              ),
              border: Border.all(
                color: style.borderColor,
                width: style.borderWidth,
              ),
            ),
          ),
          // 左侧书脊圆弧高光（最近在读用薄荷绿微光，黑色书用极淡白线）
          Positioned(
            left: 1,
            top: 0,
            bottom: 0,
            width: 1.5,
            child: ColoredBox(
              color: item.isContinueReading
                  ? Colors.white.withValues(alpha: 0.16)
                  : Colors.white.withValues(alpha: 0.07),
            ),
          ),
          // 顶部书签条：仅「最近在读」的绿色书脊有（参考工程 3.5dp 的 tertiary 条）
          if (hasRibbon)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 3.5,
              child: ColoredBox(color: style.ribbonColor!),
            ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 1,
              vertical: hasRibbon ? 8 : 6,
            ),
            child: Column(
              children: [
                Text(
                  item.orderNumber.toString().padLeft(2, '0'),
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 7.5,
                    height: 1.1,
                    fontWeight: (focused || item.isContinueReading)
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: style.numberColor,
                  ),
                ),
                Expanded(
                  child: Center(
                    child: ClipRect(
                      child: _SpineTitle(
                        title: item.comic.name,
                        color: style.titleColor,
                        maxRuns: maxRuns,
                      ),
                    ),
                  ),
                ),
                if (item.hasProgress)
                  SizedBox(
                    width: 9,
                    height: 3,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ColoredBox(color: style.progressTrack),
                          ),
                          Positioned.fill(
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: fraction.clamp(
                                item.isContinueReading ? 0.15 : 0.12,
                                1.0,
                              ),
                              child: ColoredBox(color: style.progressFill),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: style.idleDotBorder,
                        width: 0.8,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 书脊竖排标题：CJK 逐字竖排，英文/数字段旋转 90°。
class _SpineTitle extends StatelessWidget {
  final String title;
  final Color color;
  final int maxRuns;

  const _SpineTitle({
    required this.title,
    required this.color,
    required this.maxRuns,
  });

  @override
  Widget build(BuildContext context) {
    final parsed = parseSpineTitleRuns(title, maxRuns: maxRuns);
    if (parsed.runs.isEmpty) return const SizedBox.shrink();
    final base = TextStyle(
      fontFamily: 'serif',
      fontSize: 10.5,
      height: 1.0,
      fontWeight: FontWeight.w700,
      color: color,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final run in parsed.runs)
          if (run.rotatedLatin)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1.5),
              child: RotatedBox(
                quarterTurns: 1,
                child: Text(
                  run.text,
                  maxLines: 1,
                  softWrap: false,
                  style: base.copyWith(fontSize: 9, letterSpacing: 0.4),
                ),
              ),
            )
          else
            Text(run.text, maxLines: 1, softWrap: false, style: base),
        if (parsed.truncated) Text('…', style: base),
      ],
    );
  }
}

/// 把凸四边形（按顺序给出四个顶点）的每个角倒成圆角，返回闭合路径。
///
/// 书顶盖是斜放的平行四边形，左右两个锐角（书脊左上角与封面右上角）即使描边改成
/// 圆角连接，填充本身仍是尖的，看起来像从书角伸出的两个小尖角；把四个顶点用
/// 二次贝塞尔倒圆后，这两个尖角才会真正消失。
Path roundedQuadPath(List<Offset> quad, double radius) {
  final path = Path();
  if (quad.length != 4) return path;
  const n = 4;
  final ins = <Offset>[];
  final outs = <Offset>[];
  for (var i = 0; i < n; i++) {
    final cur = quad[i];
    final prev = quad[(i - 1 + n) % n];
    final next = quad[(i + 1) % n];
    final v1 = prev - cur;
    final v2 = next - cur;
    final l1 = v1.distance;
    final l2 = v2.distance;
    if (l1 < 1e-6 || l2 < 1e-6) {
      ins.add(cur);
      outs.add(cur);
      continue;
    }
    // 倒角半径不超过相邻边长度的 42%，避免短边被完全吃掉
    final r = math.min(radius, math.min(l1, l2) * 0.42);
    ins.add(cur + v1 / l1 * r);
    outs.add(cur + v2 / l2 * r);
  }
  path.moveTo(outs[0].dx, outs[0].dy);
  for (var i = 1; i <= n; i++) {
    final idx = i % n;
    path.lineTo(ins[idx].dx, ins[idx].dy);
    path.quadraticBezierTo(
      quad[idx].dx,
      quad[idx].dy,
      outs[idx].dx,
      outs[idx].dy,
    );
  }
  path.close();
  return path;
}

/// 书顶页边（纸张边）圆角平行四边形。
class _TopCapPainter extends CustomPainter {
  final List<Offset> quad;
  final Shelf3dSpineStyle style;
  final bool focused;

  const _TopCapPainter(this.quad, this.style, {required this.focused});

  /// 书顶锐角倒圆半径（逻辑像素）：书顶左右两个锐角约 30°，半径足够大才能切掉
  /// 尖角（只倒 3px 仍会留下一个尖点）；上限由短边长度自动收窄。
  static const double cornerRadius = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (quad.length != 4) return;
    final path = roundedQuadPath(quad, cornerRadius);
    final rect = Rect.fromLTRB(
      [
        quad[0].dx,
        quad[1].dx,
        quad[2].dx,
        quad[3].dx,
      ].reduce((a, b) => a < b ? a : b),
      [
        quad[0].dy,
        quad[1].dy,
        quad[2].dy,
        quad[3].dy,
      ].reduce((a, b) => a < b ? a : b),
      [
        quad[0].dx,
        quad[1].dx,
        quad[2].dx,
        quad[3].dx,
      ].reduce((a, b) => a > b ? a : b),
      [
        quad[0].dy,
        quad[1].dy,
        quad[2].dy,
        quad[3].dy,
      ].reduce((a, b) => a > b ? a : b),
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [style.capStart, style.capEnd],
        ).createShader(rect),
    );

    // 页边细线（裁剪在圆角路径内，避免线头伸出被倒掉的书角）
    final linePaint = Paint()
      ..color = style.capLine
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;
    canvas.save();
    canvas.clipPath(path);
    for (final step in const [0.35, 0.68]) {
      final a = Offset.lerp(quad[0], quad[1], step)!;
      final b = Offset.lerp(quad[3], quad[2], step)!;
      canvas.drawLine(a, b, linePaint);
    }
    canvas.restore();

    // 顶盖描边：圆角路径 + 圆角连接，左右两个锐角不再伸出尖刺。
    canvas.drawPath(
      path,
      Paint()
        ..color = style.capStroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = style.capStrokeWidth
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_TopCapPainter old) =>
      old.quad != quad || old.style != style || old.focused != focused;
}

/// 书架地面斜投影阴影。
class _ShelfShadowPainter extends CustomPainter {
  final List<Shelf3dBookPose> poses;
  final ShelfPalette palette;

  const _ShelfShadowPainter(this.poses, this.palette);

  @override
  void paint(Canvas canvas, Size size) {
    for (final pose in poses) {
      final poly = pose.floorShadowPolygon;
      if (poly.length < 4) continue;
      var minX = poly[0].dx, maxX = minX, minY = poly[0].dy, maxY = minY;
      final path = Path()..moveTo(poly[0].dx, poly[0].dy);
      for (var i = 1; i < poly.length; i++) {
        final p = poly[i];
        path.lineTo(p.dx, p.dy);
        if (p.dx < minX) minX = p.dx;
        if (p.dx > maxX) maxX = p.dx;
        if (p.dy < minY) minY = p.dy;
        if (p.dy > maxY) maxY = p.dy;
      }
      path.close();
      final paint = Paint()
        ..shader = ui.Gradient.linear(Offset(maxX, minY), Offset(minX, maxY), [
          palette.shadow,
          palette.shadow.withValues(alpha: 0),
        ]);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_ShelfShadowPainter old) =>
      old.poses != poses || old.palette != palette;
}

/// 3D 书架下方的快速滚动条：‹ 轨道（可拖可点） › 以及「001 / 199」页码胶囊。
class Shelf3dScrubber extends StatelessWidget {
  final int count;
  final double focus;
  final int focusedIndex;
  final ShelfPalette palette;

  /// 拖动 / 点击到某个 0..1 比例（连续值）。
  final ValueChanged<double> onScrubToFraction;

  /// 松开时调用：让书架吸附到最近一本。
  final VoidCallback onScrubEnd;

  /// 上一本 / 下一本。
  final ValueChanged<int> onStep;

  const Shelf3dScrubber({
    super.key,
    required this.count,
    required this.focus,
    required this.focusedIndex,
    required this.palette,
    required this.onScrubToFraction,
    required this.onScrubEnd,
    required this.onStep,
  });

  @override
  Widget build(BuildContext context) {
    final digits = count >= 100 ? 3 : 2;
    final fraction = Shelf3dSnapPhysics.focusToFraction(focus, count);
    final counter =
        '${(focusedIndex + 1).toString().padLeft(digits, '0')} / ${count.toString().padLeft(digits, '0')}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          if (count > 1)
            _StepButton(
              key: const ValueKey('shelf-prev'),
              icon: Icons.chevron_left_rounded,
              tooltip: '上一本',
              enabled: focusedIndex > 0,
              onTap: () => onStep(-1),
            )
          else
            const SizedBox(width: 6),
          Expanded(
            child: SizedBox(
              height: 40,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  if (count <= 1) {
                    return CustomPaint(
                      size: Size(width, 40),
                      painter: _ScrubPainter(fraction, count, palette),
                    );
                  }
                  void emit(Offset local) {
                    final f = (local.dx / width).clamp(0.0, 1.0);
                    onScrubToFraction(f);
                  }

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) {
                      emit(d.localPosition);
                      onScrubEnd();
                    },
                    onHorizontalDragStart: (d) => emit(d.localPosition),
                    onHorizontalDragUpdate: (d) => emit(d.localPosition),
                    onHorizontalDragEnd: (_) => onScrubEnd(),
                    onHorizontalDragCancel: onScrubEnd,
                    child: CustomPaint(
                      size: Size(width, 40),
                      painter: _ScrubPainter(fraction, count, palette),
                    ),
                  );
                },
              ),
            ),
          ),
          if (count > 1)
            _StepButton(
              key: const ValueKey('shelf-next'),
              icon: Icons.chevron_right_rounded,
              tooltip: '下一本',
              enabled: focusedIndex < count - 1,
              onTap: () => onStep(1),
            )
          else
            const SizedBox(width: 6),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: palette.pill,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              counter,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: palette.pillFg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  const _StepButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: enabled ? onTap : null,
      icon: Icon(icon, size: 24),
      color: scheme.onSurfaceVariant,
      disabledColor: scheme.onSurfaceVariant.withValues(alpha: 0.3),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 36, height: 36),
      style: IconButton.styleFrom(
        minimumSize: const Size(36, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

class _ScrubPainter extends CustomPainter {
  final double fraction;
  final int count;
  final ShelfPalette palette;

  const _ScrubPainter(this.fraction, this.count, this.palette);

  @override
  void paint(Canvas canvas, Size size) {
    const thumbWidth = 28.0;
    const thumbHeight = 15.0;
    const trackHeight = 6.0;
    const halfThumb = thumbWidth / 2;
    final usable = (size.width - thumbWidth)
        .clamp(1.0, double.infinity)
        .toDouble();
    final centerY = size.height / 2;
    final thumbCenterX = halfThumb + usable * fraction;

    // 轨道
    final trackRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(halfThumb, centerY - trackHeight / 2, usable, trackHeight),
      const Radius.circular(trackHeight / 2),
    );
    canvas.drawRRect(trackRect, Paint()..color = palette.track);

    // 已走过部分
    final activeWidth = (thumbCenterX - halfThumb)
        .clamp(0.0, double.infinity)
        .toDouble();
    if (activeWidth > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            halfThumb,
            centerY - trackHeight / 2,
            activeWidth,
            trackHeight,
          ),
          const Radius.circular(trackHeight / 2),
        ),
        Paint()..color = palette.accentSoft.withValues(alpha: 0.75),
      );
    }

    // 书位刻度（少量书时）
    if (count >= 2 && count <= 20) {
      final tickPaint = Paint()..color = palette.pillFg.withValues(alpha: 0.35);
      for (var i = 0; i < count; i++) {
        final x = halfThumb + usable * (i / (count - 1));
        if ((x - thumbCenterX).abs() > halfThumb + 2) {
          canvas.drawCircle(Offset(x, centerY), 1.3, tickPaint);
        }
      }
    }

    // 药丸滑块
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(thumbCenterX, centerY),
          width: thumbWidth,
          height: thumbHeight,
        ),
        const Radius.circular(thumbHeight / 2),
      ),
      Paint()..color = palette.accent,
    );

    // 滑块中央握把竖线
    final gripPaint = Paint()
      ..color = palette.dark ? const Color(0xFF0B211C) : Colors.white
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(thumbCenterX, centerY - thumbHeight * 0.24),
      Offset(thumbCenterX, centerY + thumbHeight * 0.24),
      gripPaint,
    );
  }

  @override
  bool shouldRepaint(_ScrubPainter old) =>
      old.fraction != fraction || old.count != count || old.palette != palette;
}
