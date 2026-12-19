import '../models.dart';

/// 解析章节评论接口返回的 `results` 对象（`{total, list, ...}`）。
///
/// 单条评论字段：`id` / `user_name` / `user_avatar` / `comment` / `create_at`；
/// 内容为空的条目直接丢弃，重复 id 只保留一条。
ChapterCommentFeed parseChapterCommentFeed(
  Map<String, dynamic> results, {
  int offset = 0,
}) {
  final out = <ChapterComment>[];
  final seen = <String>{};
  final list = results['list'];
  if (list is List) {
    for (final raw in list) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final message = '${item['comment'] ?? item['message'] ?? ''}'.trim();
      if (message.isEmpty) continue;
      final avatar = '${item['user_avatar'] ?? item['avatar'] ?? ''}'.trim();
      final comment = ChapterComment(
        id: '${item['id'] ?? item['uuid'] ?? ''}'.trim(),
        userName: '${item['user_name'] ?? ''}'.trim(),
        message: message,
        avatarUrl: avatar,
        createdAt: '${item['create_at'] ?? ''}'.trim(),
      );
      if (!seen.add(comment.identity)) continue;
      out.add(comment);
    }
  }
  final rawTotal = results['total'] ?? results['count'];
  final total = rawTotal is num
      ? rawTotal.toInt()
      : int.tryParse('$rawTotal') ??
            (out.isEmpty || offset <= 0 ? out.length : offset + out.length);
  return ChapterCommentFeed(
    total: total < out.length ? out.length : total,
    comments: out,
  );
}
