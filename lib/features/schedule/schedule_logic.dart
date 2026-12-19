import '../../models/models.dart';

String _pad2(int n) => n < 10 ? '0$n' : '$n';

int? toMinutes(String text) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text.trim());
  if (match == null) return null;
  final h = int.tryParse(match.group(1) ?? '') ?? -1;
  final m = int.tryParse(match.group(2) ?? '') ?? -1;
  if (h > 24 || m > 59 || h < 0 || m < 0) return null;
  return h * 60 + m;
}

String formatTime(int minutes) {
  var m = minutes % 1440;
  if (m < 0) m += 1440;
  return '${_pad2(m ~/ 60)}:${_pad2(m % 60)}';
}

String durationText(int minutes) {
  if (minutes <= 0) return '';
  final h = (minutes / 60 * 10).round() / 10;
  return '${h.toStringAsFixed(h == h.roundToDouble() ? 0 : 1)}H';
}

int shiftMinutes(int start, int end) {
  var e = end;
  if (e <= start) e += 1440;
  final total = e - start;
  return total < 0 ? 0 : total;
}

String rangeText(int start, int end) =>
    '${formatTime(start)} - ${formatTime(end)}';

int? restMinutes(int actual, int recorded) {
  if (actual <= 0) return null;
  final bonus = (actual / 240).floor() * 10;
  return actual - recorded + bonus;
}

String restText(int minutes) {
  final sign = minutes < 0 ? '-' : '';
  final total = minutes.abs();
  final h = total ~/ 60;
  final m = total % 60;
  if (h > 0 && m > 0) return '$sign$h小时$m分';
  if (h > 0) return '$sign$h小时';
  return '$sign$m分钟';
}

class _Interval {
  final int start;
  final int end;
  const _Interval(this.start, this.end);
}

List<_Interval> _merge(List<_Interval> list) {
  final sorted = List<_Interval>.from(list)
    ..sort((a, b) => a.start.compareTo(b.start));
  final out = <_Interval>[];
  for (final item in sorted) {
    if (out.isNotEmpty && item.start <= out.last.end) {
      final last = out.removeLast();
      out.add(_Interval(last.start, item.end > last.end ? item.end : last.end));
    } else {
      out.add(item);
    }
  }
  return out;
}

List<_Interval> _intersect(List<_Interval> a, List<_Interval> b) {
  final out = <_Interval>[];
  for (final x in a) {
    for (final y in b) {
      final s = x.start > y.start ? x.start : y.start;
      final e = x.end < y.end ? x.end : y.end;
      if (e > s) out.add(_Interval(s, e));
    }
  }
  return out;
}

List<ShiftRecord> dayShifts(
  List<ShiftRecord> shifts,
  DateTime date,
  String? name,
) {
  final key = dateKey(date);
  return shifts.where((s) {
    if (dateKey(s.date) != key) return false;
    return name == null || name.isEmpty || s.name == name;
  }).toList();
}

String dateKey(DateTime date) =>
    '${date.year}-${_pad2(date.month)}-${_pad2(date.day)}';

int _shiftIdSeq = 0;

/// 生成全局唯一的班次 ID（导入/迁移时使用，避免重复导入生成相同 ID）。
String newShiftId([String prefix = 'shift']) {
  _shiftIdSeq += 1;
  return '${prefix}_${DateTime.now().microsecondsSinceEpoch}_$_shiftIdSeq';
}

/// 同一人、同一天、同一时间段视为同一条班次。
String shiftSlotKey(ShiftRecord s) =>
    '${s.name.trim()}|${dateKey(s.date)}|${s.startMinutes}|${s.endMinutes}';

