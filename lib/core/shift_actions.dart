import 'dart:async';

import '../features/schedule/schedule_logic.dart';
import '../models/models.dart';
import 'safe_store.dart';
import 'storage.dart';

/// 排班统一动作层。
///
/// 设计目标（对应用户「我能手动操作的地方，小豆也要可以操作」）：
/// App 界面上的按钮与小豆 / 中继指令，全部调用这里同一套函数，避免两套逻辑
/// 分叉导致「界面能改、小豆改不了」或行为不一致。
///
/// 覆盖 16 项增强里需要写数据 / 校验 / 导出的部分：
/// - 校验：必填、时间格式、结束早于开始、跨夜、工时范围、重复防误（#1/#3/#4/#14）
/// - 冲突：同一人同一天时间重叠、相邻班次间隔过短（#1）
/// - 增改删：add / update / delete（#11）
/// - 模板：save / apply / list / delete（#5）
/// - 换班：add / list / delete（#12）
/// - 导出与复制：文本 / CSV（#15/#16）
/// - 汇总：出勤人数、岗位分布、总工时（#8）
class ShiftActions {
  static final ShiftActions _instance = ShiftActions._internal();
  factory ShiftActions() => _instance;
  ShiftActions._internal();

  /// 排班数据发生写操作后广播，供前台页面即时刷新（小豆改完界面立刻同步）。
  final StreamController<int> _changes = StreamController<int>.broadcast();
  Stream<int> get changes => _changes.stream;
  void notifyChanged() {
    if (!_changes.isClosed) _changes.add(DateTime.now().microsecondsSinceEpoch);
  }

  // ---------- 读取 ----------
  List<ShiftRecord> load() => Storage.getJsonList(StorageKeys.shifts)
      .map(ShiftRecord.fromJson)
      .toList();

  Future<_Write> _write(List<ShiftRecord> shifts) async {
    final normalized = normalizeShifts(shifts, prefix: 'fix');
    final result = await SafeStore.writeJsonList(
      StorageKeys.shifts,
      normalized.map((s) => s.toJson()).toList(),
    );
    if (result.ok) notifyChanged();
    return _Write(result.ok, result.message, result.restored, load().length);
  }

  // ---------- 校验与冲突 ----------
  /// 校验单条班次，返回错误 / 警告 / 标记。
  /// [hours] 为 0 时按起止时间自动核算（#2）。
  Map<String, dynamic> validate({
    required String name,
    required String dateText,
    required int startMinutes,
    required int endMinutes,
    int breakMinutes = 0,
    double hours = 0,
  }) {
    final errors = <String>[];
    final flags = <String>[];

    if (name.trim().isEmpty) errors.add('姓名不能为空');
    final date = DateTime.tryParse(dateText.trim());
    if (date == null) errors.add('日期格式应为 YYYY-MM-DD');

    if (startMinutes < 0 || startMinutes >= 1440) errors.add('开始时间不合法');
    if (endMinutes < 0 || endMinutes >= 1440) errors.add('结束时间不合法');
    if (breakMinutes < 0) errors.add('休息时长不能为负');

    final overnight = endMinutes <= startMinutes;
    if (overnight && errors.where((e) => e.contains('时间不合法')).isEmpty) {
      flags.add('overnight'); // 跨夜（如 22:00-06:00）
    }

    final autoMinutes = shiftMinutes(startMinutes, endMinutes) - breakMinutes;
    final effectiveHours = hours > 0 ? hours : autoMinutes / 60.0;
    if (hours < 0) errors.add('工时为负');
    if (effectiveHours > 12) {
      flags.add('overtime'); // 超过 12 小时
    }
    if (effectiveHours <= 0) errors.add('工时必须大于 0');

    return <String, dynamic>{
      'ok': errors.isEmpty,
      'errors': errors,
      'flags': flags,
      'overnight': overnight,
      'autoHours': (autoMinutes / 60.0),
      'effectiveHours': effectiveHours,
      'date': dateText.trim(),
    };
  }

