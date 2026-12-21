import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/image_cache.dart';
import '../data/source_registry.dart';
import '../models.dart';

/// 封面/页图统一走这里：优先读磁盘缓存（按 url 找该带的请求头），未命中再下载落盘。
Widget appImage(
  String url, {
  BoxFit fit = BoxFit.cover,
  double? width,
  double? height,
  Widget? loadingWidget,
  Widget? errorWidget,
}) {
  if (url.isEmpty) return const SizedBox.shrink();
  final headers = SourceRegistry.instance.imageHeadersFor(url);
  final cache = ImageCacheManager.instance;
  if (!cache.isReady) {
    // 测试 / 未初始化缓存时退回普通网络图片
    return Image.network(
      url,
      headers: headers,
      fit: fit,
      width: width,
      height: height,
      gaplessPlayback: true,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return loadingWidget ??
            Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            );
      },
      errorBuilder: (context, error, stack) =>
          errorWidget ??
          Center(
            child: Icon(
              Icons.broken_image_outlined,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
    );
  }
  return _CachedImage(
    url: url,
    headers: headers,
    fit: fit,
    width: width,
    height: height,
    loadingWidget: loadingWidget,
    errorWidget: errorWidget,
  );
}

class _CachedImage extends StatefulWidget {
  final String url;
  final Map<String, String> headers;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Widget? loadingWidget;
  final Widget? errorWidget;

  const _CachedImage({
    required this.url,
    required this.headers,
    required this.fit,
    this.width,
    this.height,
    this.loadingWidget,
    this.errorWidget,
  });

  @override
  State<_CachedImage> createState() => _CachedImageState();
}

class _CachedImageState extends State<_CachedImage> {
  File? _file;
  bool _loading = false;
  int _seq = 0;
  late int _epoch;

  @override
  void initState() {
    super.initState();
    final cache = ImageCacheManager.instance;
    _epoch = cache.epoch;
    cache.addListener(_onCacheChanged);
    _resolve(initial: true);
  }

  @override
  void didUpdateWidget(covariant _CachedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _resolve();
  }

  @override
  void dispose() {
    ImageCacheManager.instance.removeListener(_onCacheChanged);
    super.dispose();
  }

  void _onCacheChanged() {
    final cache = ImageCacheManager.instance;
    if (cache.epoch == _epoch) return;
    _epoch = cache.epoch;
    _resolve();
  }

  void _resolve({bool initial = false}) {
    final seq = ++_seq;
    final cache = ImageCacheManager.instance;
    void apply(VoidCallback fn) {
      if (initial) {
        fn();
      } else if (mounted) {
        setState(fn);
      }
    }

    final sync = cache.syncFile(widget.url);
    if (sync != null) {
      apply(() {
        _file = sync;
        _loading = false;
      });
      return;
    }
    apply(() {
      _file = null;
      _loading = true;
    });
    cache
        .fileFor(widget.url, headers: widget.headers)
        .then((f) {
          if (!mounted || seq != _seq) return;
          setState(() {
            _file = f;
            _loading = false;
          });
        })
        .catchError((Object _) {
          if (!mounted || seq != _seq) return;
          setState(() {
            _file = null;
            _loading = false;
          });
        });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget defaultLoading() => Center(
      child: SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
    Widget defaultError() => Center(
      child: Icon(Icons.broken_image_outlined, color: scheme.onSurfaceVariant),
    );
    if (_loading) return widget.loadingWidget ?? defaultLoading();
    final file = _file;
    if (file == null) return widget.errorWidget ?? defaultError();
    return Image.file(
      file,
      fit: widget.fit,
      width: widget.width,
      height: widget.height,
      gaplessPlayback: true,
      errorBuilder: (context, error, stack) =>
          widget.errorWidget ?? defaultError(),
    );
  }
}

/// 封面：可固定宽高，或按 0.72 比例自适应。
class Cover extends StatelessWidget {
  final String url;
  final double radius;
  final double? width;
  final double? height;

  const Cover(this.url, {super.key, this.radius = 14, this.width, this.height});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final img = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: appImage(
          url,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
        ),
      ),
    );
    if (width != null && height != null) {
      return SizedBox(width: width, height: height, child: img);
    }
    if (width != null) {
      return SizedBox(
        width: width,
        child: AspectRatio(aspectRatio: 0.72, child: img),
      );
    }
    return AspectRatio(aspectRatio: 0.72, child: img);
  }
}

class ComicCard extends StatelessWidget {
  final Comic comic;
  final VoidCallback onTap;

  const ComicCard({super.key, required this.comic, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 0.72,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: ColoredBox(
                color: scheme.surfaceContainerHighest,
                child: appImage(
                  comic.cover,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            comic.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.25,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          if (comic.author.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                comic.author,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String title;
  final String trailing;

  const SectionHeader(this.title, {super.key, this.trailing = ''});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
          ),
          if (trailing.isNotEmpty)
            Text(
              trailing,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

class HintText extends StatelessWidget {
  final String text;
  final EdgeInsetsGeometry padding;

  const HintText(
    this.text, {
    super.key,
    this.padding = const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
  });

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          height: 1.4,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class EmptyBox extends StatelessWidget {
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  const EmptyBox(this.text, {super.key, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (actionLabel != null && onAction != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: FilledButton.tonal(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ),
        ],
      ),
    );
  }
}

/// 移出书架前的确认小窗：屏幕中心弹出，展示漫画封面、名字和作者名，取消 / 确认。
Future<bool> confirmRemoveFromShelf(BuildContext context, Comic comic) async {
  final scheme = Theme.of(context).colorScheme;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const ValueKey('shelf-remove-dialog'),
      title: const Text('移出书架'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('确定要把这本漫画移出书架吗？'),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Cover(comic.cover, width: 56, height: 76, radius: 8),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      comic.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      comic.author.isEmpty ? '未知作者' : comic.author,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.3,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('shelf-remove-cancel'),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('shelf-remove-confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('确认'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// 统一的三列漫画网格（发现 / 排行 / 搜索共用）。
SliverGridDelegate get comicGridDelegate =>
    const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
      mainAxisSpacing: 16,
      crossAxisSpacing: 12,
      childAspectRatio: 0.53,
    );
