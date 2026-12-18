import 'dart:async';

import 'package:flutter/foundation.dart';

import 'safe_store.dart';
import 'storage.dart';

class AppState extends ChangeNotifier {
  String nickname = 'Tao work 用户';
  String? avatarPath;
  bool emojiOn = false;
  String myName = '';
  Map<String, double> hourlyWages = <String, double>{};

  Future<void> load() async {
    nickname = Storage.getString(StorageKeys.nickname) ?? nickname;
    avatarPath = Storage.getString(StorageKeys.avatarPath);
    emojiOn = Storage.getBool(StorageKeys.emojiOn);
    myName = Storage.getString(StorageKeys.myName) ?? '';

    final rawWages = Storage.getJson(StorageKeys.hourlyWages);
    if (rawWages != null) {
      hourlyWages = rawWages.map(
        (key, value) => MapEntry(key, (value as num).toDouble()),
      );
    }
    notifyListeners();
  }

  Future<void> setNickname(String value) async {
    final next = value.trim();
    if (next.isEmpty || next == nickname) return;
    nickname = next;
    await Storage.setString(StorageKeys.nickname, next);
    notifyListeners();
  }

  Future<void> setAvatarPath(String? value) async {
    avatarPath = value;
    if (value == null) {
      await Storage.setString(StorageKeys.avatarPath, '');
    } else {
      await Storage.setString(StorageKeys.avatarPath, value);
    }
    notifyListeners();
  }

  Future<void> setEmojiOn(bool value) async {
    emojiOn = value;
    await Storage.setBool(StorageKeys.emojiOn, value);
    notifyListeners();
  }

  Future<void> setMyName(String value) async {
    final next = value.trim();
    if (next == myName) return;
    myName = next;
    await Storage.setString(StorageKeys.myName, next);
    notifyListeners();
  }

  Future<void> setHourlyWage(String name, double wage) async {
    final key = name.trim();
    if (key.isEmpty) return;
    hourlyWages[key] = wage;
    final result = await SafeStore.writeJson(
      StorageKeys.hourlyWages,
      hourlyWages.map((k, v) => MapEntry(k, v)),
    );
    if (!result.ok) {
      // 写入被拒或已自动还原：把内存状态回退到磁盘上的真实值，不谎报成功。
      final saved = Storage.getJson(StorageKeys.hourlyWages);
      hourlyWages = saved == null
          ? <String, double>{}
          : saved.map((k, v) => MapEntry(k, (v as num).toDouble()));
    }
    notifyListeners();
  }

  /// 改姓名时同步迁移时薪设置；新姓名若已有独立时薪则保留新姓名自己的设置。
  Future<void> renameHourlyWage(String from, String to) async {
    final oldKey = from.trim();
    final newKey = to.trim();
    if (oldKey.isEmpty || newKey.isEmpty || oldKey == newKey) return;
    final oldWage = hourlyWages[oldKey];
    if (oldWage == null) return;
    if (!hourlyWages.containsKey(newKey)) hourlyWages[newKey] = oldWage;
    hourlyWages.remove(oldKey);
    final result = await SafeStore.writeJson(
      StorageKeys.hourlyWages,
      hourlyWages.map((k, v) => MapEntry(k, v)),
    );
    if (!result.ok) {
      final saved = Storage.getJson(StorageKeys.hourlyWages);
      hourlyWages = saved == null
          ? <String, double>{}
          : saved.map((k, v) => MapEntry(k, (v as num).toDouble()));
    }
    notifyListeners();
  }

  Future<void> removeHourlyWage(String name) async {
    if (hourlyWages.remove(name) == null) return;
    final result = await SafeStore.writeJson(StorageKeys.hourlyWages, hourlyWages);
    if (!result.ok) {
      final saved = Storage.getJson(StorageKeys.hourlyWages);
      hourlyWages = saved == null
          ? <String, double>{}
          : saved.map((k, v) => MapEntry(k, (v as num).toDouble()));
    }
    notifyListeners();
  }
}
