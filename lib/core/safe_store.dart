import 'dart:convert';

import 'storage.dart';

/// 借鉴 WCDuoGlass 的数据层安全设计，用于本 App 自己的本地存储。
///
/// 学来的四件事（对应其 README「安全设计」与「诊断工具」）：
/// 1. 结构校验闸门：写入前必须能完整解析原值，否则拒绝操作，不写坏数据；
/// 2. 自动备份：每次改写前留一份原始字节，最多保留 10 份；
/// 3. 写后回读校验：写入后逐字节读回比对，不一致自动从备份还原；
/// 4. 诊断全只读 / 诚实日志：诊断不写任何数据，失败就如实说明，不谎报成功。
///
/// 不采用的：沙盒扩展、改写微信私有数据、PBCoder 与 protobuf 编解码、
/// GPL-3.0 的 worse_query 代码。详见 docs/learned-from-wcduoglass.md。
class StoreWriteResult {
  final bool ok;
  final String message;
  final bool restored;

  const StoreWriteResult({
    required this.ok,
    required this.message,
    this.restored = false,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'ok': ok,
        'message': message,
        'restored': restored,
      };
}

class SafeStore {
  static const int maxBackups = 10;
  static const String _backupPrefix = 'tw_backup.';
  static const String _indexKey = 'tw_backups_index';

  /// 只追加的诊断事件，暴露给只读诊断接口；不写业务数据。
  static final List<String> _events = <String>[];
  static List<String> get events => List.unmodifiable(_events);

  static void _log(String message) {
    _events.insert(0, '${DateTime.now().toIso8601String()} $message');
    if (_events.length > 100) _events.removeLast();
  }

  /// 结构校验闸门：原值必须能完整解析为 Map/List，或本来就是空。
  static bool _validate(String? raw) {
    if (raw == null || raw.isEmpty) return true;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map || decoded is List;
    } catch (_) {
      return false;
    }
  }