/// 整理班次列表：
/// 1. 修复重复或为空的 ID（历史上重复导入同一份文档会生成相同 ID，
///    导致改一条影响多条、删一条把同名同时间的另一条一起删掉）；
/// 2. 合并同一人、同一天、同一时间段的重复班次，记录工时取较大的非零值。
List<ShiftRecord> normalizeShifts(
  List<ShiftRecord> shifts, {
  String prefix = 'shift',
}) {
  final usedIds = <String>{};
  final slotIndex = <String, int>{};
  final out = <ShiftRecord>[];
  for (final s in shifts) {
    if (s.name.trim().isEmpty) continue;
    var rec = s;
    if (rec.id.isEmpty || !usedIds.add(rec.id)) {
      final fresh = newShiftId(prefix);
      usedIds.add(fresh);
      rec = ShiftRecord(
        id: fresh,
        name: rec.name,
        date: rec.date,
        startMinutes: rec.startMinutes,
        endMinutes: rec.endMinutes,
        breakMinutes: rec.breakMinutes,
        recordedHours: rec.recordedHours,
        role: rec.role,
        staffId: rec.staffId,
      );
    }
    final key = shiftSlotKey(rec);
    final existingIndex = slotIndex[key];
    if (existingIndex != null) {
      final kept = out[existingIndex];
      if (rec.recordedHours > kept.recordedHours) {
        out[existingIndex] = kept.copyWith(recordedHours: rec.recordedHours);
      }
      continue;
    }
    slotIndex[key] = out.length;
    out.add(rec);
  }
  return out;
}

class MyShiftView {
  final String id;
  final String range;
  final String duration;
  final int actualMinutes;
  final int? recordedMinutes;
  final int? restMinutes;

  const MyShiftView({
    required this.id,
    required this.range,
    required this.duration,
    required this.actualMinutes,
    required this.recordedMinutes,
    required this.restMinutes,
  });
}

List<MyShiftView> myShifts(
  List<ShiftRecord> shifts,
  DateTime date,
  String me,
) {
  return dayShifts(shifts, date, me).map((s) {
    final actual = shiftMinutes(s.startMinutes, s.endMinutes);
    final recorded = s.recordedHours > 0 ? (s.recordedHours * 60).round() : null;
    return MyShiftView(
      id: s.id,
      range: rangeText(s.startMinutes, s.endMinutes),
      duration: durationText(actual),
      actualMinutes: actual,
      recordedMinutes: recorded,
      restMinutes: recorded == null ? null : restMinutes(actual, recorded),
    );
  }).toList();
}

/// 某一天里每位员工的工时与休息汇总（用于按天查看每人工时）。
class DayPersonSummary {
  final String name;
  final int shiftCount;
  final int actualMinutes;
  final int effectiveMinutes;
  final int? restMinutes;
  final List<String> ranges;

  const DayPersonSummary({
    required this.name,
    required this.shiftCount,
    required this.actualMinutes,
    required this.effectiveMinutes,
    required this.restMinutes,
    required this.ranges,
  });
}

/// 汇总指定日期每个人的班次数、实际工时、计入工时与休息时间。
/// 计入工时：填写了记录工时的班次按记录工时，未填写的按实际时长（与薪资统计一致）。
/// 休息时间：仅对填写了记录工时的班次按 restMinutes 规则累加，全部未填时为 null。
List<DayPersonSummary> dayPersonSummaries(
  List<ShiftRecord> shifts,
  DateTime date,
) {
  final day = dayShifts(shifts, date, null);
  final order = <String>[];
  final grouped = <String, List<ShiftRecord>>{};
  for (final s in day) {
    final name = s.name.trim();
    if (name.isEmpty) continue;
    grouped
        .putIfAbsent(name, () {
          order.add(name);
          return <ShiftRecord>[];
        })
        .add(s);
  }
  final out = <DayPersonSummary>[];
  for (final name in order) {
    final list = grouped[name]!;
    var actual = 0;
    var effective = 0;
    int? restSum;
    final ranges = <String>[];
    for (final s in list) {
      final a = shiftMinutes(s.startMinutes, s.endMinutes);
      actual += a;
      ranges.add(rangeText(s.startMinutes, s.endMinutes));
      if (s.recordedHours > 0) {
        final rec = (s.recordedHours * 60).round();
        effective += rec;
        restSum = (restSum ?? 0) + (restMinutes(a, rec) ?? 0);
      } else {
        effective += a;
      }
    }
    out.add(
      DayPersonSummary(
        name: name,
        shiftCount: list.length,
        actualMinutes: actual,
        effectiveMinutes: effective,
        restMinutes: restSum,
        ranges: ranges,
      ),
    );
  }
  out.sort((a, b) => b.effectiveMinutes.compareTo(a.effectiveMinutes));
  return out;
}

