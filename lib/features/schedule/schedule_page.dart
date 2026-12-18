import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/native_service.dart';
import '../../core/shift_actions.dart';
import '../../core/storage.dart';
import '../../models/models.dart';
import '../../widgets/ui.dart';
import 'document_parser.dart';
import 'schedule_logic.dart';
import 'table_parser.dart';
import 'wage_logic.dart';

enum PeriodMode { period, month, custom }

class _DateRange {
  final String? start;
  final String? end;

  const _DateRange(this.start, this.end);
}

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key});

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  List<ShiftRecord> _shifts = <ShiftRecord>[];
  PeriodMode _mode = PeriodMode.period;
  String _periodKey = currentPeriod();
  DateTime _month = DateTime.now();
  DateTime _customStart = DateTime.now().subtract(const Duration(days: 30));
  DateTime _customEnd = DateTime.now();
  DateTime _selectedDate = DateTime.now();
  TimeOfDay _start = const TimeOfDay(hour: 8, minute: 0);
  TimeOfDay _end = const TimeOfDay(hour: 21, minute: 0);
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _hoursController = TextEditingController();
  final TextEditingController _pasteController = TextEditingController();
  final ImagePicker _picker = ImagePicker();
  String _sortKey = 'salary';
  int _dayView = 0;
  final Map<String, TextEditingController> _wageControllers =
      <String, TextEditingController>{};
  StreamSubscription<int>? _shiftChangeSub;

  @override
  void initState() {
    super.initState();
    // 小豆 / 中继改了排班后，动作层广播，界面即时重载（手动与小豆对等）。
    _shiftChangeSub = ShiftActions().changes.listen((_) => _reloadFromStore());
    final raw = Storage.getJsonList(StorageKeys.shifts)
        .map(ShiftRecord.fromJson)
        .toList();
    final normalized = normalizeShifts(raw, prefix: 'fix');
    _shifts = normalized;
    var changed = normalized.length != raw.length;
    if (!changed) {
      for (var i = 0; i < raw.length; i++) {
        if (raw[i].id != normalized[i].id) {
          changed = true;
          break;
        }
      }
    }
    if (changed) unawaited(_saveShifts());
    final appState = context.read<AppState>();
    _nameController.text = appState.myName;
  }

  @override
  void dispose() {
    _shiftChangeSub?.cancel();
    _nameController.dispose();
    _hoursController.dispose();
    _pasteController.dispose();
    for (final controller in _wageControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _reloadFromStore() {
    if (!mounted) return;
    setState(() {
      _shifts = normalizeShifts(
        Storage.getJsonList(StorageKeys.shifts)
            .map(ShiftRecord.fromJson)
            .toList(),
        prefix: 'fix',
      );
    });
  }

  /// 当前周期概览：出勤人数、岗位分布、总工时（#8）。
  Map<String, dynamic> _overview() {
    final range = _range;
    return ShiftActions().summary(start: range.start, end: range.end);
  }

  /// 概览卡片：今日高亮出勤、人数/工时汇总、岗位色块、冲突提示（#1/#6/#7/#8/#9）。
  Widget _overviewCard() {
    final overview = _overview();
    final conflicts = _conflictIds();
    final people = (overview['peopleCount'] as num?)?.toInt() ?? 0;
    final totalHours = (overview['totalHours'] as num?) ?? 0;
    final shiftCount = (overview['shiftCount'] as num?)?.toInt() ?? 0;
    final roleCount = (overview['roleCount'] as Map?) ?? const <String, int>{};
    final hoursText = totalHours == totalHours.roundToDouble()
        ? '${totalHours.round()}'
        : totalHours.toStringAsFixed(1);
    final isToday = dateKey(_selectedDate) == todayKey();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  isToday ? Icons.today : Icons.calendar_month_outlined,
                  size: 16,
                  color: isToday
                      ? AppTokens.accent(context)
                      : AppTokens.secondary(context),
                ),
                const SizedBox(width: 6),
                Text(
                  isToday ? '今日 · ${_periodLabel}' : _periodLabel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isToday ? FontWeight.w600 : FontWeight.normal,
                    color: isToday
                        ? AppTokens.accentInk(context)
                        : AppTokens.secondary(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                _overviewCell('班次', '$shiftCount'),
                _overviewCell('出勤人数', '$people'),
                _overviewCell('总工时', '${hoursText}h'),
              ],
            ),
            if (roleCount.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                children: roleCount.entries.map((e) {
                  final color = _roleColor(context, e.key.toString());
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${e.key} ${e.value}',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTokens.secondary(context),
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ],
            if (conflicts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.warning_amber_rounded,
                        size: 16, color: AppTokens.dangerInk(context)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '检测到 ${conflicts.length} 条班次存在时间冲突或重复，已在列表中标红',
                        style: TextStyle(fontSize: 12, color: AppTokens.dangerInk(context)),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _overviewCell(String label, String value) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(label,
                style: TextStyle(fontSize: 12, color: AppTokens.secondary(context))),
            const SizedBox(height: 3),
            Text(
              value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: AppTokens.primaryText(context),
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );

  /// 有冲突 / 重复的班次 id 集合，用于界面标红（#1/#14）。
  Set<String> _conflictIds() {
    final ids = <String>{};
    for (final s in _shifts) {
      final conflicts = ShiftActions().detectConflicts(s, _shifts, excludeId: s.id);
      if (conflicts.isNotEmpty) {
        ids.add(s.id);
        for (final c in conflicts) {
          final other = c['withId']?.toString();
          if (other != null) ids.add(other);
        }
      }
    }
    return ids;
  }

  /// 岗位角色对应的标签色（#6）。
  Color _roleColor(BuildContext context, String role) {
    switch (role.trim().toUpperCase()) {
      case 'SM':
        return AppTokens.accent(context);
      case 'BA':
        return AppTokens.statusGreen(context);
      case 'SS':
        return AppTokens.isDark(context)
            ? AppTokens.darkBlueInk
            : AppTokens.blueInk;
      default:
        return AppTokens.secondary(context);
    }
  }

  /// 复制本周排班文本，并提示（#15/#16）。
  Future<void> _copyWeekText() async {
    final range = _range;
    final text = ShiftActions().exportText(start: range.start, end: range.end);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _snack('已复制本周排班文本，可粘贴到店长群 / 企微');
  }

  /// 导出当前周期排班为 CSV（表格，可粘贴到表格软件）（#15）。
  Future<void> _exportWeekText() async {
    final range = _range;
    final csv = ShiftActions().exportCsv(start: range.start, end: range.end);
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;
    _snack('已复制 CSV 排班表，可粘贴到表格 / 发店长群');
  }

  /// 班次模板管理入口（#5）。
  Future<void> _openTemplates() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext ctx) => _TemplatesSheet(
        onSaved: () => _snack('模板已保存'),
      ),
    );
  }

  /// 换班记录入口（#12）。
  Future<void> _openSwaps() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext ctx) => const _SwapsSheet(),
    );
  }

  Future<void> _saveShifts() =>
      Storage.setJsonList(StorageKeys.shifts, _shifts.map((s) => s.toJson()).toList());

  _DateRange get _range {
    switch (_mode) {
      case PeriodMode.period:
        final range = periodRange(_periodKey);
        return _DateRange(range?.start, range?.end);
      case PeriodMode.month:
        final y = _month.year;
        final m = _month.month;
        return _DateRange(
          '$y-${_pad2(m)}-01',
          '$y-${_pad2(m)}-${_pad2(DateTime(y, m + 1, 0).day)}',
        );
      case PeriodMode.custom:
        return _DateRange(dateKey(_customStart), dateKey(_customEnd));
    }
  }

  String _pad2(int n) => n < 10 ? '0$n' : '$n';

  String _timeText(TimeOfDay t) => '${_pad2(t.hour)}:${_pad2(t.minute)}';

  String get _periodLabel {
    switch (_mode) {
      case PeriodMode.period:
        return periodRange(_periodKey)?.label ?? _periodKey;
      case PeriodMode.month:
        return '${_month.year}年${_month.month}月';
      case PeriodMode.custom:
        return '自定义日期';
    }
  }

  String get _periodRangeText {
    final range = _range;
    return '${range.start ?? '—'} 至 ${range.end ?? '—'}';
  }

  List<ShiftStats> get _stats {
    final range = _range;
    return statsInRange(_shifts, start: range.start, end: range.end);
  }

  WageSettlement get _settlement {
    final wages = context.read<AppState>().hourlyWages;
    return settle(_stats, wages);
  }

  void _movePeriod(int delta) {
    setState(() {
      if (_mode == PeriodMode.period) {
        final next = shiftPeriod(_periodKey, delta);
        if (next.isNotEmpty) _periodKey = next;
      } else if (_mode == PeriodMode.month) {
        _month = DateTime(_month.year, _month.month + delta, 1);
      } else {
        final shift = Duration(days: 30 * delta);
        _customStart = _customStart.add(shift);
        _customEnd = _customEnd.add(shift);
        _clampSelectedToCustomRange();
      }
    });
  }

  /// 把选中的日期限制在自定义范围内，保证按天条里始终有高亮项。
  void _clampSelectedToCustomRange() {
    final key = dateKey(_selectedDate);
    if (key.compareTo(dateKey(_customStart)) < 0) {
      _selectedDate = _customStart;
    } else if (key.compareTo(dateKey(_customEnd)) > 0) {
      _selectedDate = _customEnd;
    }
  }

  /// 快速选中今天；如果今天不在当前自定义范围里，把范围切到本周。
  void _selectToday() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    setState(() {
      final key = dateKey(today);
      if (key.compareTo(dateKey(_customStart)) < 0 ||
          key.compareTo(dateKey(_customEnd)) > 0) {
        final monday = today.subtract(Duration(days: today.weekday - 1));
        _customStart = monday;
        _customEnd = monday.add(const Duration(days: 6));
      }
      _selectedDate = today;
    });
  }

  /// 快速跳到上一周 / 本周 / 下一周（周一到周日），并选中对应的同一天。
  void _selectWeekOffset(int offset) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final monday = today
        .subtract(Duration(days: today.weekday - 1))
        .add(Duration(days: 7 * offset));
    final sunday = monday.add(const Duration(days: 6));
    final sameWeekday = monday.add(Duration(days: today.weekday - 1));
    setState(() {
      _customStart = monday;
      _customEnd = sunday;
      _selectedDate = sameWeekday;
    });
  }

  List<DateTime> _customDays() {
    final days = <DateTime>[];
    final end = DateTime(_customEnd.year, _customEnd.month, _customEnd.day);
    var day = DateTime(_customStart.year, _customStart.month, _customStart.day);
    while (!day.isAfter(end) && days.length < 366) {
      days.add(day);
      day = DateTime(day.year, day.month, day.day + 1);
    }
    return days;
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  Future<void> _addShift() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _snack('请先填写姓名');
      return;
    }
    final hours = double.tryParse(_hoursController.text.trim()) ?? 0;
    final start = _start.hour * 60 + _start.minute;
    final end = _end.hour * 60 + _end.minute;

    // 用统一动作层做结构化校验（必填 / 时间格式 / 跨夜 / 工时范围）（#2/#3/#4）。
    final check = ShiftActions().validate(
      name: name,
      dateText: dateKey(_selectedDate),
      startMinutes: start,
      endMinutes: end,
      hours: hours,
    );
    if (check['ok'] != true) {
      _snack('校验未通过：${(check['errors'] as List).join('；')}');
      return;
    }
    final candidate = ShiftRecord(
      id: 'preview',
      name: name,
      date: _selectedDate,
      startMinutes: start,
      endMinutes: end,
      recordedHours: hours,
    );
    final conflicts = ShiftActions().detectConflicts(candidate, _shifts);

    var onConflict = 'append';
    if (conflicts.isNotEmpty) {
      final duplicate = conflicts.any((c) => c['type'] == 'duplicate');
      final choice = await showAppConfirmDialog(
        context,
        title: duplicate ? '重复班次' : '班次时间冲突',
        message: '${conflicts.first['message']}。\n请选择处理方式：',
        confirmText: duplicate ? '覆盖原班次' : '仍然添加',
        cancelText: '取消',
      );
      if (choice != true || !mounted) return;
      // 覆盖 = replace；普通冲突选择继续 = append。
      onConflict = duplicate ? 'replace' : 'append';
    }

    FocusScope.of(context).unfocus();
    final result = await ShiftActions().add(<String, dynamic>{
      'name': name,
      'date': dateKey(_selectedDate),
      'startMinutes': start,
      'endMinutes': end,
      'hours': hours,
      'onConflict': onConflict,
    });
    if (!mounted) return;
    if (result['ok'] == true) {
      _hoursController.clear();
      _reloadFromStore();
    }
    _snack(result['message']?.toString() ?? '操作完成');
  }

  Future<void> _deleteShift(ShiftRecord shift) async {
    final index = _shifts.indexWhere((s) => s.id == shift.id);
    if (index < 0) return;
    setState(() => _shifts.removeAt(index));
    await _saveShifts();
    if (!mounted) return;
    _snack('已删除 ${shift.name} 的班次');
  }

  /// 导入混合：给每条新记录分配全新唯一 ID，合并同人同天同时间段的重复项。
  /// 返回被合并/跳过的重复条数。
  Future<int> _mergeImported(List<ShiftRecord> incoming) async {
    final fresh = incoming
        .map((s) => ShiftRecord(
              id: newShiftId('imp'),
              name: s.name.trim(),
              date: s.date,
              startMinutes: s.startMinutes,
              endMinutes: s.endMinutes,
              breakMinutes: s.breakMinutes,
              recordedHours: s.recordedHours,
            ))
        .where((s) => s.name.isNotEmpty)
        .toList();
    final before = _shifts.length;
    final next = normalizeShifts(
      <ShiftRecord>[...fresh, ..._shifts],
      prefix: 'fix',
    );
    final skipped = before + fresh.length - next.length;
    setState(() => _shifts = next);
    await _saveShifts();
    return skipped;
  }

  Future<DateTime?> _pickCupertinoDate(
    BuildContext rootCtx,
    DateTime initial,
    String title,
  ) async {
    var picked = initial;
    return showCupertinoModalPopup<DateTime>(
      context: rootCtx,
      builder: (BuildContext ctx) {
        return _pickerSheet(
          ctx,
          title: title,
          onCancel: () => Navigator.of(ctx).pop(),
          onDone: () => Navigator.of(ctx).pop(picked),
          child: CupertinoTheme(
            data: CupertinoThemeData(
              brightness:
                  AppTokens.isDark(ctx) ? Brightness.dark : Brightness.light,
            ),
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.date,
              initialDateTime: initial,
              minimumDate: DateTime(2020, 1, 1),
              maximumDate: DateTime(2035, 12, 31),
              onDateTimeChanged: (DateTime value) => picked = value,
            ),
          ),
        );
      },
    );
  }

  Future<TimeOfDay?> _pickCupertinoTime(
    BuildContext rootCtx,
    TimeOfDay initial,
    String title,
  ) async {
    var picked = initial;
    return showCupertinoModalPopup<TimeOfDay>(
      context: rootCtx,
      builder: (BuildContext ctx) {
        return _pickerSheet(
          ctx,
          title: title,
          onCancel: () => Navigator.of(ctx).pop(),
          onDone: () => Navigator.of(ctx).pop(picked),
          child: CupertinoTheme(
            data: CupertinoThemeData(
              brightness:
                  AppTokens.isDark(ctx) ? Brightness.dark : Brightness.light,
            ),
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.time,
              use24hFormat: true,
              initialDateTime:
                  DateTime(2000, 1, 1, initial.hour, initial.minute),
              onDateTimeChanged: (DateTime value) {
                picked = TimeOfDay(hour: value.hour, minute: value.minute);
              },
            ),
          ),
        );
      },
    );
  }

  /// 修改已导入/已录入的班次：姓名、日期、开始/结束时间与记录工时都可改。
  /// 编辑弹层自己持有输入控制器并在销毁时释放，避免关闭动画期间控制器被提前释放。
  Future<void> _editShift(ShiftRecord shift) async {
    final updated = await showModalBottomSheet<ShiftRecord>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetCtx) => _ShiftEditSheet(
        shift: shift,
        pickDate: _pickCupertinoDate,
        pickTime: _pickCupertinoTime,
      ),
    );
    if (updated == null || !mounted) return;
    FocusScope.of(context).unfocus();
    final beforeCount = _shifts.length;
    setState(() {
      final index = _shifts.indexWhere((ShiftRecord s) => s.id == updated.id);
      if (index < 0) return;
      _shifts[index] = updated;
      _shifts = normalizeShifts(_shifts, prefix: 'fix');
    });
    await _saveShifts();
    if (!mounted) return;
    _snack(_shifts.length < beforeCount
        ? '已修改 ${updated.name} 的班次，并合并了同人同班次的重复记录'
        : '已修改 ${updated.name} 的班次');
  }

  /// 工时与薪资里直接改姓名：该姓名下全部班次一起改名，同步迁移时薪设置。
  Future<void> _renamePerson(String oldName) async {
    final appState = context.read<AppState>();
    final next = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetCtx) => _NameEditSheet(
        title: '修改姓名',
        initialName: oldName,
      ),
    );
    if (next == null || !mounted) return;
    final newName = next.trim();
    if (newName.isEmpty || newName == oldName) return;
    FocusScope.of(context).unfocus();
    final beforeCount = _shifts.length;
    var affected = 0;
    setState(() {
      _shifts = _shifts.map((ShiftRecord s) {
        if (s.name != oldName) return s;
        affected += 1;
        return s.copyWith(name: newName);
      }).toList();
      _shifts = normalizeShifts(_shifts, prefix: 'fix');
    });
    await _saveShifts();
    await appState.renameHourlyWage(oldName, newName);
    if (appState.myName == oldName) {
      await appState.setMyName(newName);
      _nameController.text = newName;
    }
    // 旧姓名 / 新姓名的时薪输入框重新按最新时薪生成，旧控制器等重建完再释放。
    final stale = <TextEditingController>[];
    for (final key in <String>{oldName, newName}) {
      final controller = _wageControllers.remove(key);
      if (controller != null) stale.add(controller);
    }
    if (mounted) setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final controller in stale) {
        controller.dispose();
      }
    });
    if (!mounted) return;
    final merged = beforeCount - _shifts.length;
    _snack(merged > 0
        ? '已将 $oldName 改为 $newName（$affected 条班次，已合并 $merged 条重复）'
        : '已将 $oldName 改为 $newName（$affected 条班次）');
  }

  Widget _pickerSheet(
    BuildContext ctx, {
    required String title,
    required VoidCallback onCancel,
    required VoidCallback onDone,
    required Widget child,
  }) {
    final bottom = MediaQuery.of(ctx).padding.bottom;
    return Container(
      height: 340 + bottom,
      padding: EdgeInsets.only(bottom: bottom),
      decoration: BoxDecoration(
        color: CupertinoColors.systemBackground.resolveFrom(ctx),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: Column(
        children: <Widget>[
          const SizedBox(height: 8),
          Container(
            width: 36,
            height: 5,
            decoration: BoxDecoration(
              color: AppTokens.hairline(ctx),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          SizedBox(
            height: 52,
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Pressable(
                      onTap: onCancel,
                      child: Container(
                        height: 52,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        alignment: Alignment.center,
                        child: Text(
                          '取消',
                          style: TextStyle(
                            fontSize: 16,
                            color: AppTokens.secondary(ctx),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.primaryText(ctx),
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Pressable(
                      onTap: onDone,
                      child: Container(
                        height: 52,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        alignment: Alignment.center,
                        child: Text(
                          '完成',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppTokens.accent(ctx),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }

  Future<void> _pickDate() async {
    var picked = _selectedDate;
    final result = await showCupertinoModalPopup<DateTime>(
      context: context,
      builder: (BuildContext ctx) {
        final isDark = AppTokens.isDark(ctx);
        return _pickerSheet(
          ctx,
          title: '选择日期',
          onCancel: () => Navigator.of(ctx).pop(),
          onDone: () => Navigator.of(ctx).pop(picked),
          child: CupertinoTheme(
            data: CupertinoThemeData(
              brightness: isDark ? Brightness.dark : Brightness.light,
            ),
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.date,
              initialDateTime: _selectedDate,
              minimumDate: DateTime(2020, 1, 1),
              maximumDate: DateTime(2035, 12, 31),
              onDateTimeChanged: (DateTime value) => picked = value,
            ),
          ),
        );
      },
    );
    if (result == null || !mounted) return;
    setState(() => _selectedDate = result);
  }

  Future<void> _pickCustomDate(bool isStart) async {
    final initial = isStart ? _customStart : _customEnd;
    var picked = initial;
    final result = await showCupertinoModalPopup<DateTime>(
      context: context,
      builder: (BuildContext ctx) {
        final isDark = AppTokens.isDark(ctx);
        return _pickerSheet(
          ctx,
          title: isStart ? '自定义开始日期' : '自定义结束日期',
          onCancel: () => Navigator.of(ctx).pop(),
          onDone: () => Navigator.of(ctx).pop(picked),
          child: CupertinoTheme(
            data: CupertinoThemeData(
              brightness: isDark ? Brightness.dark : Brightness.light,
            ),
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.date,
              initialDateTime: initial,
              minimumDate: DateTime(2020, 1, 1),
              maximumDate: DateTime(2035, 12, 31),
              onDateTimeChanged: (DateTime value) => picked = value,
            ),
          ),
        );
      },
    );
    if (result == null || !mounted) return;
    setState(() {
      final d = DateTime(result.year, result.month, result.day);
      if (isStart) {
        _customStart = d;
        if (_customEnd.isBefore(d)) _customEnd = d;
      } else {
        _customEnd = d;
        if (_customStart.isAfter(d)) _customStart = d;
      }
      _clampSelectedToCustomRange();
    });
  }

  Future<void> _pickTime(bool isStart) async {
    var picked = isStart ? _start : _end;
    final initial = DateTime(2000, 1, 1, picked.hour, picked.minute);
    final result = await showCupertinoModalPopup<TimeOfDay>(
      context: context,
      builder: (BuildContext ctx) {
        final isDark = AppTokens.isDark(ctx);
        return _pickerSheet(
          ctx,
          title: isStart ? '开始时间' : '结束时间',
          onCancel: () => Navigator.of(ctx).pop(),
          onDone: () => Navigator.of(ctx).pop(picked),
          child: CupertinoTheme(
            data: CupertinoThemeData(
              brightness: isDark ? Brightness.dark : Brightness.light,
            ),
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.time,
              use24hFormat: true,
              initialDateTime: initial,
              onDateTimeChanged: (DateTime value) {
                picked = TimeOfDay(hour: value.hour, minute: value.minute);
              },
            ),
          ),
        );
      },
    );
    if (result == null || !mounted) return;
    setState(() {
      if (isStart) {
        _start = result;
      } else {
        _end = result;
      }
    });
  }

  Future<void> _openPasteDialog() async {
    final result = await showDialog<TableParseResult>(
      context: context,
      builder: (BuildContext ctx) {
        return AppDialogShell(
          title: '粘贴表格文本',
          content: Container(
            height: 170,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: AppTokens.softFill(ctx),
              borderRadius: BorderRadius.circular(12),
            ),
            child: TextField(
              controller: _pasteController,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              keyboardType: TextInputType.multiline,
              style: TextStyle(
                fontSize: 15,
                height: 1.4,
                color: AppTokens.primaryText(ctx),
              ),
              cursorColor: AppTokens.accent(ctx),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: '从表格复制后粘贴，列之间用 Tab 或多个空格分隔',
                hintStyle: TextStyle(
                  fontSize: 14,
                  color: AppTokens.secondary(ctx),
                ),
              ),
            ),
          ),
          actions: <Widget>[
            AppSecondaryButton(
              text: '取消',
              onPressed: () => Navigator.of(ctx).pop(),
            ),
            AppPrimaryButton(
              text: '解析',
              onPressed: () => Navigator.of(ctx)
                  .pop(parsePastedText(_pasteController.text)),
            ),
          ],
        );
      },
    );
    if (result == null || !mounted) return;
    if (result.warnings.isNotEmpty && result.shifts.isEmpty) {
      _snack(result.warnings.first);
      return;
    }
    final confirmed = await showAppConfirmDialog(
      context,
      title: '确认导入',
      message: '识别到 ${result.dates.length} 个日期、${result.names.length} 人、'
          '${result.shifts.length} 条班次。${result.warnings.join(' ')}',
      cancelText: '取消',
      confirmText: '导入',
    );
    if (confirmed != true || !mounted) return;
    final skipped = await _mergeImported(result.shifts);
    if (!mounted) return;
    final added = result.shifts.length - skipped;
    _snack(skipped > 0
        ? '已导入 $added 条班次，合并重复 $skipped 条'
        : '已导入 $added 条班次');
  }

  Future<void> _openDocumentSheet() async {
    final source = await showAppOptionSheet<String>(
      context,
      title: '识别排班文档',
      options: const <AppSelectOption<String>>[
        AppSelectOption<String>(value: 'camera', label: '拍照识别'),
        AppSelectOption<String>(value: 'gallery', label: '从相册选择'),
      ],
    );
    if (source == null || !mounted) return;
    await _recognizeDocument(
      source == 'camera' ? ImageSource.camera : ImageSource.gallery,
    );
  }

  Future<void> _recognizeDocument(ImageSource source) async {
    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        imageQuality: 92,
        maxWidth: 2400,
      );
      if (picked == null || !mounted) return;
      _snack('正在识别排班文档…');
      final items = await NativeService.recognizeText(picked.path);
      if (!mounted) return;
      if (items.isEmpty) {
        _snack('没有识别到文字，请换一张更清晰的图片重试');
        return;
      }
      final result = parseScheduleOcr(items, year: _selectedDate.year);
      if (result.shifts.isEmpty) {
        _snack(result.warnings.isNotEmpty
            ? result.warnings.first
            : '没有解析出班次，请确认图片是排班表');
        return;
      }
      final confirmed = await showAppConfirmDialog(
        context,
        title: '确认导入排班文档',
        message: '识别到 ${result.dates.length} 个日期、${result.names.length} 人、'
            '${result.shifts.length} 条班次。\n${result.warnings.join(' ')}',
        cancelText: '取消',
        confirmText: '导入',
      );
      if (confirmed != true || !mounted) return;
      final dates = result.dates
          .map(DateTime.tryParse)
          .whereType<DateTime>()
          .toList()
        ..sort();
      final skipped = await _mergeImported(result.shifts);
      if (!mounted) return;
      if (dates.isNotEmpty) {
        setState(() {
          _selectedDate = dates.last;
          _mode = PeriodMode.custom;
          _customStart = dates.first;
          _customEnd = dates.last;
        });
      }
      final added = result.shifts.length - skipped;
      _snack(skipped > 0
          ? '已识别并记录 $added 条班次，合并重复 $skipped 条'
          : '已识别并记录 $added 条班次');
    } catch (e) {
      if (!mounted) return;
      _snack('文档识别失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final settlement = _settlement;
    final rows = sortRows(settlement.rows, _sortKey);
    final dayList = dayShifts(_shifts, _selectedDate, null);
    final dayPeople = dayPersonSummaries(_shifts, _selectedDate);
    final mine = myShifts(_shifts, _selectedDate, appState.myName);
    final colleagues = colleaguesOf(_shifts, _selectedDate, appState.myName);
    final secondary = AppTokens.secondary(context);
    final conflictIds = _conflictIds();

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusScope.of(context).unfocus(),
      child: ListView(
        clipBehavior: Clip.none,
        padding: EdgeInsets.fromLTRB(
          16,
          AppTokens.topContentPadding(context),
          16,
          AppTokens.bottomContentPadding(context),
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: <Widget>[
          const PageHeading(
            title: '排班·工时',
            subtitle: '排班、工时与薪资',
          ),
          _overviewCard(),
          _periodBar(),
          const SectionTitle(title: '录入班次'),
          AppCard(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                FieldRow(
                  label: '姓名',
                  controller: _nameController,
                  hint: '本人姓名',
                  numeric: false,
                  onChanged: (String value) => appState.setMyName(value),
                ),
                const SizedBox(height: 10),
                AppSecondaryButton(
                  text: dateKey(_selectedDate),
                  icon: Icons.calendar_today,
                  onPressed: _pickDate,
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: AppSecondaryButton(
                        text: '开始 ${_timeText(_start)}',
                        icon: Icons.schedule,
                        onPressed: () => _pickTime(true),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AppSecondaryButton(
                        text: '结束 ${_timeText(_end)}',
                        icon: Icons.schedule,
                        onPressed: () => _pickTime(false),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                FieldRow(
                  label: '记录工时',
                  controller: _hoursController,
                  hint: '留空按实际时长',
                  showDivider: false,
                ),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: AppPrimaryButton(
                        text: '添加班次',
                        icon: Icons.add,
                        onPressed: _addShift,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AppSecondaryButton(
                        text: '粘贴识别',
                        icon: Icons.content_paste,
                        onPressed: _openPasteDialog,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                AppSecondaryButton(
                  text: '文档识别 · 拍照或选图',
                  icon: Icons.document_scanner_outlined,
                  onPressed: _openDocumentSheet,
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: AppSecondaryButton(
                        text: '复制本周',
                        icon: Icons.copy_all_outlined,
                        onPressed: _copyWeekText,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AppSecondaryButton(
                        text: '导出表格',
                        icon: Icons.table_chart_outlined,
                        onPressed: _exportWeekText,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: AppSecondaryButton(
                        text: '班次模板',
                        icon: Icons.content_copy,
                        onPressed: _openTemplates,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AppSecondaryButton(
                        text: '换班记录',
                        icon: Icons.swap_horiz,
                        onPressed: _openSwaps,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SectionTitle(
            title: '当日视图',
            trailing: dateLabel(dateKey(_selectedDate)),
          ),
          AppCard(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Column(
              children: <Widget>[
                AppSegmented<int>(
                  values: const <int>[0, 1, 2],
                  labels: const <String>['班次', '每人', '我的'],
                  groupValue: _dayView,
                  onChanged: (int value) => setState(() => _dayView = value),
                ),
                const SizedBox(height: 10),
                if (_dayView == 0)
                  dayList.isEmpty
                      ? const EmptyView(
                          text: '当天暂无班次',
                          icon: Icons.event_note,
                        )
                      : Column(
                          children: <Widget>[
                            for (var i = 0; i < dayList.length; i++)
                              _shiftRow(
                                dayList[i],
                                showDivider: i != dayList.length - 1,
                                conflict: conflictIds.contains(dayList[i].id),
                              ),
                          ],
                        )
                else if (_dayView == 1)
                  dayPeople.isEmpty
                      ? const EmptyView(
                          text: '当天暂无人员班次',
                          icon: Icons.groups_outlined,
                        )
                      : Column(
                          children: <Widget>[
                            for (var i = 0; i < dayPeople.length; i++)
                              _personDayRow(
                                dayPeople[i],
                                showDivider: i != dayPeople.length - 1,
                              ),
                          ],
                        )
                else if (mine.isEmpty && colleagues.isEmpty)
                  const EmptyView(
                    text: '当天没有我的班次或重叠同事',
                    icon: Icons.people_outline,
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (mine.isNotEmpty) ...<Widget>[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '我的班次',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTokens.secondary(context),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        for (var i = 0; i < mine.length; i++)
                          InfoRow(
                            title: '${mine[i].range} · ${mine[i].duration}',
                            subtitle: mine[i].restMinutes == null
                                ? '未填写记录工时'
                                : '可休息 ${restText(mine[i].restMinutes!)}',
                            showDivider: i != mine.length - 1,
                          ),
                      ],
                      if (colleagues.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '重叠同事',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTokens.secondary(context),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        for (var i = 0; i < colleagues.length; i++)
                          InfoRow(
                            title: '${colleagues[i].name}  ${colleagues[i].range}',
                            trailing: colleagues[i].duration,
                            showDivider: i != colleagues.length - 1,
                          ),
                      ],
                    ],
                  ),
              ],
            ),
          ),
          const SectionTitle(title: '工时与薪资'),
          AppSegmented<String>(
            values: const <String>['salary', 'hours', 'name'],
            labels: const <String>['按薪资', '按工时', '按姓名'],
            groupValue: _sortKey,
            onChanged: (String value) => setState(() => _sortKey = value),
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              children: <Widget>[
                if (rows.isEmpty)
                  const EmptyView(text: '当前周期没有排班数据', icon: Icons.event_note)
                else
                  for (var i = 0; i < rows.length; i++)
                    _wageRow(rows[i], appState, showDivider: i != rows.length - 1),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.only(top: 14),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: AppTokens.hairline(context),
                        width: 0.5,
                      ),
                    ),
                  ),
                  child: Column(
                    children: <Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '合计工时',
                                  style: TextStyle(fontSize: 13, color: secondary),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  settlement.totals.hoursTextValue,
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.4,
                                    color: AppTokens.primaryText(context),
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: <Widget>[
                              Text(
                                '预估薪资',
                                style: TextStyle(fontSize: 13, color: secondary),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                settlement.totals.salaryText,
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.4,
                                  color: AppTokens.accentInk(context),
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      if (settlement.totals.missingWage > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${settlement.totals.missingWage} 人未设时薪，未计入薪资',
                              style: TextStyle(fontSize: 12, color: secondary),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _periodBar() {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Column(
        children: <Widget>[
          AppSegmented<PeriodMode>(
            values: PeriodMode.values,
            labels: const <String>['周期', '自然月', '自定义'],
            groupValue: _mode,
            onChanged: (PeriodMode value) => setState(() {
              _mode = value;
              if (value == PeriodMode.custom) _clampSelectedToCustomRange();
            }),
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              _PeriodArrow(
                icon: Icons.chevron_left,
                label: '上一周期',
                onTap: () => _movePeriod(-1),
              ),
              Expanded(
                child: _mode == PeriodMode.custom
                    ? Column(
                        children: <Widget>[
                          Text(
                            '自定义日期',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppTokens.primaryText(context),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Flexible(
                                child: _customDateChip(
                                  '开始',
                                  _customStart,
                                  () => _pickCustomDate(true),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                child: Text(
                                  '至',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppTokens.secondary(context),
                                  ),
                                ),
                              ),
                              Flexible(
                                child: _customDateChip(
                                  '结束',
                                  _customEnd,
                                  () => _pickCustomDate(false),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '按天查看 · 点击某天看每人工时与休息',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppTokens.secondary(context),
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: <Widget>[
                              _quickChip('今天', _selectToday, accent: true),
                              const SizedBox(width: 6),
                              _quickChip('上一周', () => _selectWeekOffset(-1)),
                              const SizedBox(width: 6),
                              _quickChip('本周', () => _selectWeekOffset(0)),
                              const SizedBox(width: 6),
                              _quickChip('下一周', () => _selectWeekOffset(1)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          _dayStrip(),
                        ],
                      )
                    : Column(
                        children: <Widget>[
                          Text(
                            _periodLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
                              color: AppTokens.primaryText(context),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _periodRangeText,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTokens.secondary(context),
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
              _PeriodArrow(
                icon: Icons.chevron_right,
                label: '下一周期',
                onTap: () => _movePeriod(1),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quickChip(String label, VoidCallback onTap, {bool accent = false}) {
    return Expanded(
      child: Pressable(
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Center(
            child: Container(
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent
                    ? AppTokens.accentSoft(context)
                    : AppTokens.softFill(context),
                borderRadius: BorderRadius.circular(AppTokens.radiusPill),
              ),
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: accent
                      ? AppTokens.accentInk(context)
                      : AppTokens.primaryText(context),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _dayStrip() {
    final days = _customDays();
    if (days.isEmpty) return const SizedBox.shrink();
    final counts = <String, int>{};
    for (final s in _shifts) {
      final key = dateKey(s.date);
      counts[key] = (counts[key] ?? 0) + 1;
    }
    return _DayStrip(
      days: days,
      selectedKey: dateKey(_selectedDate),
      counts: counts,
      onSelect: (DateTime day) => setState(() => _selectedDate = day),
    );
  }

  Widget _personDayRow(DayPersonSummary p, {required bool showDivider}) {
    final restLabel = p.restMinutes == null
        ? '休息 未填记录工时'
        : '休息 ${restText(p.restMinutes!)}';
    return InfoRow(
      title: p.name,
      subtitle:
          '${p.ranges.join('、')} · 实际 ${recordedTextValue(p.actualMinutes)}',
      showDivider: showDivider,
      trailingWidget: Padding(
        padding: const EdgeInsets.only(left: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              '工时 ${recordedTextValue(p.effectiveMinutes)}',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.1,
                color: AppTokens.primaryText(context),
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              restLabel,
              style: TextStyle(
                fontSize: 12,
                color: AppTokens.secondary(context),
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _customDateChip(String label, DateTime date, VoidCallback onTap) {
    return Semantics(
      button: true,
      label: '$label ${dateKey(date)}',
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: AppTokens.softFill(context),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.2,
                  color: AppTokens.secondary(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                dateKey(date),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: AppTokens.primaryText(context),
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _shiftRow(
    ShiftRecord shift, {
    required bool showDivider,
    bool conflict = false,
  }) {
    final actual = shiftMinutes(shift.startMinutes, shift.endMinutes);
    final overnight = shift.endMinutes <= shift.startMinutes;
    final effectiveHours = shift.hours;
    final overtime = effectiveHours > 12;
    final role = shift.role.trim().toUpperCase();
    final flags = <String>[
      if (overnight) '跨夜',
      if (overtime) '超时',
      if (shift.breakMinutes > 0) '休息${shift.breakMinutes}分',
    ];
    return Container(
      constraints: const BoxConstraints(minHeight: 58),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: conflict ? AppTokens.danger.withOpacity(0.08) : null,
        border: Border(
          bottom: showDivider
              ? BorderSide(color: AppTokens.hairline(context), width: 0.5)
              : BorderSide.none,
          left: conflict
              ? BorderSide(color: AppTokens.danger, width: 3)
              : BorderSide.none,
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    if (role.isNotEmpty) ...<Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: _roleColor(context, role).withOpacity(0.16),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          role,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: _roleColor(context, role),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        '${shift.name}  ${rangeText(shift.startMinutes, shift.endMinutes)}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: conflict
                              ? AppTokens.dangerInk(context)
                              : AppTokens.primaryText(context),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '实际 ${durationText(actual)}'
                  '${shift.recordedHours > 0 ? ' · 记录 ${shift.recordedHours}h' : ' · 按实际补'}'
                  '${flags.isNotEmpty ? ' · ${flags.join(' / ')}' : ''}',
                  style: TextStyle(
                    fontSize: 13,
                    color: conflict ? AppTokens.dangerInk(context) : AppTokens.secondary(context),
                  ),
                ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: '修改 ${shift.name} 的班次',
            child: Pressable(
              onTap: () => _editShift(shift),
              child: SizedBox(
                width: 44,
                height: 44,
                child: Icon(
                  Icons.edit_outlined,
                  size: 19,
                  color: AppTokens.secondary(context),
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: '删除 ${shift.name} 的班次',
            child: Pressable(
              onTap: () => _deleteShift(shift),
              child: SizedBox(
                width: 44,
                height: 44,
                child: Icon(
                  Icons.delete_outline,
                  size: 20,
                  color: AppTokens.secondary(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _wageRow(WageRow row, AppState appState, {required bool showDivider}) {
    return Container(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      decoration: BoxDecoration(
        border: showDivider
            ? Border(
                bottom: BorderSide(
                  color: AppTokens.hairline(context),
                  width: 0.5,
                ),
              )
            : null,
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        row.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: AppTokens.primaryText(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Semantics(
                      button: true,
                      label: '修改 ${row.name} 的姓名',
                      child: Pressable(
                        onTap: () => _renamePerson(row.name),
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Icon(
                            Icons.edit_outlined,
                            size: 17,
                            color: AppTokens.secondary(context),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '${row.hoursTextValue} · ${row.salaryText}',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTokens.secondary(context),
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
          FieldRow(
            label: '时薪 ¥/小时',
            controller: _wageController(row.name, row.hourly),
            hint: '未设置',
            showDivider: false,
            onChanged: (String value) {
              final parsed = parseWage(value);
              if (parsed == null) return;
              unawaited(appState.setHourlyWage(row.name, parsed));
            },
          ),
        ],
      ),
    );
  }

  TextEditingController _wageController(String name, double hourly) {
    final controller = _wageControllers.putIfAbsent(
      name,
      () => TextEditingController(text: hourly > 0 ? hourly.toStringAsFixed(2) : ''),
    );
    return controller;
  }
}

/// 自定义日期范围下方的按天条：横向排列每一天，可单独点击切换查看。
class _DayStrip extends StatefulWidget {
  final List<DateTime> days;
  final String selectedKey;
  final Map<String, int> counts;
  final ValueChanged<DateTime> onSelect;

  const _DayStrip({
    required this.days,
    required this.selectedKey,
    required this.counts,
    required this.onSelect,
  });

  @override
  State<_DayStrip> createState() => _DayStripState();
}

class _DayStripState extends State<_DayStrip> {
  static const double _itemWidth = 56;
  static const double _gap = 8;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scheduleScroll(animate: false);
  }

  @override
  void didUpdateWidget(covariant _DayStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedKey != widget.selectedKey ||
        oldWidget.days.length != widget.days.length ||
        (oldWidget.days.isNotEmpty &&
            widget.days.isNotEmpty &&
            dateKey(oldWidget.days.first) != dateKey(widget.days.first))) {
      _scheduleScroll(animate: true);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scheduleScroll({required bool animate}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final index = widget.days
          .indexWhere((DateTime d) => dateKey(d) == widget.selectedKey);
      if (index < 0) return;
      final viewport = _scroll.position.viewportDimension;
      final start = index * (_itemWidth + _gap);
      final end = start + _itemWidth;
      var target = _scroll.offset;
      if (start < _scroll.offset + 8) {
        target = start - 8;
      } else if (end > _scroll.offset + viewport - 8) {
        target = end - viewport + 8;
      }
      final max = _scroll.position.maxScrollExtent;
      target = target.clamp(0.0, max < 0 ? 0.0 : max);
      if ((target - _scroll.offset).abs() < 0.5) return;
      if (animate) {
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      } else {
        _scroll.jumpTo(target);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64,
      child: ListView.separated(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 2),
        itemCount: widget.days.length,
        separatorBuilder: (BuildContext context, int index) =>
            const SizedBox(width: _gap),
        itemBuilder: (BuildContext context, int index) {
          final day = widget.days[index];
          final key = dateKey(day);
          final selected = key == widget.selectedKey;
          final count = widget.counts[key] ?? 0;
          final weekday = weekLabels[day.weekday % 7];
          final fg = selected ? Colors.white : AppTokens.primaryText(context);
          final sub = selected ? Colors.white70 : AppTokens.secondary(context);
          final dotColor = count > 0
              ? (selected ? Colors.white : AppTokens.accent(context))
              : Colors.transparent;
          return Semantics(
            button: true,
            selected: selected,
            label: '${dateLabel(key)}${count > 0 ? '，$count 个班次' : '，无班次'}',
            child: Pressable(
              onTap: () => widget.onSelect(day),
              child: Container(
                width: _itemWidth,
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: selected
                      ? AppTokens.accent(context)
                      : AppTokens.softFill(context),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      weekday,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.1,
                        color: sub,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${day.month}/${day.day}',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.15,
                        fontWeight: FontWeight.w600,
                        color: fg,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 3),
                    Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: dotColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PeriodArrow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _PeriodArrow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Pressable(
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(
            icon,
            size: 24,
            color: AppTokens.primaryText(context),
          ),
        ),
      ),
    );
  }
}


String _trimHoursValue(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  if ((value * 10) == (value * 10).roundToDouble()) {
    return value.toStringAsFixed(1);
  }
  return value.toStringAsFixed(2);
}

/// 底部弹层统一外壳：取消 / 标题 / 保存 + 键盘避让 + 底部安全区。
class _SheetFrame extends StatelessWidget {
  final String title;
  final VoidCallback onCancel;
  final VoidCallback onSave;
  final Widget child;

  const _SheetFrame({
    required this.title,
    required this.onCancel,
    required this.onSave,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;
    final keyboard = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const SizedBox(height: 8),
              Container(
                width: 36,
                height: 5,
                decoration: BoxDecoration(
                  color: AppTokens.hairline(context),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              SizedBox(
                height: 52,
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Pressable(
                          onTap: onCancel,
                          child: Container(
                            height: 52,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            alignment: Alignment.center,
                            child: Text(
                              '取消',
                              style: TextStyle(
                                fontSize: 16,
                                color: AppTokens.secondary(context),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: AppTokens.primaryText(context),
                      ),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Pressable(
                          onTap: onSave,
                          child: Container(
                            height: 52,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            alignment: Alignment.center,
                            child: Text(
                              '保存',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: AppTokens.accent(context),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// 修改单个姓名（工时与薪资页用）。
class _NameEditSheet extends StatefulWidget {
  final String title;
  final String initialName;

  const _NameEditSheet({required this.title, required this.initialName});

  @override
  State<_NameEditSheet> createState() => _NameEditSheetState();
}

class _NameEditSheetState extends State<_NameEditSheet> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) {
      setState(() => _error = '姓名不能为空');
      return;
    }
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return _SheetFrame(
      title: widget.title,
      onCancel: () => Navigator.of(context).pop(),
      onSave: _submit,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            FieldRow(
              label: '姓名',
              controller: _controller,
              hint: '输入正确的姓名',
              numeric: false,
              showDivider: false,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _submit(),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _error!,
                  style: TextStyle(fontSize: 13, color: AppTokens.dangerInk(context)),
                ),
              ),
            const SizedBox(height: 14),
            AppPrimaryButton(
              text: '保存姓名',
              icon: Icons.check,
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}

/// 修改一条班次：姓名、日期、开始/结束时间与记录工时。
/// 自己持有输入控制器，弹层完全销毁后才释放，避免退出动画期间提前 dispose 导致后续编辑无响应。
class _ShiftEditSheet extends StatefulWidget {
  final ShiftRecord shift;
  final Future<DateTime?> Function(BuildContext, DateTime, String) pickDate;
  final Future<TimeOfDay?> Function(BuildContext, TimeOfDay, String) pickTime;

  const _ShiftEditSheet({
    required this.shift,
    required this.pickDate,
    required this.pickTime,
  });

  @override
  State<_ShiftEditSheet> createState() => _ShiftEditSheetState();
}

class _ShiftEditSheetState extends State<_ShiftEditSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _hoursController;
  late DateTime _date;
  late TimeOfDay _start;
  late TimeOfDay _end;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    final shift = widget.shift;
    _nameController = TextEditingController(text: shift.name);
    _hoursController = TextEditingController(
      text: shift.recordedHours > 0 ? _trimHoursValue(shift.recordedHours) : '',
    );
    _date = DateTime(shift.date.year, shift.date.month, shift.date.day);
    _start = TimeOfDay(
      hour: (shift.startMinutes ~/ 60) % 24,
      minute: shift.startMinutes % 60,
    );
    _end = TimeOfDay(
      hour: (shift.endMinutes ~/ 60) % 24,
      minute: shift.endMinutes % 60,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _hoursController.dispose();
    super.dispose();
  }

  String _two(int n) => n < 10 ? '0$n' : '$n';

  String _timeText(TimeOfDay t) => '${_two(t.hour)}:${_two(t.minute)}';

  Future<void> _chooseDate() async {
    final picked = await widget.pickDate(context, _date, '修改日期');
    if (picked == null || !mounted) return;
    setState(() => _date = DateTime(picked.year, picked.month, picked.day));
  }

  Future<void> _chooseStart() async {
    final picked = await widget.pickTime(context, _start, '开始时间');
    if (picked == null || !mounted) return;
    setState(() => _start = picked);
  }

  Future<void> _chooseEnd() async {
    final picked = await widget.pickTime(context, _end, '结束时间');
    if (picked == null || !mounted) return;
    setState(() => _end = picked);
  }

  void _submit() {
    final newName = _nameController.text.trim();
    if (newName.isEmpty) {
      setState(() => _nameError = '姓名不能为空');
      return;
    }
    FocusScope.of(context).unfocus();
    final parsed = double.tryParse(_hoursController.text.trim()) ?? 0;
    Navigator.of(context).pop(
      widget.shift.copyWith(
        name: newName,
        date: _date,
        startMinutes: _start.hour * 60 + _start.minute,
        endMinutes: _end.hour * 60 + _end.minute,
        recordedHours: parsed < 0 ? 0 : parsed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _SheetFrame(
      title: '修改班次',
      onCancel: () => Navigator.of(context).pop(),
      onSave: _submit,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            FieldRow(
              label: '姓名',
              controller: _nameController,
              hint: '填写姓名',
              numeric: false,
              onChanged: (_) {
                if (_nameError != null) setState(() => _nameError = null);
              },
            ),
            if (_nameError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _nameError!,
                  style: TextStyle(fontSize: 13, color: AppTokens.dangerInk(context)),
                ),
              ),
            const SizedBox(height: 10),
            AppSecondaryButton(
              text: '日期 ${dateKey(_date)}',
              icon: Icons.calendar_today,
              onPressed: _chooseDate,
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: AppSecondaryButton(
                    text: '开始 ${_timeText(_start)}',
                    icon: Icons.schedule,
                    onPressed: _chooseStart,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AppSecondaryButton(
                    text: '结束 ${_timeText(_end)}',
                    icon: Icons.schedule,
                    onPressed: _chooseEnd,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            FieldRow(
              label: '记录工时',
              controller: _hoursController,
              hint: '留空按实际时长',
              showDivider: false,
            ),
            const SizedBox(height: 14),
            AppPrimaryButton(
              text: '保存修改',
              icon: Icons.check,
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}

/// 班次模板管理（#5）：保存常用班次，一键套用到多个日期。
class _TemplatesSheet extends StatefulWidget {
  final VoidCallback onSaved;
  const _TemplatesSheet({required this.onSaved});

  @override
  State<_TemplatesSheet> createState() => _TemplatesSheetState();
}

class _TemplatesSheetState extends State<_TemplatesSheet> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _date = TextEditingController(
    text: dateKey(DateTime.now()),
  );
  TimeOfDay _start = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _end = const TimeOfDay(hour: 18, minute: 0);
  final TextEditingController _applyName = TextEditingController();
  List<Map<String, dynamic>> _templates = <Map<String, dynamic>>[];
  String _two(int n) => n < 10 ? '0$n' : '$n';
  String _hm(TimeOfDay t) => '${_two(t.hour)}:${_two(t.minute)}';

  @override
  void initState() {
    super.initState();
    _templates = ShiftActions().listTemplates();
  }

  @override
  void dispose() {
    _name.dispose();
    _date.dispose();
    _applyName.dispose();
    super.dispose();
  }

  Future<void> _pick(bool isStart) async {
    final picked = await showCupertinoModalPopup<TimeOfDay>(
      context: context,
      builder: (BuildContext ctx) => Container(
        height: 260,
        color: Theme.of(ctx).colorScheme.surface,
        child: CupertinoTheme(
          data: CupertinoThemeData(
            brightness: AppTokens.isDark(ctx) ? Brightness.dark : Brightness.light,
          ),
          child: CupertinoDatePicker(
            mode: CupertinoDatePickerMode.time,
            use24hFormat: true,
            initialDateTime: DateTime(
              2000,
              1,
              1,
              (isStart ? _start : _end).hour,
              (isStart ? _start : _end).minute,
            ),
            onDateTimeChanged: (value) => setState(() {
              final t = TimeOfDay(hour: value.hour, minute: value.minute);
              if (isStart) {
                _start = t;
              } else {
                _end = t;
              }
            }),
          ),
        ),
      ),
    );
    if (picked != null) setState(() => isStart ? _start = picked : _end = picked);
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return;
    await ShiftActions().saveTemplate(<String, dynamic>{
      'name': _name.text.trim(),
      'startMinutes': _start.hour * 60 + _start.minute,
      'endMinutes': _end.hour * 60 + _end.minute,
    });
    if (!mounted) return;
    setState(() {
      _templates = ShiftActions().listTemplates();
      _name.clear();
    });
    widget.onSaved();
  }

  Future<void> _apply(Map<String, dynamic> tpl) async {
    if (_applyName.text.trim().isEmpty) return;
    final result = await ShiftActions().applyTemplate(<String, dynamic>{
      'id': tpl['id'],
      'name': _applyName.text.trim(),
      'date': _date.text.trim(),
    });
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(result['message']?.toString() ?? '')),
    );
  }

  Future<void> _delete(String id) async {
    await ShiftActions().deleteTemplate(<String, dynamic>{'id': id});
    if (!mounted) return;
    setState(() => _templates = ShiftActions().listTemplates());
  }

  @override
  Widget build(BuildContext context) {
    return _SheetFrame(
      title: '班次模板',
      onCancel: () => Navigator.of(context).pop(),
      onSave: _save,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '保存常用班次，之后输入姓名与日期即可一键套用',
              style: TextStyle(fontSize: 13, color: AppTokens.secondary(context)),
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: AppSecondaryButton(
                    text: '开始 ${_hm(_start)}',
                    icon: Icons.schedule,
                    onPressed: () => _pick(true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AppSecondaryButton(
                    text: '结束 ${_hm(_end)}',
                    icon: Icons.schedule,
                    onPressed: () => _pick(false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FieldRow(
              label: '模板名',
              controller: _name,
              hint: '如 早班 / 晚班',
              numeric: false,
              showDivider: true,
            ),
            FieldRow(
              label: '套用日期',
              controller: _date,
              hint: 'YYYY-MM-DD',
              numeric: false,
              showDivider: true,
            ),
            FieldRow(
              label: '套用姓名',
              controller: _applyName,
              hint: '点下方模板套用',
              numeric: false,
              showDivider: false,
            ),
            if (_templates.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                '已存模板（点右侧套用）',
                style: TextStyle(fontSize: 12, color: AppTokens.secondary(context)),
              ),
              const SizedBox(height: 4),
              ..._templates.map((tpl) => Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '${tpl['name']}  ${formatTime((tpl['startMinutes'] as num?)?.toInt() ?? 0)}-${formatTime((tpl['endMinutes'] as num?)?.toInt() ?? 0)}',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppTokens.primaryText(context),
                          ),
                        ),
                      ),
                      Pressable(
                        onTap: () => _apply(tpl),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          child: Text(
                            '套用',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppTokens.accentInk(context),
                            ),
                          ),
                        ),
                      ),
                      Pressable(
                        onTap: () => _delete(tpl['id']?.toString() ?? ''),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          child: Icon(Icons.delete_outline,
                              size: 18, color: AppTokens.dangerInk(context)),
                        ),
                      ),
                    ],
                  )),
            ],
          ],
        ),
      ),
    );
  }
}

/// 换班记录（#12）：登记谁与谁换班、原班次/新班次、原因与状态。
class _SwapsSheet extends StatefulWidget {
  const _SwapsSheet();

  @override
  State<_SwapsSheet> createState() => _SwapsSheetState();
}

class _SwapsSheetState extends State<_SwapsSheet> {
  final TextEditingController _from = TextEditingController();
  final TextEditingController _to = TextEditingController();
  final TextEditingController _date = TextEditingController(
    text: dateKey(DateTime.now()),
  );
  final TextEditingController _reason = TextEditingController();
  List<Map<String, dynamic>> _swaps = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    _swaps = ShiftActions().listSwaps();
  }

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    _date.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_from.text.trim().isEmpty || _to.text.trim().isEmpty) return;
    await ShiftActions().addSwap(<String, dynamic>{
      'fromName': _from.text.trim(),
      'toName': _to.text.trim(),
      'date': _date.text.trim(),
      'reason': _reason.text.trim(),
      'status': 'pending',
    });
    if (!mounted) return;
    setState(() {
      _swaps = ShiftActions().listSwaps();
      _from.clear();
      _to.clear();
      _reason.clear();
    });
  }

  Future<void> _confirm(Map<String, dynamic> item) async {
    final next = item['status'] == 'confirmed' ? 'pending' : 'confirmed';
    await ShiftActions().updateSwap(<String, dynamic>{
      'id': item['id'],
      'status': next,
    });
    if (!mounted) return;
    setState(() => _swaps = ShiftActions().listSwaps());
  }

  Future<void> _delete(String id) async {
    await ShiftActions().deleteSwap(<String, dynamic>{'id': id});
    if (!mounted) return;
    setState(() => _swaps = ShiftActions().listSwaps());
  }

  @override
  Widget build(BuildContext context) {
    return _SheetFrame(
      title: '换班记录',
      onCancel: () => Navigator.of(context).pop(),
      onSave: _save,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            FieldRow(
              label: '原班次人',
              controller: _from,
              hint: '谁',
              numeric: false,
              showDivider: true,
            ),
            FieldRow(
              label: '接手人',
              controller: _to,
              hint: '换给谁',
              numeric: false,
              showDivider: true,
            ),
            FieldRow(
              label: '日期',
              controller: _date,
              hint: 'YYYY-MM-DD',
              numeric: false,
              showDivider: true,
            ),
            FieldRow(
              label: '原因',
              controller: _reason,
              hint: '选填',
              numeric: false,
              showDivider: false,
            ),
            if (_swaps.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                '历史记录',
                style: TextStyle(fontSize: 12, color: AppTokens.secondary(context)),
              ),
              const SizedBox(height: 4),
              ..._swaps.map((item) {
                final confirmed = item['status'] == 'confirmed';
                return Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${item['fromName']} → ${item['toName']}  ${item['date']}',
                            style: TextStyle(
                              fontSize: 14,
                              color: AppTokens.primaryText(context),
                            ),
                          ),
                          if (item['reason']?.toString().isNotEmpty ?? false)
                            Text(
                              item['reason'].toString(),
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTokens.secondary(context),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Pressable(
                      onTap: () => _confirm(item),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Text(
                          confirmed ? '已确认' : '待确认',
                          style: TextStyle(
                            fontSize: 13,
                            color: confirmed
                                ? AppTokens.statusGreen(context)
                                : AppTokens.accentInk(context),
                          ),
                        ),
                      ),
                    ),
                    Pressable(
                      onTap: () => _delete(item['id']?.toString() ?? ''),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        child: Icon(Icons.delete_outline,
                            size: 18, color: AppTokens.dangerInk(context)),
                      ),
                    ),
                  ],
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}
