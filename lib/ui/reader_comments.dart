import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models.dart';

/// 阅读器章节末尾的读者评论：气泡云（相同内容的评论合并气泡、头像叠放），
/// 底部可加载更多。只做展示，不提供写评论入口。
class ReaderCommentsSection extends StatelessWidget {
  final List<ChapterComment> comments;
  final int total;
  final bool loadingMore;
  final VoidCallback onLoadMore;

  const ReaderCommentsSection({
    super.key,
    required this.comments,
    required this.total,
    this.loadingMore = false,
    required this.onLoadMore,
  });

  static const Color _panelColor = Color(0xFF0A0E15);
  static const Color _textColor = Color(0xFFF2F5FA);
  static const Color _subColor = Color(0xFF8A93A3);

  @override
  Widget build(BuildContext context) {
    final clusters = _buildCommentClusters(comments);
    final hasMore = comments.length < total;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      key: const ValueKey('reader-comments-section'),
      width: double.infinity,
      color: _panelColor,
      padding: EdgeInsets.fromLTRB(14, 22, 14, 96 + bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.forum_outlined,
                size: 16,
                color: Color(0xFFB9C3D3),
              ),
              const SizedBox(width: 6),
              const Text(
                '读者评论',
                style: TextStyle(
                  color: _textColor,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              if (total > 0)
                Text(
                  '共 $total 条',
                  style: const TextStyle(color: _subColor, fontSize: 11.5),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (clusters.isNotEmpty) _CommentCloud(clusters: clusters),
          if (hasMore) ...[
            const SizedBox(height: 12),
            Center(
              child: OutlinedButton(
                key: const ValueKey('reader-comments-more'),
                onPressed: loadingMore ? null : onLoadMore,
                style: OutlinedButton.styleFrom(
                  foregroundColor: _textColor,
                  disabledForegroundColor: _subColor,
                  side: const BorderSide(color: Color(0xFF333D4C)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: loadingMore
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: _subColor,
                        ),
                      )
                    : Text(
                        '加载更多评论（已显示 ${comments.length} / $total）',
                        style: const TextStyle(fontSize: 12),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ 气泡聚类

class _CommentCluster {
  final String message;
  final List<String> avatarUrls;
  final int count;

  const _CommentCluster({
    required this.message,
    required this.avatarUrls,
    required this.count,
  });

  bool get hasOverflow => count > 3;
}

/// 把内容相同的评论合并成一组，头像最多保留 3 个。
List<_CommentCluster> _buildCommentClusters(List<ChapterComment> comments) {
  final groups = <String, ({int count, List<String> avatars})>{};
  for (final c in comments) {
    final message = c.message.trim();
    if (message.isEmpty) continue;
    final group = groups[message] ?? (count: 0, avatars: <String>[]);
    if (group.avatars.length < 3) group.avatars.add(c.avatarUrl);
    groups[message] = (count: group.count + 1, avatars: group.avatars);
  }
  return [
    for (final e in groups.entries)
      _CommentCluster(
        message: e.key,
        avatarUrls: List.unmodifiable(e.value.avatars),
        count: e.value.count,
      ),
  ];
}

// ------------------------------------------------------------------ 气泡云

const double _avatarSize = 22;
const double _avatarStep = 14; // 头像叠放间距（_avatarSize - 8）

const TextStyle _messageStyle = TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.w600,
  height: 1.3,
  color: Color(0xFFF2F5FA),
);

const List<Color> _bubblePalette = [
  Color(0xFF243A5E),
  Color(0xFF3C2D5C),
  Color(0xFF1F4440),
  Color(0xFF4B3A26),
];

double _avatarStackWidth(_CommentCluster cluster) {
  final n = cluster.avatarUrls.length;
  if (n == 0) return 0;
  return _avatarSize + (n - 1) * _avatarStep;
}

class _CommentCloudLayout {
  final double height;
  final List<_CommentPlacement> placements;

  const _CommentCloudLayout({required this.height, required this.placements});
}

class _CommentPlacement {
  final int index;
  final double left;
  final double top;
  final double width;
  final double height;

  const _CommentPlacement({
    required this.index,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });
}

class _CommentMetrics {
  final double width;
  final double height;

  const _CommentMetrics({required this.width, required this.height});
}

_CommentMetrics _measureBubble(
  BuildContext context,
  _CommentCluster cluster, {
  required double minWidth,
  required double maxWidth,
}) {
  const horizontalPadding = 12.0;
  const verticalPadding = 10.0;
  const avatarGap = 5.0;
  final avatarWidth = _avatarStackWidth(cluster);
  final painter = TextPainter(
    text: TextSpan(style: _messageStyle, text: cluster.message),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 4,
    ellipsis: '…',
  )..layout();
  final bubbleWidth =
      (painter.width + horizontalPadding + avatarWidth + avatarGap)
          .clamp(minWidth, maxWidth)
          .toDouble();
  painter.layout(
    maxWidth: math.max(
      18.0,
      bubbleWidth - horizontalPadding - avatarWidth - avatarGap,
    ),
  );
  final contentHeight = math.max(_avatarSize, painter.height);
  painter.dispose();
  return _CommentMetrics(
    width: bubbleWidth,
    height: contentHeight + verticalPadding,
  );
}

_CommentCloudLayout _layoutCloud(
  BuildContext context,
  List<_CommentCluster> clusters,
  double maxWidth,
) {
  const slotWidth = 6.0;
  const runSpacing = 6.0;
  final availableWidth = maxWidth.clamp(120.0, double.infinity).toDouble();
  final maxBubbleWidth = availableWidth >= 420
      ? availableWidth * 0.72
      : availableWidth * 0.92;
  final minBubbleWidth = math.min(
    maxBubbleWidth,
    availableWidth >= 420 ? 72.0 : 56.0,
  );
  final slotCount = math.max(1, (availableWidth / slotWidth).floor());
  final skyline = List<double>.filled(slotCount, 0);
  final placements = <_CommentPlacement>[];
  for (var i = 0; i < clusters.length; i++) {
    final m = _measureBubble(
      context,
      clusters[i],
      minWidth: minBubbleWidth,
      maxWidth: maxBubbleWidth,
    );
    final span = math.max(1, math.min(slotCount, (m.width / slotWidth).ceil()));
    var bestStart = 0;
    var bestTop = double.infinity;
    for (var start = 0; start <= slotCount - span; start++) {
      var top = 0.0;
      for (var o = 0; o < span; o++) {
        top = math.max(top, skyline[start + o]);
      }
      if (top < bestTop - 0.5) {
        bestTop = top;
        bestStart = start;
        if (bestTop == 0) break;
      }
    }
    final left = bestStart * slotWidth;
    placements.add(
      _CommentPlacement(
        index: i,
        left: left,
        top: bestTop,
        width: m.width,
        height: m.height,
      ),
    );
    final nextHeight = bestTop + m.height + runSpacing;
    for (var o = 0; o < span; o++) {
      skyline[bestStart + o] = nextHeight;
    }
  }
  final height = placements.isEmpty
      ? 0.0
      : math.max(0.0, skyline.reduce(math.max) - runSpacing);
  return _CommentCloudLayout(height: height, placements: placements);
}

class _CommentCloud extends StatelessWidget {
  final List<_CommentCluster> clusters;

  const _CommentCloud({required this.clusters});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = _layoutCloud(context, clusters, constraints.maxWidth);
        return SizedBox(
          height: layout.height + 4,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final p in layout.placements)
                Positioned(
                  left: p.left,
                  top: p.top + 2,
                  child: _CommentBubble(
                    cluster: clusters[p.index],
                    width: p.width,
                    color: _bubblePalette[p.index % _bubblePalette.length],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _CommentBubble extends StatelessWidget {
  final _CommentCluster cluster;
  final double width;
  final Color color;

  const _CommentBubble({
    required this.cluster,
    required this.width,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CommentAvatars(cluster),
          if (cluster.avatarUrls.isNotEmpty) const SizedBox(width: 5),
          Flexible(
            child: Text(
              cluster.message,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: _messageStyle,
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentAvatars extends StatelessWidget {
  final _CommentCluster cluster;

  const _CommentAvatars(this.cluster);

  @override
  Widget build(BuildContext context) {
    final n = cluster.avatarUrls.length;
    if (n == 0) return const SizedBox.shrink();
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final px = (_avatarSize * dpr).ceil();
    return SizedBox(
      width: _avatarStackWidth(cluster),
      height: _avatarSize,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < n; i++)
            Positioned(
              left: i * _avatarStep,
              top: 0,
              child: Container(
                width: _avatarSize,
                height: _avatarSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                    width: 1,
                  ),
                ),
                child: ClipOval(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _avatarImage(cluster.avatarUrls[i], px),
                      if (cluster.hasOverflow && i == n - 1)
                        ColoredBox(
                          color: Colors.black.withValues(alpha: 0.55),
                          child: const Center(
                            child: Text(
                              '...',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                height: 1,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _avatarImage(String url, int px) {
    const fallback = ColoredBox(
      color: Color(0xFF2B3442),
      child: Center(
        child: Icon(Icons.person_rounded, size: 13, color: Color(0xFFB7C0CE)),
      ),
    );
    if (url.trim().isEmpty) return fallback;
    return Image.network(
      url,
      width: _avatarSize,
      height: _avatarSize,
      fit: BoxFit.cover,
      cacheWidth: px,
      cacheHeight: px,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}