  /// 同一人同一天时间重叠、相邻过短（#1）。[excludeId] 用于编辑时排除自身。
  List<Map<String, dynamic>> detectConflicts(
    ShiftRecord candidate,
    List<ShiftRecord> all, {
    String? excludeId,
  }) {
    final out = <Map<String, dynamic>>[];
    final sameDay = all.where((s) {
      if (excludeId != null && s.id == excludeId) return false;
      return s.name.trim() == candidate.name.trim() &&
          dateKey(s.date) == dateKey(candidate.date);
    }).toList();

    // 重复防误：同人同天同起止时间（#14）
    for (final s in sameDay) {
      if (s.startMinutes == candidate.startMinutes &&
          s.endMinutes == candidate.endMinutes) {
        out.add(<String, dynamic>{
          'type': 'duplicate',
          'withId': s.id,
          'message':
              '与 ${s.name} ${rangeText(s.startMinutes, s.endMinutes)} 完全重复',
        });
        continue;
      }
      final cs = candidate.startMinutes;
      final ce = candidate.endMinutes <= cs
          ? candidate.endMinutes + 1440
          : candidate.endMinutes;
      final ss = s.startMinutes;
      final se = s.endMinutes <= ss ? s.endMinutes + 1440 : s.endMinutes;
      if (cs < se && ss < ce) {
        out.add(<String, dynamic>{
          'type': 'overlap',
          'withId': s.id,
          'message':
              '与 ${s.name} ${rangeText(s.startMinutes, s.endMinutes)} 时间重叠',
        });
      } else {
        final gap = ss >= ce ? ss - ce : cs - se;
        if (gap > 0 && gap < 30) {
          out.add(<String, dynamic>{
            'type': 'short_gap',
            'withId': s.id,
            'message': '与上一班次仅间隔 $gap 分钟（建议 ≥30 分钟）',
          });
        }
      }
    }
    return out;
  }

  // ---------- 增 / 改 / 删 ----------
  /// 新增班次。[onConflict] = reject 拒绝 / replace 覆盖重复 / append 仍然追加。
  Future<Map<String, dynamic>> add(Map<String, dynamic> p) async {
    final name = (p['name']?.toString() ?? '').trim();
    final dateText = (p['date']?.toString() ?? '').trim();
    final start = p['startMinutes'] is num
        ? (p['startMinutes'] as num).toInt()
        : (toMinutes((p['start']?.toString() ?? '09:00')) ?? 540);
    final end = p['endMinutes'] is num
        ? (p['endMinutes'] as num).toInt()
        : (toMinutes((p['end']?.toString() ?? '18:00')) ?? 1080);
    final breakMinutes = (p['breakMinutes'] is num
        ? (p['breakMinutes'] as num).toInt()
        : int.tryParse(p['breakMinutes']?.toString() ?? '') ?? 0);
    final hours = p['hours'] is num
        ? (p['hours'] as num).toDouble()
        : double.tryParse(p['hours']?.toString() ?? '') ?? 0;
    final role = (p['role']?.toString() ?? '').trim().toUpperCase();
    final staffId = (p['staffId']?.toString() ?? '').trim();
    // 中继/小豆调用默认按重复覆盖，避免批量导入产生重复班次。
    // App 手动新增仍会显式传 append/replace。
    final onConflict = (p['onConflict']?.toString() ?? 'replace').toLowerCase();

    final check = validate(
      name: name,
      dateText: dateText,
      startMinutes: start,
      endMinutes: end,
      breakMinutes: breakMinutes,
      hours: hours,
    );
    if (check['ok'] != true) {
      return _fail('校验未通过：${(check['errors'] as List).join('；')}',
          <String, dynamic>{'check': check});
    }

    final date = DateTime.parse(dateText);
    final candidate = ShiftRecord(
      id: newShiftId('act'),
      name: name,
      date: date,
      startMinutes: start,
      endMinutes: end,
      breakMinutes: breakMinutes,
      recordedHours: hours,
      role: role,
      staffId: staffId,
    );
    final shifts = load();
    final conflicts = detectConflicts(candidate, shifts);
    final hasDuplicate = conflicts.any((c) => c['type'] == 'duplicate');

    if (hasDuplicate && onConflict == 'reject') {
      return _fail('存在重复班次，已取消。请改用 replace 覆盖或 append 追加。',
          <String, dynamic>{'conflicts': conflicts});
    }

    var next = List<ShiftRecord>.of(shifts);
    if (hasDuplicate && onConflict == 'replace') {
      final dup = conflicts.firstWhere((c) => c['type'] == 'duplicate');
      final withId = dup['withId'] as String;
      next = next
          .map((s) => s.id == withId
              ? s.copyWith(
                  recordedHours: hours,
                  breakMinutes: breakMinutes,
                  role: role,
                  staffId: staffId.isNotEmpty ? staffId : s.staffId,
                )
              : s)
          .toList();
    } else {
      next.insert(0, candidate);
    }
    final w = await _write(next);
    return <String, dynamic>{
      'ok': w.ok,
      'message': w.ok
          ? (hasDuplicate && onConflict == 'replace'
              ? '已覆盖重复班次'
              : '已添加 ${name} 的班次')
          : w.message,
      'data': <String, dynamic>{
        'count': w.count,
        'id': candidate.id,
        'check': check,
        'conflicts': conflicts,
        'verified': w.ok,
        'restored': w.restored,
      },
    };
  }