class ColleagueView {
  final String name;
  final String range;
  final int minutes;
  final String duration;

  const ColleagueView({
    required this.name,
    required this.range,
    required this.minutes,
    required this.duration,
  });
}

List<ColleagueView> colleaguesOf(
  List<ShiftRecord> shifts,
  DateTime date,
  String me,
) {
  if (me.isEmpty) return const <ColleagueView>[];
  final day = dayShifts(shifts, date, null);
  final mine = _merge(
    day
        .where((s) => s.name == me)
        .map((s) => _Interval(s.startMinutes, s.endMinutes > s.startMinutes
            ? s.endMinutes
            : s.endMinutes + 1440))
        .toList(),
  );
  if (mine.isEmpty) return const <ColleagueView>[];

  final names = <String>[];
  for (final s in day) {
    if (s.name.isNotEmpty && s.name != me && !names.contains(s.name)) {
      names.add(s.name);
    }
  }

  final result = <ColleagueView>[];
  for (final name in names) {
    final theirs = _merge(
      day
          .where((s) => s.name == name)
          .map((s) => _Interval(s.startMinutes, s.endMinutes > s.startMinutes
              ? s.endMinutes
              : s.endMinutes + 1440))
          .toList(),
    );
    final overlaps = _intersect(mine, theirs);
    if (overlaps.isEmpty) continue;
    var total = 0;
    for (final iv in overlaps) {
      total += iv.end - iv.start;
    }
    result.add(
      ColleagueView(
        name: name,
        range: rangeText(overlaps.first.start, overlaps.last.end % 1440),
        minutes: total,
        duration: durationText(total),
      ),
    );
  }
  result.sort((a, b) => b.minutes.compareTo(a.minutes));
  return result;
}

List<String> uniqueNames(List<ShiftRecord> shifts) {
  final out = <String>[];
  for (final s in shifts) {
    if (s.name.isNotEmpty && !out.contains(s.name)) out.add(s.name);
  }
  return out;
}

List<String> uniqueDates(List<ShiftRecord> shifts) {
  final out = <String>[];
  for (final s in shifts) {
    final key = dateKey(s.date);
    if (key.isNotEmpty && !out.contains(key)) out.add(key);
  }
  out.sort();
  return out;
}

List<String> uniqueMonths(List<ShiftRecord> shifts) {
  final out = <String>[];
  for (final s in shifts) {
    final key = dateKey(s.date).substring(0, 7);
    if (!out.contains(key)) out.add(key);
  }
  out.sort();
  return List<String>.from(out.reversed);
}

String periodKey(DateTime date) {
  var year = date.year;
  var month = date.month;
  if (date.day >= 16) {
    month += 1;
    if (month > 12) {
      month = 1;
      year += 1;
    }
  }
  return '$year-${_pad2(month)}';
}

String shiftPeriod(String key, int delta) {
  final parts = key.split('-');
  if (parts.length != 2) return '';
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  if (year == null || month == null) return '';
  var total = year * 12 + (month - 1) + delta;
  final y = total ~/ 12;
  final m = total % 12 + 1;
  return '$y-${_pad2(m)}';
}

class PeriodRange {
  final String key;
  final String start;
  final String end;
  final String label;
  final String shortLabel;
  final String rangeText;
  final String pickerLabel;

  const PeriodRange({
    required this.key,
    required this.start,
    required this.end,
    required this.label,
    required this.shortLabel,
    required this.rangeText,
    required this.pickerLabel,
  });
}

PeriodRange? periodRange(String key) {
  final parts = key.split('-');
  if (parts.length != 2) return null;
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  if (year == null || month == null || month < 1 || month > 12) return null;
  var sy = year;
  var sm = month - 1;
  if (sm < 1) {
    sm = 12;
    sy -= 1;
  }
  return PeriodRange(
    key: key,
    start: '$sy-${_pad2(sm)}-16',
    end: '$year-${_pad2(month)}-15',
    label: '${year}年$month月周期',
    shortLabel: '${year}年$month月',
    rangeText: '${sy}年${sm}月16日 - ${sy != year ? '$year年' : ''}$month月15日',
    pickerLabel: '${year}年$month月（$sm/16 - $month/15）',
  );
}

