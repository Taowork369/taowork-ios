import 'schedule_logic.dart';

double round2(num value) => (value * 100).round() / 100;

String moneyText(num input) {
  var value = round2(input);
  final negative = value < 0;
  value = value.abs();
  final fixed = value.toStringAsFixed(2);
  final parts = fixed.split('.');
  final intPart = parts[0];
  final dec = parts[1];
  final buffer = StringBuffer();
  var count = 0;
  for (var i = intPart.length - 1; i >= 0; i--) {
    buffer.write(intPart[i]);
    count++;
    if (count % 3 == 0 && i > 0) buffer.write(',');
  }
  var out = buffer.toString().split('').reversed.join();
  if (dec != '00') out = '$out.$dec';
  return '${negative ? '-' : ''}¥$out';
}

String hoursText(int minutes) {
  final total = (minutes / 6).round() / 10;
  if ((total - total.round()).abs() < 0.001) return '${total.round()}h';
  return '${total.toStringAsFixed(1)}h';
}

double hours(int minutes) => (minutes / 6).round() / 10;

double? parseWage(String text) {
  final cleaned = text.replaceAll(RegExp(r'[¥￥,，\s]'), '').trim();
  if (cleaned.isEmpty) return null;
  final value = double.tryParse(cleaned);
  if (value == null || value < 0) return null;
  return round2(value > 10000 ? 10000 : value);
}

class WageRow {
  final String name;
  final int count;
  final int minutes;
  final double hoursValue;
  final String hoursTextValue;
  final int recordedMinutes;
  final int actualMinutes;
  final int missingHours;
  final int fallbackMinutes;
  /// 休息时间：实际 - 记录 + 每满 4 小时 10 分钟。
  final int restMinutes;
  final double hourly;
  final bool hasWage;
  final String wageText;
  final double salary;
  final String salaryText;

  const WageRow({
    required this.name,
    required this.count,
    required this.minutes,
    required this.hoursValue,
    required this.hoursTextValue,
    required this.recordedMinutes,
    required this.actualMinutes,
    required this.missingHours,
    required this.fallbackMinutes,
    required this.restMinutes,
    required this.hourly,
    required this.hasWage,
    required this.wageText,
    required this.salary,
    required this.salaryText,
  });
}

class WageTotals {
  final int people;
  final int minutes;
  final double hoursValue;
  final String hoursTextValue;
  final double salary;
  final String salaryText;
  final int wageCount;
  final int missingWage;
  final double avgHourly;
  final String avgHourlyText;
  final int restMinutes;

  const WageTotals({
    required this.people,
    required this.minutes,
    required this.hoursValue,
    required this.hoursTextValue,
    required this.salary,
    required this.salaryText,
    required this.wageCount,
    required this.missingWage,
    required this.avgHourly,
    required this.avgHourlyText,
    required this.restMinutes,
  });
}

class WageSettlement {
  final List<WageRow> rows;
  final WageTotals totals;

  const WageSettlement({required this.rows, required this.totals});
}

WageSettlement settle(List<ShiftStats> stats, Map<String, double> wages) {
  final rows = stats.map((item) {
    final minutes = item.effectiveMinutes;
    final hourly = wages[item.name] ?? 0;
    final hasWage = wages.containsKey(item.name);
    final salary = hasWage ? round2(minutes / 60 * hourly) : 0.0;
    return WageRow(
      name: item.name,
      count: item.count,
      minutes: minutes,
      hoursValue: hours(minutes),
      hoursTextValue: hoursText(minutes),
      recordedMinutes: item.recordedMinutes,
      actualMinutes: item.actualMinutes,
      missingHours: item.missingHours,
      fallbackMinutes: item.missingMinutes,
      restMinutes: item.restMinutes,
      hourly: hourly,
      hasWage: hasWage,
      wageText: hasWage ? moneyText(hourly) : '',
      salary: salary,
      salaryText: moneyText(salary),
    );
  }).toList();

  var totalMinutes = 0;
  var totalSalary = 0.0;
  var wageSum = 0.0;
  var wageCount = 0;
  var restSum = 0;
  for (final row in rows) {
    totalMinutes += row.minutes;
    totalSalary += row.salary;
    restSum += row.restMinutes;
    if (row.hasWage) {
      wageSum += row.hourly;
      wageCount += 1;
    }
  }

  return WageSettlement(
    rows: rows,
    totals: WageTotals(
      people: rows.length,
      minutes: totalMinutes,
      hoursValue: hours(totalMinutes),
      hoursTextValue: hoursText(totalMinutes),
      salary: round2(totalSalary),
      salaryText: moneyText(totalSalary),
      wageCount: wageCount,
      missingWage: rows.length - wageCount,
      avgHourly: wageCount > 0 ? round2(wageSum / wageCount) : 0,
      avgHourlyText: wageCount > 0 ? moneyText(wageSum / wageCount) : '—',
      restMinutes: restSum,
    ),
  );
}

List<WageRow> sortRows(List<WageRow> rows, String key) {
  final list = List<WageRow>.from(rows);
  if (key == 'hours') {
    list.sort((a, b) => b.minutes.compareTo(a.minutes));
  } else if (key == 'name') {
    list.sort((a, b) => a.name.compareTo(b.name));
  } else {
    list.sort((a, b) {
      final cmp = b.salary.compareTo(a.salary);
      return cmp != 0 ? cmp : b.minutes.compareTo(a.minutes);
    });
  }
  return list;
}