  /// 幂等写入：有 id 按 id 改；否则按「姓名 + 日期 + 起止时间」找旧班次并覆盖，
  /// 找不到才新增。小豆批量导入优先用这个，重复执行不会产生新记录。
  Future<Map<String, dynamic>> upsert(Map<String, dynamic> p) async {
    final id = (p['id']?.toString() ?? '').trim();
    final name = (p['name']?.toString() ?? '').trim();
    final dateText = (p['date']?.toString() ?? '').trim();
    final shifts = load();

    ShiftRecord? existing;
    if (id.isNotEmpty) {
      for (final s in shifts) {
        if (s.id == id) { existing = s; break; }
      }
    }
    if (existing == null && name.isNotEmpty && dateText.isNotEmpty) {
      final start = p['startMinutes'] is num
          ? (p['startMinutes'] as num).toInt()
          : (toMinutes(p['start']?.toString() ?? '') ?? -1);
      final end = p['endMinutes'] is num
          ? (p['endMinutes'] as num).toInt()
          : (toMinutes(p['end']?.toString() ?? '') ?? -1);
      for (final s in shifts) {
        if (s.name.trim() == name &&
            dateKey(s.date) == dateText &&
            (start < 0 || s.startMinutes == start) &&
            (end < 0 || s.endMinutes == end)) {
          existing = s;
          break;
        }
      }
    }

    final body = Map<String, dynamic>.from(p);
    if (existing != null) {
      body['id'] = existing.id;
      final result = await update(body);
      final data = Map<String, dynamic>.from(
        result['data'] is Map ? result['data'] as Map : <String, dynamic>{},
      );
      data['action'] = 'updated';
      result['message'] = '已覆盖既有班次（${existing.name} ${dateText}）';
      result['data'] = data;
      return result;
    }

    body['onConflict'] = 'replace';
    final result = await add(body);
    final data = Map<String, dynamic>.from(
      result['data'] is Map ? result['data'] as Map : <String, dynamic>{},
    );
    data['action'] = 'added';
    result['data'] = data;
    return result;
  }

