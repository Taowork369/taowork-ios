import 'package:flutter/foundation.dart';

import '../../core/storage.dart';
import 'config.dart';
import 'core/history.dart';
import 'core/favorites.dart';
import 'core/media_cache.dart';
import 'core/migrate.dart';
import 'core/models.dart';
import 'core/parser.dart';
import 'core/source_registry.dart';

/// 媒体模块唯一状态源。绝不引用 AppState / report / schedule。
class MediaState extends ChangeNotifier {
  final SourceRegistry _sources = SourceRegistry.instance;
  final MediaHistory _history = MediaHistory.instance;
  final MediaFavorites _favorites = MediaFavorites.instance;

  List<MediaSource> get sources => _sources.sources;
  MediaSource? get activeSource => _sources.active;
  String get activeSourceId => _sources.activeId;
  List<HistoryEntry> get history => _history.items;
  Set<String> get favoriteIds => _favorites.ids;

  List<MediaCategory> categories = <MediaCategory>[];
  List<MediaItem> homeItems = <MediaItem>[];
  bool loading = false;
  String? error;

  /// 分区独立状态：热播(hot) / 分类(category) / 最新(latest) 互不阻塞。
  final Map<String, bool> sectionLoading = <String, bool>{
    'hot': false,
    'category': false,
    'latest': false,
  };
  final Map<String, String?> sectionError = <String, String?>{
    'hot': null,
    'category': null,
    'latest': null,
  };

  /// 迁移门闸：迁移完成前所有 media.* 写动作应返回 423。
  bool migrationDone = false;
  String? migrationError;

  /// 幂等键：Agent 重试同一 idempotencyKey 不产生重复副作用。
  final Map<String, Object?> _idempotency = <String, Object?>{};

  /// 返回 true 表示已处理过，调用方应直接返回缓存结果。
  bool seenIdempotencyKey(String action, String key) {
    if (key.isEmpty) return false;
    final String k = '$action:$key';
    if (_idempotency.containsKey(k)) return true;
    _idempotency[k] = null;
    if (_idempotency.length > 500) {
      _idempotency.remove(_idempotency.keys.first);
    }
    return false;
  }

  /// 远程控制意图（本地 HTTP / 中继下发），由 UI 层消费。
  String pendingSearch = '';
  int searchToken = 0;
  String pendingDetailId = '';
  int detailToken = 0;
  String pendingPlayUrl = '';
  String pendingPlayTitle = '';
  int playToken = 0;
  int posterWallTab = 0; // 0 历史 / 1 收藏
  int posterWallToken = 0;

