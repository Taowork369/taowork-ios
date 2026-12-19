import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class StorageKeys {
  static const themeMode = 'theme_mode';
  static const nickname = 'nickname';
  static const avatarPath = 'avatar_path';
  static const emojiOn = 'emoji_on';
  static const myName = 'my_name';
  static const hourlyWages = 'hourly_wages';
  static const reportDrafts = 'report_drafts';
  static const reportHistory = 'report_history';
  static const shifts = 'shifts';
  static const shiftTemplates = 'shift_templates';
  static const shiftSwaps = 'shift_swaps';
  static const controlToken = 'control_token';
  // TV 影视播放器：片源（直链 / M3U 条目 / 本地视频）与播放进度。
  static const tvSources = 'tv_sources';
  static const tvHistory = 'tv_history';
}

class Storage {
  static SharedPreferences? _prefs;
  static final Map<String, List<Map<String, dynamic>>> _jsonListCache =
      <String, List<Map<String, dynamic>>>{};

  static List<Map<String, dynamic>> _copyRows(List<Map<String, dynamic>> rows) =>
      rows.map((Map<String, dynamic> m) => Map<String, dynamic>.from(m)).toList();

  static Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
  }

  static SharedPreferences get _instance {
    final prefs = _prefs;
    if (prefs == null) {
      throw StateError('Storage.init() must be called before use');
    }
    return prefs;
  }

  static String? getString(String key) => _instance.getString(key);

  static Future<bool> setString(String key, String value) async {
    _jsonListCache.remove(key);
    return _instance.setString(key, value);
  }

  static bool getBool(String key, {bool fallback = false}) =>
      _instance.getBool(key) ?? fallback;

  static Future<bool> setBool(String key, bool value) =>
      _instance.setBool(key, value);

  static int getInt(String key, {int fallback = 0}) =>
      _instance.getInt(key) ?? fallback;

  static Future<bool> setInt(String key, int value) =>
      _instance.setInt(key, value);

  static double getDouble(String key, {double fallback = 0}) =>
      _instance.getDouble(key) ?? fallback;

  static Future<bool> setDouble(String key, double value) =>
      _instance.setDouble(key, value);

  static Map<String, dynamic>? getJson(String key) {
    final raw = _instance.getString(key);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      return null;
    }
    return null;
  }

  static Future<bool> setJson(String key, Object? value) =>
      _instance.setString(key, jsonEncode(value));

  /// 返回可修改的新列表（可 insert / remove / sort）。
  /// 注意不能返回 const 空列表：调用方通常会 insert(0, ...)，对 const 列表会抛
  /// UnsupportedError，导致首次写入草稿/历史时崩溃。
  static List<Map<String, dynamic>> getJsonList(String key) {
    final List<Map<String, dynamic>>? cached = _jsonListCache[key];
    if (cached != null) return _copyRows(cached);
    final raw = _instance.getString(key);
    if (raw == null) {
      _jsonListCache[key] = <Map<String, dynamic>>[];
      return <Map<String, dynamic>>[];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final List<Map<String, dynamic>> rows = decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _jsonListCache[key] = rows;
        return _copyRows(rows);
      }
    } catch (_) {
      // 落到下面的空列表缓存，避免每次进入页面都重复解码坏数据。
    }
    _jsonListCache[key] = <Map<String, dynamic>>[];
    return <Map<String, dynamic>>[];
  }

  static Future<bool> setJsonList(
    String key,
    List<Map<String, dynamic>> value,
  ) async {
    _jsonListCache[key] = _copyRows(value);
    return _instance.setString(key, jsonEncode(value));
  }

  /// 只清内存索引，不碰持久化的用户数据。
  static void clearMemoryCache() => _jsonListCache.clear();

  /// 清空全部本机数据。默认保留控制令牌，确保清空后小豆仍能继续控制 App。
  static Future<int> clearAll({
    Set<String> keep = const <String>{StorageKeys.controlToken},
  }) async {
    final SharedPreferences prefs = _instance;
    final List<String> keys = prefs.getKeys().where((String k) => !keep.contains(k)).toList();
    for (final String key in keys) {
      await prefs.remove(key);
    }
    _jsonListCache.clear();
    return keys.length;
  }
}
