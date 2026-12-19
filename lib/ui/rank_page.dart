import 'package:material_ui/material_ui.dart';

import '../data/comic_source.dart';
import '../data/local_store.dart';
import '../data/source_registry.dart';
import '../models.dart';
import 'detail_page.dart';
import 'widgets.dart';

/// 排行榜页：顶部按受众（男频 / 女频）与周期（日 / 周 / 月 / 总）切换榜单，
/// 下方竖排榜单卡片（名次、封面、标题、作者、热度与升降状态）。
class RankPage extends StatefulWidget {
  final LocalStore store;

  const RankPage({super.key, required this.store});

  @override
  State<RankPage> createState() => _RankPageState();
}

class _RankPageState extends State<RankPage> {
  final SourceRegistry _reg = SourceRegistry.instance;
  late RankBoard _board;
  List<RankItem> _items = [];
  bool _loading = true;
  String _error = '';
  int _reqId = 0;

  static const int _rankLimit = 50;

  List<RankBoard> get _boards {
    final list = _reg.active().rankBoards;
    return list.isEmpty ? const [RankBoard.popular] : list;
  }

  /// 去重后的受众分栏（保持源声明顺序）。
  List<RankAudience> get _audiences {
    final out = <RankAudience>[];
    for (final b in _boards) {
      final a = b.audience;
      if (a != null && !out.contains(a)) out.add(a);
    }
    return out;
  }

  @override
  void initState() {
    super.initState();
    _board = _boards.first;
    _load();
  }

  Future<void> _load() async {
    final req = ++_reqId;
    final board = _board;
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final list = await _reg.active().ranking(board, _rankLimit);
      if (!mounted || req != _reqId) return;
      setState(() {
        if (_board == board) _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || req != _reqId) return;
      setState(() {
        _error = e is SourceException ? e.message : '$e';
        _loading = false;
      });
    }
  }

  void _selectBoard(RankBoard board) {
    if (_board == board) return;
    setState(() {
      _board = board;
      _items = [];
    });
    _load();
  }

  /// 切换受众时尽量保持同一周期（男频周榜 → 女频周榜）。
  void _selectAudience(RankAudience audience) {
    if (_board.audience == audience) return;
    final boards = _boards;
    RankBoard? next;
    for (final b in boards) {
      if (b.audience == audience && b.period == _board.period) {
        next = b;
        break;
      }
    }
    next ??= boards.where((b) => b.audience == audience).firstOrNull;
    if (next == null || next == _board) return;
    _selectBoard(next);
  }

  void _openComic(Comic comic) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DetailPage(comic: comic, store: widget.store)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final boards = _boards;
    final board = boards.contains(_board) ? _board : boards.first;
    final audiences = _audiences;
    final periods = boards.where((b) => b.audience == board.audience).toList();
    final visiblePeriods = periods.isEmpty ? boards : periods;
    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _selectorPanel(scheme, board, audiences, visiblePeriods),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
              child: Row(
                children: [
                  Container(
                    width: 4,
                    height: 18,
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '榜单列表',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: scheme.onSurface),
                  ),
                  const Spacer(),
                  if (_items.isNotEmpty)
                    Text('${_items.length} 部', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
          ),
          if (_loading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 36),
                child: Center(child: CircularProgressIndicator()),
              ),
            )
          else if (_error.isNotEmpty)
            SliverToBoxAdapter(
              child: EmptyBox('加载失败：$_error', actionLabel: '重试', onAction: _load),
            )
          else if (_items.isEmpty)
            SliverToBoxAdapter(
              child: EmptyBox('这个榜单暂时没有数据', actionLabel: '刷新', onAction: _load),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              sliver: SliverList.builder(
                itemCount: _items.length,
                itemBuilder: (ctx, i) => _rankCard(ctx, _items[i], i),
              ),
            ),
        ],
      ),
    );
  }

  /// 顶部圆角面板：受众分栏 + 周期榜单胶囊。
  Widget _selectorPanel(
    ColorScheme scheme,
    RankBoard current,
    List<RankAudience> audiences,
    List<RankBoard> periods,
  ) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final panelBg = dark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: panelBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.35)),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (audiences.isNotEmpty) ...[
            Row(
              children: [
                for (var i = 0; i < audiences.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                    child: _rankPill(
                      key: ValueKey('rank-audience-${audiences[i].name}'),
                      label: audiences[i].title,
                      selected: current.audience == audiences[i],
                      onTap: () => _selectAudience(audiences[i]),
                      scheme: scheme,
                      big: true,
                    ),
                  ),
                ],
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Divider(height: 1, thickness: 1, color: scheme.outlineVariant.withValues(alpha: 0.4)),
            ),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final b in periods)
                _rankPill(
                  key: ValueKey('rank-board-${b.name}'),
                  label: b.chipLabel,
                  selected: current == b,
                  onTap: () => _selectBoard(b),
                  scheme: scheme,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _rankPill({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    required ColorScheme scheme,
    bool big = false,
  }) {
    final bg = selected
        ? scheme.primary.withValues(alpha: big ? 0.26 : 0.22)
        : scheme.surfaceContainerHighest.withValues(alpha: 0.6);
    final border = selected
        ? scheme.primary.withValues(alpha: 0.6)
        : scheme.outlineVariant.withValues(alpha: 0.45);
    final fg = selected ? scheme.onSurface : scheme.onSurfaceVariant;
    return Material(
      color: bg,
      shape: StadiumBorder(side: BorderSide(color: border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: key,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: big ? 10 : 15, vertical: big ? 11 : 9),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: big ? 14 : 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }

  Widget _rankCard(BuildContext context, RankItem item, int index) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = item.comic;
    final rank = item.sort > 0 ? item.sort : index + 1;
    final pop = formatPopular(item.displayPopular);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: dark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('rank-item-${c.pw}'),
          onTap: () => _openComic(c),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$rank',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: scheme.onSurface),
                  ),
                ),
                const SizedBox(width: 10),
                Cover(c.cover, width: 66, height: 90, radius: 12),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        c.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '作者：${_rankAuthorText(item)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              pop.isEmpty ? '—' : pop,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          _trendPill(context, item.trend),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 榜单作者展示：优先用接口给出的作者总数（网页版只列第一作者 + 「等N位」）。
  String _rankAuthorText(RankItem item) {
    final names = splitAuthors(item.comic.author);
    if (names.isEmpty) return '佚名';
    final total = item.authorCount > names.length ? item.authorCount : names.length;
    if (total <= 1) return names.first;
    return '${names.first} 等$total位';
  }

  Widget _trendPill(BuildContext context, RankTrend trend) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final Color fg;
    final IconData icon;
    switch (trend) {
      case RankTrend.up:
        fg = dark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
        icon = Icons.trending_up_rounded;
      case RankTrend.down:
        fg = dark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
        icon = Icons.trending_down_rounded;
      case RankTrend.flat:
        fg = scheme.onSurfaceVariant;
        icon = Icons.trending_flat_rounded;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 3),
          Text(
            trend.label,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg),
          ),
        ],
      ),
    );
  }
}
