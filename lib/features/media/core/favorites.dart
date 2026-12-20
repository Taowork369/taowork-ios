import '../../../core/storage.dart';
import '../config.dart';
import 'models.dart';

/// 收藏 id 集合。只用 media_favorites。
class MediaFavorites {
  MediaFavorites._();
  static final MediaFavorites instance = MediaFavorites._();

  Set<String> _ids = <String>{};
  Set<String> get ids => Set<String>.unmodifiable(_ids);

  Future<void> load() async {
    final List<Map<String, dynamic>> rows =
        Storage.getJsonList(MediaConfig.kFavorites);
    _ids = rows
        .map((Map<String, dynamic> j) => (j['id'] ?? '').toString())
        .where((String id) => id.isNotEmpty)
        .toSet();
  }

  bool contains(String id) => _ids.contains(id);

  Future<bool> toggle(String id) async {
    if (id.isEmpty) return false;
    final bool added = !_ids.contains(id);
    if (added) {
      _ids.add(id);
    } else {
      _ids.remove(id);
    }
    await _persist();
    return added;
  }

  Future<void> _persist() async {
    await Storage.setJsonList(
      MediaConfig.kFavorites,
      _ids.map((String id) => <String, dynamic>{'id': id}).toList(),
    );
  }
}
