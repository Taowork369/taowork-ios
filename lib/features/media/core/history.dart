import '../../../core/storage.dart';
import '../config.dart';
import 'models.dart';

/// 观看历史。只用 media_history。
class MediaHistory {
  MediaHistory._();
  static final MediaHistory instance = MediaHistory._();

  List<HistoryEntry> _items = <HistoryEntry>[];
  List<HistoryEntry> get items => List<HistoryEntry>.unmodifiable(_items);

  Future<void> load() async {
    _items = Storage.getJsonList(MediaConfig.kHistory)
        .map((Map<String, dynamic> j) => HistoryEntry.fromJson(j))
        .where((HistoryEntry e) => e.id.isNotEmpty)
        .toList();
  }

  Future<void> record(MediaItem item, {String episode = ''}) async {
    _items.removeWhere((HistoryEntry e) => e.id == item.id);
    _items.insert(
      0,
      HistoryEntry(
        id: item.id,
        name: item.name,
        pic: item.pic,
        category: item.category,
        episode: episode,
        updatedAt: DateTime.now(),
      ),
    );
    if (_items.length > 200) _items = _items.sublist(0, 200);
    await _persist();
  }

  Future<void> clear() async {
    _items = <HistoryEntry>[];
    await Storage.setJsonList(MediaConfig.kHistory, const <Map<String, dynamic>>[]);
  }

  Future<void> _persist() async {
    await Storage.setJsonList(
      MediaConfig.kHistory,
      _items.map((HistoryEntry e) => e.toJson()).toList(),
    );
  }
}
