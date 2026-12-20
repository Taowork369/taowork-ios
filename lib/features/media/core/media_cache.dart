import 'dart:convert';

import '../../../core/storage.dart';
import '../config.dart';

/// JSON 结果本地持久化 + stale-while-revalidate + LRU 淘汰。
/// 只用 media_ 前缀键，绝不触碰 report_/shifts/昵称等。
class MediaCache {
  MediaCache._();
  static final MediaCache instance = MediaCache._();

  Map<String, dynamic> _all = <String, dynamic>{};

  Future<void> load() async {
    final Map<String, dynamic>? raw = Storage.getJson(MediaConfig.kCache);
    _all = raw == null ? <String, dynamic>{} : Map<String, dynamic>.from(raw);
  }

  /// 返回命中的缓存数据；过期返回 null 但保留（供 stale 渲染）。
  Object? fresh(String key) {
    final Object? entry = _all[key];
    if (entry is! Map) return null;
    final DateTime ts =
        DateTime.tryParse((entry['ts'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
    if (DateTime.now().difference(ts) > MediaConfig.cacheTtl) return null;
    return entry['data'];
  }

  /// 无新鲜度判断，仅取已缓存内容（冷启动 stale 渲染）。
  Object? stale(String key) {
    final Object? entry = _all[key];
    if (entry is Map) return entry['data'];
    return null;
  }

  Future<void> put(String key, Object data) async {
    _all[key] = <String, dynamic>{
      'ts': DateTime.now().toIso8601String(),
      'data': data,
    };
    await _persist();
  }

  Future<void> clear() async {
    _all = <String, dynamic>{};
    await Storage.setString(MediaConfig.kCache, jsonEncode(_all));
  }

  Future<void> _persist() async {
    if (_all.length > MediaConfig.maxCacheEntries) {
      final List<MapEntry<String, dynamic>> entries = _all.entries.toList()
        ..sort((MapEntry<String, dynamic> a, MapEntry<String, dynamic> b) {
          final String ta = a.value is Map ? (a.value['ts'] ?? '').toString() : '';
          final String tb = b.value is Map ? (b.value['ts'] ?? '').toString() : '';
          return ta.compareTo(tb);
        });
      final int removeCount = _all.length - MediaConfig.maxCacheEntries;
      for (final MapEntry<String, dynamic> e in entries.take(removeCount)) {
        _all.remove(e.key);
      }
    }
    await Storage.setString(MediaConfig.kCache, jsonEncode(_all));
  }
}