  /// 批量幂等导入。[p] 里传 shifts / records / items 数组均可。
  Future<Map<String, dynamic>> importShifts(Map<String, dynamic> p) async {
    final raw = p['shifts'] ?? p['records'] ?? p['items'];
    if (raw is! List) return _fail('shifts 必须是数组', <String, dynamic>{});
    final results = <Map<String, dynamic>>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is! Map) {
        results.add(<String, dynamic>{'index': i, 'ok': false, 'message': '条目不是对象'});
        continue;
      }
      final result = await upsert(Map<String, dynamic>.from(item));
      final data = result['data'] is Map
          ? result['data'] as Map
          : <String, dynamic>{};
      results.add(<String, dynamic>{
        'index': i,
        'ok': result['ok'] == true,
        'message': result['message'],
        'id': data['id'],
        'action': data['action'],
      });
    }
    final succeeded = results.where((r) => r['ok'] == true).length;
    return <String, dynamic>{
      'ok': raw.isEmpty || succeeded > 0,
      'message': '导入完成：$succeeded/${raw.length} 条成功',
      'data': <String, dynamic>{
        'total': raw.length,
        'succeeded': succeeded,
        'count': load().length,
        'results': results,
      },
    };
  }

  /// 修改班次：按 id 定位，未提供的字段保持原值。
  Future<Map<String, dynamic>> update(Map<String, dynamic> p) async {
    final id = (p['id']?.toString() ?? '').trim();
    if (id.isEmpty) return _fail('id 必填', <String, dynamic>{});
    final shifts = load();
    final index = shifts.indexWhere((s) => s.id == id);
    if (index < 0) return _fail('未找到 id=$id 的班次', <String, dynamic>{});

    final old = shifts[index];
    final name = (p['name']?.toString() ?? old.name).trim();
    final dateText = (p['date']?.toString() ?? dateKey(old.date)).trim();
    final start = p['startMinutes'] is num
        ? (p['startMinutes'] as num).toInt()
        : (p['start'] != null ? (toMinutes(p['start'].toString()) ?? old.startMinutes) : old.startMinutes);
    final end = p['endMinutes'] is num
        ? (p['endMinutes'] as num).toInt()
        : (p['end'] != null ? (toMinutes(p['end'].toString()) ?? old.endMinutes) : old.endMinutes);
    final breakMinutes = p['breakMinutes'] is num
        ? (p['breakMinutes'] as num).toInt()
        : old.breakMinutes;
    final hours = p['hours'] is num
        ? (p['hours'] as num).toDouble()
        : double.tryParse(p['hours']?.toString() ?? '') ?? old.recordedHours;
    final role = p['role'] != null
        ? p['role'].toString().trim().toUpperCase()
        : old.role;
    final staffId = p['staffId'] != null
        ? p['staffId'].toString().trim()
        : old.staffId;

    final check = validate(
      name: name,
      dateText: dateText,
      startMinutes: start,
      endMinutes: end,
      breakMinutes: breakMinutes,
      hours: hours,
    );
    if (check['ok'] != true) {
      return _fail('校验未通过：${(check['errors'] as List).join('；')}',
          <String, dynamic>{'check': check});
    }

    final updated = ShiftRecord(
      id: old.id,
      name: name,
      date: DateTime.parse(dateText),
      startMinutes: start,
      endMinutes: end,
      breakMinutes: breakMinutes,
      recordedHours: hours,
      role: role,
      staffId: staffId,
    );
    final next = List<ShiftRecord>.of(shifts)
      ..[index] = updated;
    final conflicts = detectConflicts(updated, shifts, excludeId: id);
    final w = await _write(next);
    return <String, dynamic>{
      'ok': w.ok,
      'message': w.ok ? '已修改 ${name} 的班次' : w.message,
      'data': <String, dynamic>{
        'count': w.count,
        'id': id,
        'conflicts': conflicts,
        'check': check,
        'verified': w.ok,
        'restored': w.restored,
      },
    };
  }

  Future<Map<String, dynamic>> delete(Map<String, dynamic> p) async {
    final id = (p['id']?.toString() ?? '').trim();
    if (id.isEmpty) return _fail('id 必填', <String, dynamic>{});
    final shifts = load();
    final before = shifts.length;
    final next = shifts.where((s) => s.id != id).toList();
    if (next.length == before) {
      return _fail('未找到 id=$id 的班次', <String, dynamic>{});
    }
    final w = await _write(next);
    return <String, dynamic>{
      'ok': w.ok,
      'message': w.ok ? '已删除 1 条班次' : w.message,
      'data': <String, dynamic>{'count': w.count, 'verified': w.ok},
    };
  }

  /// 校验整份排班的冲突（供小豆查询，不写数据）。
  Map<String, dynamic> validateAll() {
    final shifts = load();
    final issues = <Map<String, dynamic>>[];
    for (var i = 0; i < shifts.length; i++) {
      final conflicts =
          detectConflicts(shifts[i], shifts, excludeId: shifts[i].id);
      for (final c in conflicts) {
        issues.add(<String, dynamic>{
          ...c,
          'shiftId': shifts[i].id,
          'name': shifts[i].name,
          'date': dateKey(shifts[i].date),
        });
      }
    }
    return <String, dynamic>{
      'ok': issues.isEmpty,
      'count': shifts.length,
      'issues': issues,
    };
  }

  // ---------- 模板（#5） ----------
  List<Map<String, dynamic>> listTemplates() =>
      Storage.getJsonList(StorageKeys.shiftTemplates);

  Future<Map<String, dynamic>> saveTemplate(Map<String, dynamic> p) async {
    final name = (p['name']?.toString() ?? '').trim();
    final start = p['startMinutes'] is num
        ? (p['startMinutes'] as num).toInt()
        : (toMinutes(p['start']?.toString() ?? '') ?? -1);
    final end = p['endMinutes'] is num
        ? (p['endMinutes'] as num).toInt()
        : (toMinutes(p['end']?.toString() ?? '') ?? -1);
    if (name.isEmpty || start < 0 || end < 0) {
      return _fail('name / start / end 必填且格式正确', <String, dynamic>{});
    }
    final tpl = <String, dynamic>{
      'id': (p['id']?.toString() ?? newShiftId('tpl')),
      'name': name,
      'startMinutes': start,
      'endMinutes': end,
      'breakMinutes': p['breakMinutes'] is num
          ? (p['breakMinutes'] as num).toInt()
          : 0,
      'role': (p['role']?.toString() ?? '').toUpperCase(),
      'createdAt': DateTime.now().toIso8601String(),
    };
    final list = List<Map<String, dynamic>>.of(listTemplates());
    final idx = list.indexWhere((t) => t['name'] == name);
    if (idx >= 0) {
      tpl['id'] = list[idx]['id'];
      list[idx] = tpl;
    } else {
      list.insert(0, tpl);
    }
    final ok = await Storage.setJsonList(StorageKeys.shiftTemplates, list);
    return <String, dynamic>{
      'ok': ok,
      'message': ok ? '已保存班次模板 $name' : '保存模板失败',
      'data': <String, dynamic>{'count': list.length, 'template': tpl},
    };
  }

  Future<Map<String, dynamic>> deleteTemplate(Map<String, dynamic> p) async {
    final id = p['id']?.toString() ?? '';
    final list = listTemplates().where((t) => t['id'] != id).toList();
    final ok = await Storage.setJsonList(StorageKeys.shiftTemplates, list);
    return <String, dynamic>{
      'ok': ok,
      'message': ok ? '已删除模板' : '删除失败',
      'data': <String, dynamic>{'count': list.length},
    };
  }

  /// 应用模板到指定日期（可多天）：dates 为 YYYY-MM-DD 列表。
  Future<Map<String, dynamic>> applyTemplate(Map<String, dynamic> p) async {
    final id = p['id']?.toString() ?? '';
    final tpl = listTemplates().firstWhere(
      (t) => t['id'] == id,
      orElse: () => <String, dynamic>{},
    );
    if (tpl.isEmpty) return _fail('未找到模板 id=$id', <String, dynamic>{});
    final rawDates = p['dates'];
    final dates = rawDates is List
        ? rawDates.map((d) => d.toString()).toList()
        : <String>[(p['date']?.toString() ?? dateKey(DateTime.now()))];
    final name = (p['name']?.toString() ?? '').trim();
    if (name.isEmpty) return _fail('应用模板需要 name', <String, dynamic>{});

    var applied = 0;
    final shifts = load();
    var next = List<ShiftRecord>.of(shifts);
    for (final d in dates) {
      final date = DateTime.tryParse(d);
      if (date == null) continue;
      final rec = ShiftRecord(
        id: newShiftId('tpl'),
        name: name,
        date: date,
        startMinutes: (tpl['startMinutes'] as num?)?.toInt() ?? 540,
        endMinutes: (tpl['endMinutes'] as num?)?.toInt() ?? 1080,
        breakMinutes: (tpl['breakMinutes'] as num?)?.toInt() ?? 0,
        role: tpl['role']?.toString() ?? '',
      );
      // 同人同天同时间段已存在则跳过，避免重复套用。
      final dup = next.any((s) =>
          s.name == rec.name &&
          dateKey(s.date) == dateKey(rec.date) &&
          s.startMinutes == rec.startMinutes &&
          s.endMinutes == rec.endMinutes);
      if (dup) continue;
      next.insert(0, rec);
      applied++;
    }
    final w = await _write(next);
    return <String, dynamic>{
      'ok': w.ok,
      'message': w.ok ? '已套用模板到 $applied 天' : w.message,
      'data': <String, dynamic>{'applied': applied, 'count': w.count},
    };
  }

  // ---------- 换班记录（#12） ----------
  List<Map<String, dynamic>> listSwaps() =>
      Storage.getJsonList(StorageKeys.shiftSwaps);

  Future<Map<String, dynamic>> addSwap(Map<String, dynamic> p) async {
    final fromName = (p['fromName']?.toString() ?? '').trim();
    final toName = (p['toName']?.toString() ?? '').trim();
    if (fromName.isEmpty || toName.isEmpty) {
      return _fail('fromName 与 toName 必填', <String, dynamic>{});
    }
    final swap = <String, dynamic>{
      'id': p['id']?.toString() ?? newShiftId('swap'),
      'date': (p['date']?.toString() ?? dateKey(DateTime.now())).trim(),
      'fromName': fromName,
      'toName': toName,
      'original': (p['original']?.toString() ?? ''),
      'replacement': (p['replacement']?.toString() ?? ''),
      'reason': (p['reason']?.toString() ?? ''),
      'status': (p['status']?.toString() ?? 'pending'),
      'createdAt': DateTime.now().toIso8601String(),
    };
    final list = List<Map<String, dynamic>>.of(listSwaps());
    list.insert(0, swap);
    final ok = await Storage.setJsonList(StorageKeys.shiftSwaps, list);
    return <String, dynamic>{
      'ok': ok,
      'message': ok ? '已记录换班' : '记录失败',
      'data': <String, dynamic>{'count': list.length, 'swap': swap},
    };
  }

  Future<Map<String, dynamic>> updateSwap(Map<String, dynamic> p) async {
    final id = p['id']?.toString() ?? '';
    final list = List<Map<String, dynamic>>.of(listSwaps());
    final idx = list.indexWhere((s) => s['id'] == id);
    if (idx < 0) return _fail('未找到换班记录 id=$id', <String, dynamic>{});
    final item = Map<String, dynamic>.from(list[idx]);
    for (final key in <String>['status', 'reason', 'replacement']) {
      if (p.containsKey(key)) item[key] = p[key]?.toString() ?? '';
    }
    list[idx] = item;
    final ok = await Storage.setJsonList(StorageKeys.shiftSwaps, list);
    return <String, dynamic>{
      'ok': ok,
      'message': ok ? '已更新换班记录' : '更新失败',
      'data': <String, dynamic>{'swap': item},
    };
  }

  Future<Map<String, dynamic>> deleteSwap(Map<String, dynamic> p) async {
    final id = p['id']?.toString() ?? '';
    final list = listSwaps().where((s) => s['id'] != id).toList();
    final ok = await Storage.setJsonList(StorageKeys.shiftSwaps, list);
    return <String, dynamic>{
      'ok': ok,
      'message': ok ? '已删除换班记录' : '删除失败',
      'data': <String, dynamic>{'count': list.length},
    };
  }

  // ---------- 汇总 / 导出 / 复制（#8/#15/#16） ----------
  Map<String, dynamic> summary({String? start, String? end}) {
    final shifts = load().where((s) {
      final key = dateKey(s.date);
      if (start != null && key.compareTo(start) < 0) return false;
      if (end != null && key.compareTo(end) > 0) return false;
      return true;
    }).toList();
    final names = <String>[];
    final roleCount = <String, int>{};
    var totalMinutes = 0;
    var restTotal = 0;
    final dayPeople = <String, Set<String>>{};
    for (final s in shifts) {
      if (!names.contains(s.name)) names.add(s.name);
      final role = s.role.isEmpty ? '未分类' : s.role;
      roleCount[role] = (roleCount[role] ?? 0) + 1;
      totalMinutes += (shiftMinutes(s.startMinutes, s.endMinutes) -
              s.breakMinutes)
          .clamp(0, 1440);
      if (s.recordedHours > 0) {
        final actual = shiftMinutes(s.startMinutes, s.endMinutes);
        final recorded = (s.recordedHours * 60).round();
        restTotal += restMinutes(actual, recorded) ?? 0;
      }
      dayPeople.putIfAbsent(dateKey(s.date), () => <String>{}).add(s.name);
    }
    return <String, dynamic>{
      'shiftCount': shifts.length,
      'peopleCount': names.length,
      'dayCount': dayPeople.length,
      'roleCount': roleCount,
      'totalHours': (totalMinutes / 60.0),
      'restMinutes': restTotal,
      'restText': restText(restTotal),
      'restRule': '实际时间 - 记录时间 + 每满4小时加10分钟',
      'names': names,
    };
  }

  /// 纯文本导出，列结构与纸质表一致（日期 / 姓名 / 岗位 / 班次 / 工时 / 跨夜）。
  String exportText({String? start, String? end}) {
    final shifts = load().where((s) {
      final key = dateKey(s.date);
      if (start != null && key.compareTo(start) < 0) return false;
      if (end != null && key.compareTo(end) > 0) return false;
      return true;
    }).toList()
      ..sort((a, b) {
        final d = dateKey(a.date).compareTo(dateKey(b.date));
        return d != 0 ? d : a.startMinutes.compareTo(b.startMinutes);
      });
    final buf = StringBuffer()
      ..writeln('排班表 ${start ?? '全部'} ~ ${end ?? '全部'}')
      ..writeln('日期 | 姓名 | 岗位 | 班次 | 工时 | 标记');
    for (final s in shifts) {
      final hours = s.hours;
      final flags = <String>[];
      if (s.endMinutes <= s.startMinutes) flags.add('跨夜');
      if (hours > 12) flags.add('超时');
      if (s.breakMinutes > 0) flags.add('休息${s.breakMinutes}分');
      buf.writeln(
        '${dateKey(s.date)} | ${s.name} | ${s.role.isEmpty ? '-' : s.role} | '
        '${rangeText(s.startMinutes, s.endMinutes)} | '
        '${hours.toStringAsFixed(hours == hours.roundToDouble() ? 0 : 1)}h | '
        '${flags.join('/')}',
      );
    }
    return buf.toString();
  }

  String exportCsv({String? start, String? end}) {
    final shifts = load().where((s) {
      final key = dateKey(s.date);
      if (start != null && key.compareTo(start) < 0) return false;
      if (end != null && key.compareTo(end) > 0) return false;
      return true;
    }).toList();
    final buf = StringBuffer()..writeln('日期,姓名,岗位,开始,结束,休息分钟,工时,跨夜');
    for (final s in shifts) {
      String cell(String v) => '"${v.replaceAll('"', '""')}"';
      buf.writeln([
        cell(dateKey(s.date)),
        cell(s.name),
        cell(s.role),
        cell(formatTime(s.startMinutes)),
        cell(formatTime(s.endMinutes)),
        s.breakMinutes,
        s.hours.toStringAsFixed(2),
        s.endMinutes <= s.startMinutes ? 1 : 0,
      ].join(','));
    }
    return buf.toString();
  }
}

class _Write {
  final bool ok;
  final String message;
  final bool restored;
  final int count;
  const _Write(this.ok, this.message, this.restored, this.count);
}

Map<String, dynamic> _fail(String message, Map<String, dynamic> data) =>
    <String, dynamic>{'ok': false, 'message': message, 'data': data};
