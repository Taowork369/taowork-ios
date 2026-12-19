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

  static Future<bool> setString(String key, String value) =>
      _instance.setString(key, value);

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
    final raw = _instance.getString(key);
    if (raw == null) return <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
    return <Map<String, dynamic>>[];
  }

  static Future<bool> setJsonList(
    String key,
    List<Map<String, dynamic>> value,
  ) =>
      _instance.setString(key, jsonEncode(value));
}