  static List<String> _readIndex() {
    final raw = Storage.getString(_indexKey);
    if (raw == null || raw.isEmpty) return <String>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<String>().toList();
      }
    } catch (_) {
      return <String>[];
    }
    return <String>[];
  }

  static void _writeIndex(List<String> keys) {
    Storage.setString(_indexKey, jsonEncode(keys));
  }

  /// 写前备份：记录原始字节，只保留最近 maxBackups 份。
  static String _backup(String key, String? original) {
    final stamp = DateTime.now().microsecondsSinceEpoch.toString();
    final backupKey = '$_backupPrefix$key.$stamp';
    Storage.setString(backupKey, original ?? '');
    final index = <String>[backupKey, ..._readIndex()];
    while (index.length > maxBackups) {
      final dropped = index.removeLast();
      Storage.setString(dropped, '');
    }
    _writeIndex(index);
    return backupKey;
  }

  static String? _latestBackup(String key) {
    for (final entry in _readIndex()) {
      if (entry.startsWith('$_backupPrefix$key.')) return entry;
    }
    return null;
  }

  /// 幂等写入：内容相同则不重复备份、不重复写盘。
  /// 校验闸门 → 备份 → 写入 → 回读比对 → 失败自动还原。
  static Future<StoreWriteResult> _write(String key, String encoded) async {
    final original = Storage.getString(key);
    if (!_validate(original)) {
      _log('拒绝写入 $key：原值结构校验未通过');
      return const StoreWriteResult(
        ok: false,
        message: '原数据结构异常，已拒绝写入以免覆盖损坏数据',
      );
    }
    if (original == encoded) {
      _log('幂等命中 $key：内容未变化，跳过写入');
      return const StoreWriteResult(ok: true, message: '内容未变化，无需写入');
    }

    String backupKey = '';
    try {
      backupKey = _backup(key, original);
    } catch (_) {
      _log('备份失败 $key：已放弃写入');
      return const StoreWriteResult(ok: false, message: '自动备份失败，已放弃写入');
    }

    try {
      await Storage.setString(key, encoded);
    } catch (_) {
      _log('写入异常 $key：尝试从备份还原');
      await _restoreFrom(backupKey, key);
      return const StoreWriteResult(
        ok: false,
        message: '写入异常，已自动从备份还原',
        restored: true,
      );
    }

    final readBack = Storage.getString(key);
    if (readBack != encoded) {
      _log('回读不一致 $key：自动从备份还原');
      await _restoreFrom(backupKey, key);
      return const StoreWriteResult(
        ok: false,
        message: '写后回读校验不一致，已自动从备份还原',
        restored: true,
      );
    }

    _log('写入成功 $key：${encoded.length} 字节，已回读校验');
    return const StoreWriteResult(ok: true, message: '已写入并回读校验通过');
  }

  static Future<void> _restoreFrom(String backupKey, String key) async {
    final raw = Storage.getString(backupKey);
    if (raw != null) {
      await Storage.setString(key, raw);
    }
  }

  /// 写 JSON 列表（报数草稿、排班记录等）。
  static Future<StoreWriteResult> writeJsonList(
    String key,
    List<Map<String, dynamic>> value,
  ) async {
    String encoded;
    try {
      encoded = jsonEncode(value);
    } catch (_) {
      _log('序列化失败 $key：已拒绝写入');
      return const StoreWriteResult(ok: false, message: '数据无法序列化，已拒绝写入');
    }
    return _write(key, encoded);
  }

  /// 写 JSON 对象（时薪表、设置等）。
  static Future<StoreWriteResult> writeJson(String key, Object? value) async {
    String encoded;
    try {
      encoded = jsonEncode(value);
    } catch (_) {
      _log('序列化失败 $key：已拒绝写入');
      return const StoreWriteResult(ok: false, message: '数据无法序列化，已拒绝写入');
    }
    return _write(key, encoded);
  }

  /// 还原到该 key 最近一次备份（对应「开关关闭时还原原始状态」）。
  static Future<StoreWriteResult> restore(String key) async {
    final backupKey = _latestBackup(key);
    if (backupKey == null) {
      _log('还原失败 $key：没有可用备份');
      return const StoreWriteResult(ok: false, message: '没有可用备份，无法断定能否还原');
    }
    final raw = Storage.getString(backupKey) ?? '';
    await Storage.setString(key, raw);
    final ok = Storage.getString(key) == raw;
    _log(ok ? '还原成功 $key' : '还原后回读不一致 $key');
    return StoreWriteResult(
      ok: ok,
      message: ok ? '已从备份还原并回读校验通过' : '还原后回读不一致，请查看诊断',
    );
  }

  /// 只读诊断：两阶段定位（先直接读已知 key，再列备份索引），不写任何业务数据。
  /// 诚实输出：解析不了就说解析不了，不用「成功」掩盖失败。
  static Map<String, dynamic> diagnose(String key) {
    final raw = Storage.getString(key);
    final parseable = _validate(raw);
    var entries = 0;
    if (parseable && raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) entries = decoded.length;
        if (decoded is Map) entries = decoded.length;
      } catch (_) {
        entries = 0;
      }
    }
    final backups = _readIndex()
        .where((e) => e.startsWith('$_backupPrefix$key.'))
        .length;
    return <String, dynamic>{
      'key': key,
      'exists': raw != null,
      'bytes': raw?.length ?? 0,
      'parseable': parseable,
      'entries': entries,
      'backups': backups,
      'verdict': raw == null
          ? '该键尚未写入过数据'
          : (parseable ? '结构完整，可安全写入' : '原值无法解析，写入会被拒绝'),
    };
  }

  static Map<String, dynamic> diagnostics() {
    const keys = <String>[
      StorageKeys.reportDrafts,
      StorageKeys.reportHistory,
      StorageKeys.shifts,
      StorageKeys.hourlyWages,
    ];
    return <String, dynamic>{
      'items': keys.map(diagnose).toList(),
      'events': events.take(30).toList(),
      'readOnly': true,
    };
  }
}
