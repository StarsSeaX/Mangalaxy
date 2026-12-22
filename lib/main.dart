import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'data/comic_source.dart';
import 'data/download_manager.dart';
import 'data/image_cache.dart';
import 'data/local_store.dart';
import 'data/source_registry.dart';
import 'data/storage.dart';
import 'ui/discover_page.dart';
import 'ui/double_back_exit.dart';
import 'ui/me_page.dart';
import 'ui/rank_page.dart';
import 'ui/shelf_page.dart';
import 'ui/theme.dart';
import 'ui/update_prompt.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final kv = FileKeyValueStore();
  await kv.init();
  Directory docs;
  try {
    docs = await getApplicationDocumentsDirectory();
  } catch (_) {
    docs = Directory.systemTemp;
  }
  Directory cacheRoot;
  try {
    cacheRoot = await getTemporaryDirectory();
  } catch (_) {
    cacheRoot = docs;
  }
  await ImageCacheManager.instance.init(
    Directory(
      '${cacheRoot.path}${Platform.pathSeparator}mangalaxy_image_cache',
    ),
  );
  await DownloadManager.instance.init(kv, docs);
  SourceRegistry.instance.init(kv);
  final store = LocalStore(kv);
  runApp(MangaKuApp(store: store, kv: kv));
}

class MangaKuApp extends StatelessWidget {
  final LocalStore store;
  final FileKeyValueStore kv;

  const MangaKuApp({super.key, required this.store, required this.kv});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        return MaterialApp(
          title: 'Mangalaxy',
          debugShowCheckedModeBanner: false,
          theme: buildMangaKuThemeFor(store.themeId),
          home: HomeShell(store: store, kv: kv),
        );
      },
    );
  }
}

class HomeShell extends StatefulWidget {
  final LocalStore store;
  final FileKeyValueStore kv;

  const HomeShell({super.key, required this.store, required this.kv});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  final _registry = SourceRegistry.instance;

  int _tab = 0;

  /// 换源后自增，让「发现 / 排行 / 书架」整页重建、丢弃旧源的数据。
  int _epoch = 0;
  String _lastActiveId = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastActiveId = _registry.activeId;
    _registry.addListener(_onRegistryChanged);
    // 旧版书架 / 历史 / 进度没有来源标记，归到启动时的当前数据源
    final active = _registry.activeEntry;
    widget.store.migrateLegacySources(
      _registry.activeId,
      sourceName: active?.config.name ?? '',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _startupAuto();
      checkUpdateOnStartup(context: context, store: widget.store);
    });
  }

  @override
  void dispose() {
    _registry.removeListener(_onRegistryChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      widget.kv.flush();
    }
  }

  void _onRegistryChanged() {
    final now = _registry.activeId;
    if (now == _lastActiveId) return;
    _lastActiveId = now;
    if (!mounted) return;
    // 启动时若还没选好源，选好后把旧版无来源的数据归到它名下
    widget.store.migrateLegacySources(
      now,
      sourceName: _registry.activeEntry?.config.name ?? '',
    );
    // 别的页面（数据源页）切了源：让主界面所有列表按新源重建
    setState(() => _epoch++);
  }

  /// 启动时后台自动选源（上次用过的优先，其次按列表顺序并发探活），换源了才提示。
  Future<void> _startupAuto() async {
    final beforeId = _registry.activeId;
    try {
      final picked = await _registry.auto(keepGoing: () => mounted);
      if (!mounted) return;
      final afterId = picked.id;
      if (beforeId.isNotEmpty && afterId != beforeId) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已切换到「${picked.displayName}」'),
            duration: const Duration(milliseconds: 1500),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      if (e is SourceException && e.message.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('加载失败：${e.message}'),
            duration: const Duration(milliseconds: 1500),
          ),
        );
      }
    }
    // 顺带把其余启用源里过期的探活结论补上，下次启动可直接复用
    unawaited(_registry.refreshStale());
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    // 只在顶层标签页生效：1.5 秒内连按两次返回才退出，避免误触直接关掉应用。
    return DoubleBackToExit(
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: IndexedStack(
            index: _tab,
            children: [
              DiscoverPage(key: ValueKey('discover-$_epoch'), store: store),
              RankPage(key: ValueKey('rank-$_epoch'), store: store),
              ShelfPage(key: ValueKey('shelf-$_epoch'), store: store),
              MePage(key: const ValueKey('me'), store: store),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.explore_outlined),
              selectedIcon: Icon(Icons.explore),
              label: '发现',
            ),
            NavigationDestination(
              icon: Icon(Icons.leaderboard_outlined),
              selectedIcon: Icon(Icons.leaderboard),
              label: '排行',
            ),
            NavigationDestination(
              icon: Icon(Icons.collections_bookmark_outlined),
              selectedIcon: Icon(Icons.collections_bookmark),
              label: '书架',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: '我的',
            ),
          ],
        ),
      ),
    );
  }
}
