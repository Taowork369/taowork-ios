import '../../core/storage.dart';

/// 本地影视收藏 / 继续观看。只存用户自己点开过的内容，不上传。
class TvLibraryItem {
  TvLibraryItem({
    required this.id,
    required this.name,
    required this.vid,
    this.siteKey = '',
    this.siteName = '',
    this.pic = '',
    this.category = '',
    this.year = '',
    this.area = '',
    this.tag = '',
    this.positionMs = 0,
    this.updatedAt = 0,
  });

  final String id;
  final String name;
  final String vid;
  final String siteKey;
  final String siteName;
  final String pic;
  final String category;
  final String year;
  final String area;
  final String tag;
  final int positionMs;
  final int updatedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'vid': vid,
        'siteKey': siteKey,
        'siteName': siteName,
        'pic': pic,
        'category': category,
        'year': year,
        'area': area,
        'tag': tag,
        'positionMs': positionMs,
        'updatedAt': updatedAt,
      };

  factory TvLibraryItem.fromJson(Map<String, dynamic> j) => TvLibraryItem(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '未命名').toString(),
        vid: (j['vid'] ?? '').toString(),
        siteKey: (j['siteKey'] ?? '').toString(),
        siteName: (j['siteName'] ?? '').toString(),
        pic: (j['pic'] ?? '').toString(),
        category: (j['category'] ?? '').toString(),
        year: (j['year'] ?? '').toString(),
        area: (j['area'] ?? '').toString(),
        tag: (j['tag'] ?? '').toString(),
        positionMs: (j['positionMs'] is num) ? (j['positionMs'] as num).toInt() : 0,
        updatedAt: (j['updatedAt'] is num) ? (j['updatedAt'] as num).toInt() : 0,
      );

  TvLibraryItem copyWithPosition(int ms) => TvLibraryItem(
        id: id,
        name: name,
        vid: vid,
        siteKey: siteKey,
        siteName: siteName,
        pic: pic,
        category: category,
        year: year,
        area: area,
        tag: tag,
        positionMs: ms,
        updatedAt: updatedAt,
      );
}

class TvLibrary {
  static const String _historyKey = 'tv_library_history';
  static const String _favoritesKey = 'tv_library_favorites';

  static List<TvLibraryItem> _load(String key) => Storage.getJsonList(key)
      .map((Map<String, dynamic> j) => TvLibraryItem.fromJson(j))
      .toList();

  static List<TvLibraryItem> loadHistory({int limit = 12}) {
    final List<TvLibraryItem> rows = _load(_historyKey);
    rows.sort((TvLibraryItem a, TvLibraryItem b) =>
        b.updatedAt.compareTo(a.updatedAt));
    return rows.take(limit).toList();
  }

  static List<TvLibraryItem> loadFavorites() => _load(_favoritesKey);

  static bool isFavorite(String id) =>
      _load(_favoritesKey).any((TvLibraryItem item) => item.id == id);

  static Future<void> upsertHistory(TvLibraryItem item) async {
    final List<TvLibraryItem> rows = _load(_historyKey);
    final int idx = rows.indexWhere((TvLibraryItem e) => e.id == item.id);
    final TvLibraryItem next = TvLibraryItem(
      id: item.id,
      name: item.name,
      vid: item.vid,
      siteKey: item.siteKey,
      siteName: item.siteName,
      pic: item.pic,
      category: item.category,
      year: item.year,
      area: item.area,
      tag: item.tag,
      positionMs: item.positionMs,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    if (idx >= 0) {
      rows[idx] = next;
    } else {
      rows.insert(0, next);
    }
    final List<TvLibraryItem> kept =
        rows.take(40).toList();
    await Storage.setJsonList(
      _historyKey,
      kept.map((TvLibraryItem e) => e.toJson()).toList(),
    );
  }

  static Future<bool> toggleFavorite(TvLibraryItem item) async {
    final List<TvLibraryItem> rows = _load(_favoritesKey);
    final int idx = rows.indexWhere((TvLibraryItem e) => e.id == item.id);
    if (idx >= 0) {
      rows.removeAt(idx);
      await Storage.setJsonList(
        _favoritesKey,
        rows.map((TvLibraryItem e) => e.toJson()).toList(),
      );
      return false;
    }
    rows.insert(
      0,
      TvLibraryItem(
        id: item.id,
        name: item.name,
        vid: item.vid,
        siteKey: item.siteKey,
        siteName: item.siteName,
        pic: item.pic,
        category: item.category,
        year: item.year,
        area: item.area,
        tag: item.tag,
        positionMs: item.positionMs,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await Storage.setJsonList(
      _favoritesKey,
      rows.map((TvLibraryItem e) => e.toJson()).toList(),
    );
    return true;
  }

  static Future<void> clearHistory() =>
      Storage.setJsonList(_historyKey, <Map<String, dynamic>>[]);
}