String currentPeriod() => periodKey(DateTime.now());

List<String> uniquePeriods(List<ShiftRecord> shifts) {
  final out = <String>[];
  for (final s in shifts) {
    final key = periodKey(s.date);
    if (key.isNotEmpty && !out.contains(key)) out.add(key);
  }
  out.sort();
  return List<String>.from(out.reversed);
}

class ShiftStats {
  final String name;
  final int count;
  final int recordedMinutes;
  final int actualMinutes;
  final int missingHours;
  final int missingMinutes;
  final int effectiveMinutes;
  /// 休息时间：实际时间 - 记录时间 + 每满 4 小时加 10 分钟。
  final int restMinutes;

  const ShiftStats({
    required this.name,
    required this.count,
    required this.recordedMinutes,
    required this.actualMinutes,
    required this.missingHours,
    required this.missingMinutes,
    required this.effectiveMinutes,
    required this.restMinutes,
  });

  String get recordedText =>
      missingHours == count ? '—' : recordedTextValue(recordedMinutes);
  String get actualText => recordedTextValue(actualMinutes);
}

String recordedTextValue(int minutes) {
  final total = minutes.round();
  if (total % 60 == 0) return '${total ~/ 60}小时';
  return '${(total / 6).round() / 10}小时';
}

List<ShiftStats> statsInRange(
  List<ShiftRecord> shifts, {
  String? start,
  String? end,
}) {
  final order = <String>[];
  final map = <String, _Accumulator>{};

  for (final s in shifts) {
    final key = dateKey(s.date);
    if (key.isEmpty || s.name.isEmpty) continue;
    if (start != null && key.compareTo(start) < 0) continue;
    if (end != null && key.compareTo(end) > 0) continue;

    final acc = map.putIfAbsent(s.name, () {
      order.add(s.name);
      return _Accumulator(s.name);
    });
    final actual = shiftMinutes(s.startMinutes, s.endMinutes);
    acc.count += 1;
    acc.actualMinutes += actual;
    if (s.recordedHours <= 0) {
      acc.missingHours += 1;
      acc.missingMinutes += actual;
    } else {
      final recorded = (s.recordedHours * 60).round();
      acc.recordedMinutes += recorded;
      // 休息规则与实际/记录工时使用同一套算法，避免多处口径不一致。
      acc.restMinutes += restMinutes(actual, recorded) ?? 0;
    }
  }

  final list = order.map((name) {
    final acc = map[name]!;
    return ShiftStats(
      name: name,
      count: acc.count,
      recordedMinutes: acc.recordedMinutes,
      actualMinutes: acc.actualMinutes,
      missingHours: acc.missingHours,
      missingMinutes: acc.missingMinutes,
      effectiveMinutes: acc.recordedMinutes + acc.missingMinutes,
      restMinutes: acc.restMinutes,
    );
  }).toList();
  list.sort((a, b) => b.recordedMinutes.compareTo(a.recordedMinutes));
  return list;
}

class _Accumulator {
  final String name;
  int count = 0;
  int recordedMinutes = 0;
  int actualMinutes = 0;
  int missingHours = 0;
  int missingMinutes = 0;
  int restMinutes = 0;
  _Accumulator(this.name);
}

List<ShiftStats> periodStats(List<ShiftRecord> shifts, String key) {
  final range = periodRange(key);
  if (range == null) return const <ShiftStats>[];
  return statsInRange(shifts, start: range.start, end: range.end);
}

String todayKey() => dateKey(DateTime.now());

const List<String> weekLabels = <String>[
  '周日', '周一', '周二', '周三', '周四', '周五', '周六',
];

String dateLabel(String date) {
  final parts = date.split('-');
  if (parts.length != 3) return date;
  final dt = DateTime(
    int.tryParse(parts[0]) ?? 2026,
    int.tryParse(parts[1]) ?? 1,
    int.tryParse(parts[2]) ?? 1,
  );
  return '${parts[1]}-${parts[2]} ${weekLabels[dt.weekday % 7]}';
}