  Future<void> load() async {
    await MediaCache.instance.load();
    final Map<String, dynamic> result = await MediaMigrate.instance.run();
    migrationDone = result['ok'] != false;
    migrationError = migrationDone ? null : result['message']?.toString();
    if (!migrationDone) {
      error = migrationError;
    }
    await _sources.load();
    await _history.load();
    await _favorites.load();

    // stale-while-revalidate：先用缓存渲染
    final String catKey = 'media:categories:${_sources.activeId}';
    final String homeKey = 'media:home:${_sources.activeId}';
    final Object? cachedCats = MediaCache.instance.stale(catKey);
    final Object? cachedHome = MediaCache.instance.stale(homeKey);
    if (cachedCats is List) {
      categories = cachedCats
          .whereType<Map>()
          .map((dynamic e) => MediaCategory.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    }
    if (cachedHome is List) {
      homeItems = cachedHome
          .whereType<Map>()
          .map((dynamic e) => MediaItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    }
    notifyListeners();

    if (activeSource != null) {
      await loadHome();
    }
  }

  SourceParser? get parser => _sources.parser;

  /// 分区独立加载：分类与热播/最新各自请求、各自失败、各自 stale 降级。
  /// 一个分区失败只标记自己的 sectionError，不写全局 error、不拖垮整页。
  Future<void> loadHome({bool force = false}) async {
    final SourceParser? p = parser;
    if (p == null) {
      for (final String key in sectionError.keys) {
        sectionError[key] = '请先导入片源';
      }
      notifyListeners();
      return;
    }
    loading = true;
    notifyListeners();
    await Future.wait<void>(<Future<void>>[
      _loadCategories(p),
      _loadHotAndLatest(p),
    ]);
    loading = false;
    notifyListeners();
  }

  Future<void> _loadCategories(SourceParser p) async {
    sectionLoading['category'] = true;
    sectionError['category'] = null;
    notifyListeners();
    try {
      final List<MediaCategory> cats = await p.homeCategories();
      categories = cats;
      await MediaCache.instance.put(
        'media:categories:${activeSourceId}',
        cats.map((MediaCategory c) => c.toJson()).toList(),
      );
      sectionError['category'] = null;
    } on Object catch (e) {
      // 降级：保留已有 categories（可能来自 stale 缓存），仅标记分区错误。
      sectionError['category'] = '分类加载失败：$e';
    } finally {
      sectionLoading['category'] = false;
      notifyListeners();
    }
  }

  Future<void> _loadHotAndLatest(SourceParser p) async {
    sectionLoading['hot'] = true;
    sectionLoading['latest'] = true;
    sectionError['hot'] = null;
    sectionError['latest'] = null;
    notifyListeners();
    try {
      final List<MediaItem> items = await p.homeItems();
      homeItems = items;
      await MediaCache.instance.put(
        'media:home:${activeSourceId}',
        items.map((MediaItem i) => i.toJson()).toList(),
      );
      sectionError['hot'] = null;
      sectionError['latest'] = null;
    } on Object catch (e) {
      // 降级：保留已有 homeItems（stale），两个海报分区各自标记局部错误。
      sectionError['hot'] = '热播加载失败：$e';
      sectionError['latest'] = '最新加载失败：$e';
    } finally {
      sectionLoading['hot'] = false;
      sectionLoading['latest'] = false;
      notifyListeners();
    }
  }

  /// 单分区重试，供 UI 局部「重试」按钮调用。
  Future<void> retrySection(String key) async {
    final SourceParser? p = parser;
    if (p == null) return;
    if (key == 'category') return _loadCategories(p);
    if (key == 'hot' || key == 'latest') return _loadHotAndLatest(p);
  }

  Future<List<MediaItem>> category(String tid, int page) async {
    final SourceParser? p = parser;
    if (p == null) return <MediaItem>[];
    final String key = 'media:cat:${activeSourceId}:$tid:$page';
    try {
      final List<MediaItem> rows = await p.category(tid, page);
      await MediaCache.instance.put(
        key,
        rows.map((MediaItem i) => i.toJson()).toList(),
      );
      return rows;
    } on Object catch (e) {
      error = '分类加载失败：$e';
      notifyListeners();
      final Object? stale = MediaCache.instance.stale(key);
      if (stale is List) {
        return stale
            .whereType<Map>()
            .map((dynamic x) => MediaItem.fromJson(Map<String, dynamic>.from(x as Map)))
            .toList();
      }
      return <MediaItem>[];
    }
  }

  Future<List<MediaItem>> search(String keyword) async {
    final SourceParser? p = parser;
    if (p == null || keyword.trim().isEmpty) return <MediaItem>[];
    try {
      return await p.search(keyword.trim());
    } on Object catch (e) {
      error = '搜索失败：$e';
      notifyListeners();
      return <MediaItem>[];
    }
  }

  Future<MediaDetail?> detail(String id) async {
    final SourceParser? p = parser;
    if (p == null) return null;
    try {
      return await p.detail(id);
    } on Object catch (e) {
      error = '详情加载失败：$e';
      notifyListeners();
      return null;
    }
  }

  // —— 源 ——
  Future<void> addSource(MediaSource s) async {
    await _sources.add(s);
    await loadHome();
  }

  Future<void> addSources(List<MediaSource> list) async {
    await _sources.addMany(list);
    await loadHome();
  }

  Future<bool> deleteSource(String id) async {
    final bool ok = await _sources.delete(id);
    if (ok) await loadHome();
    return ok;
  }

  Future<void> setActiveSource(String id) async {
    await _sources.setActive(id);
    await loadHome();
  }

  Future<bool> testSource(String id) => _sources.test(id);

  // —— 历史 / 收藏 ——
  Future<void> recordHistory(MediaItem item, {String episode = ''}) async {
    await _history.record(item, episode: episode);
    notifyListeners();
  }

  Future<void> clearHistory() async {
    await _history.clear();
    notifyListeners();
  }

  Future<bool> toggleFavorite(String id) async {
    final bool added = await _favorites.toggle(id);
    notifyListeners();
    return added;
  }

  /// 幂等收藏：显式指定目标状态，Agent 重试不会产生反效果。
  Future<bool> setFavorite(String id, {required bool favorite}) async {
    final bool current = _favorites.contains(id);
    if (current != favorite) {
      await _favorites.toggle(id);
      notifyListeners();
    }
    return favorite;
  }

  // —— 远程意图 ——
  void requestSearch(String keyword) {
    pendingSearch = keyword;
    searchToken++;
    notifyListeners();
  }

  void requestDetail(String id) {
    pendingDetailId = id;
    detailToken++;
    notifyListeners();
  }

  void requestPlay(String url, {String title = ''}) {
    pendingPlayUrl = url;
    pendingPlayTitle = title;
    playToken++;
    notifyListeners();
  }

  void requestPosterWall({int tab = 0}) {
    posterWallTab = tab;
    posterWallToken++;
    notifyListeners();
  }

  Future<void> clearAll() async {
    await MediaCache.instance.clear();
    await Storage.setString(MediaConfig.kSources, '[]');
    await Storage.setString(MediaConfig.kHistory, '[]');
    await Storage.setString(MediaConfig.kFavorites, '[]');
    categories = <MediaCategory>[];
    homeItems = <MediaItem>[];
    notifyListeners();
  }
}
