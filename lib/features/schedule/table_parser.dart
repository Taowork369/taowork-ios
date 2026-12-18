import '../../models/models.dart';

const List<String> defaultRoster = <String>[
  '张志超', '魏瑞萱', '郝医玮', '程杰涛', '管苗彤',
];

final RegExp _nameNoise = RegExp(
  r'^(姓名|员工|店员|全职|兼职|合计|总计|出勤|备注|岗位|工号|日期|排班表|人员|名字|序号|班次|时间|小计|店长|主管|组长|领班|实习|见习|值班|早晚班|通班|职级|部门|门店|星期|周一|周二|周三|周四|周五|周六|周日)$',
);
final RegExp _summaryRow = RegExp(r'出勤|人数|重叠率|每日工时|合计|总计|备注|编排|说明|签章|审核|制表|签名|工时合计');
final RegExp _weekWords = RegExp(r'周[一二三四五六日天]|星期[一二三四五六日天]|礼拜[一二三四五六日天]');

String _pad2(int n) => n < 10 ? '0$n' : '$n';

String normalize(String text) {
  final buffer = StringBuffer();
  for (final rune in text.runes) {
    if (rune >= 0xFF01 && rune <= 0xFF5E) {
      buffer.writeCharCode(rune - 0xFEE0);
    } else {
      buffer.writeCharCode(rune);
    }
  }
  return buffer
      .toString()
      .replaceAll(RegExp(r'[\u3000\u00a0\u200b-\u200d\ufeff]'), ' ')
      .replaceAll(RegExp(r'[—–−‐‑‒﹣－~～〜]'), '-')
      .replaceAll('：', ':')
      .replaceAll(RegExp(r'．|。'), '.')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String digitFix(String text) {
  return text
      .replaceAll(RegExp(r'[OoQＤ〇]'), '0')
      .replaceAll(RegExp(r'[lI｜|！]'), '1')
      .replaceAll(RegExp(r'[Zz]'), '2')
      .replaceAll(RegExp(r'[Ss]'), '5')
      .replaceAll(RegExp(r'[Bb]'), '8')
      .replaceAll(RegExp(r'[Tt]'), '7')
      .replaceAll(RegExp(r'[gq]'), '9');
}

String _chineseTime(String text) {
  return text
      .replaceAllMapped(RegExp(r'(\d{1,2})\s*点半'), (m) => '${m.group(1)}:30')
      .replaceAllMapped(
        RegExp(r'(\d{1,2})\s*点\s*(\d{1,2})\s*分'),
        (m) => '${m.group(1)}:${_pad2(int.parse(m.group(2) ?? '0'))}',
      )
      .replaceAllMapped(RegExp(r'(\d{1,2})\s*点'), (m) => '${m.group(1)}:00')
      .replaceAll('分', '');
}

String? _validHM(String? h, String? m) {
  final hh = int.tryParse(h ?? '');
  final mm = int.tryParse(m ?? '');
  if (hh == null || mm == null || hh < 0 || hh > 24 || mm < 0 || mm > 59) {
    return null;
  }
  return '${_pad2(hh)}:${_pad2(mm)}';
}

double? _extractHours(String text) {
  final match = RegExp(r'(\d{1,2}(?:\.\d)?)\s*(?:H|h|小时|hr|時)').firstMatch(text);
  if (match == null) return null;
  final value = double.tryParse(match.group(1) ?? '');
  return value != null && value > 0 && value <= 24 ? value : null;
}

class ParsedShift {
  final String start;
  final String end;
  final double? hours;
  const ParsedShift(this.start, this.end, this.hours);
}

List<ParsedShift> extractShifts(String text) {
  final s = _chineseTime(digitFix(normalize(text)));
  final out = <ParsedShift>[];
  final re = RegExp(
    r'(\d{1,2})\s*[:.]\s*(\d{2})\s*[\s\-~至到]{1,8}\s*(\d{1,2})\s*[:.]\s*(\d{2})',
  );
  for (final match in re.allMatches(s)) {
    final a = _validHM(match.group(1), match.group(2));
    final b = _validHM(match.group(3), match.group(4));
    if (a != null && b != null && a != b) out.add(ParsedShift(a, b, null));
  }
  if (out.isEmpty) {
    final re2 = RegExp(r'(\d{2})(\d{2})\s*-\s*(\d{2})(\d{2})');
    for (final match in re2.allMatches(s)) {
      final a = _validHM(match.group(1), match.group(2));
      final b = _validHM(match.group(3), match.group(4));
      if (a != null && b != null && a != b) out.add(ParsedShift(a, b, null));
    }
  }
  if (out.isEmpty) return out;
  final hours = _extractHours(s);
  return out.map((x) => ParsedShift(x.start, x.end, hours)).toList();
}

String? extractName(String text, [List<String> roster = defaultRoster]) {
  final compact = normalize(text).replaceAll(
    RegExp(r'[\s,，、\/()（）\[\]【】|·._-]'),
    '',
  );
  for (final name in roster) {
    if (name.length >= 2 && compact.contains(name)) return name;
  }
  final raw = normalize(text);
  if ((raw.contains(':') || raw.contains('.')) && RegExp(r'\d{2}').hasMatch(raw)) {
    return null;
  }
  final parts = raw.split(RegExp(r'[\s,，、\/()（）\[\]【】|]+')).where((p) => p.isNotEmpty);
  for (final part in parts) {
    final clean = part.replaceAll(RegExp(r'[^\u4e00-\u9fa5]'), '');
    if (clean.isEmpty || _nameNoise.hasMatch(clean)) continue;
    if (RegExp(r'^[\u4e00-\u9fa5]{2,4}$').hasMatch(clean)) return clean;
  }
  final chinese = raw.replaceAll(RegExp(r'[^\u4e00-\u9fa5]'), '');
  if (chinese.length >= 2 &&
      chinese.length <= 4 &&
      !_nameNoise.hasMatch(chinese)) {
    return chinese;
  }
  return null;
}

String? extractDate(String text, int year) {
  final s = digitFix(normalize(text));
  final full = RegExp(r'(\d{4})\s*[-\/年.]\s*(\d{1,2})\s*[-\/月.]\s*(\d{1,2})')
      .firstMatch(s);
  if (full != null) {
    final month = int.parse(full.group(2) ?? '0');
    final day = int.parse(full.group(3) ?? '0');
    if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
      return '${full.group(1)}-${_pad2(month)}-${_pad2(day)}';
    }
  }
  if (!s.contains(':')) {
    final short = RegExp(r'(\d{1,2})\s*[-\/月.]\s*(\d{1,2})\s*日?').firstMatch(s);
    if (short != null) {
      final month = int.parse(short.group(1) ?? '0');
      final day = int.parse(short.group(2) ?? '0');
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31 && !s.contains(RegExp(r'[Hh]'))) {
        return '$year-${_pad2(month)}-${_pad2(day)}';
      }
    }
  }
  return null;
}

class TableParseResult {
  final List<ShiftRecord> shifts;
  final List<String> dates;
  final List<String> names;
  final List<String> warnings;

  const TableParseResult({
    required this.shifts,
    required this.dates,
    required this.names,
    required this.warnings,
  });
}

/// 粘贴文本解析入口：每行按 Tab 或连续 2+ 空格分列。
/// 第一行识别为日期表头，其余行首列识别姓名，后续列识别班次。
TableParseResult parsePastedText(String text, {int? year}) {
  final y = year ?? DateTime.now().year;
  final warnings = <String>[];
  final rows = text
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .map((line) => line.split(RegExp(r'\t| {2,}')).map((c) => c.trim()).toList())
      .toList();

  if (rows.isEmpty) {
    return const TableParseResult(
      shifts: <ShiftRecord>[],
      dates: <String>[],
      names: <String>[],
      warnings: <String>['没有读到任何文字，请先粘贴排班表内容'],
    );
  }

  final dateCols = <int, String>{};
  for (var i = 0; i < rows.first.length; i++) {
    final cell = rows.first[i];
    final date = extractDate(cell, y);
    if (date != null) {
      dateCols[i] = date;
    } else if (!_weekWords.hasMatch(cell) && i > 0) {
      // 支持表头写成 16 / 17 / 18 这类日号。
      final day = int.tryParse(digitFix(cell).replaceAll(RegExp(r'[^0-9]'), ''));
      if (day != null && day >= 1 && day <= 31) {
        dateCols[i] = '$y-${_pad2(DateTime.now().month)}-${_pad2(day)}';
      }
    }
  }

  if (dateCols.isEmpty) {
    warnings.add('没找到日期表头，请确认第一行包含日期或日号');
    return TableParseResult(
      shifts: const <ShiftRecord>[],
      dates: const <String>[],
      names: const <String>[],
      warnings: warnings,
    );
  }

  final shifts = <ShiftRecord>[];
  final names = <String>[];
  for (var r = 1; r < rows.length; r++) {
    final cells = rows[r];
    if (cells.isEmpty) continue;
    final name = extractName(cells.first);
    if (name == null || _summaryRow.hasMatch(cells.first)) continue;
    if (!names.contains(name)) names.add(name);

    for (final entry in dateCols.entries) {
      final col = entry.key;
      if (col >= cells.length) continue;
      for (final parsed in extractShifts(cells[col])) {
        shifts.add(
          ShiftRecord(
            id: 'ocr_${r}_${col}_${shifts.length}',
            name: name,
            date: DateTime.parse(entry.value),
            startMinutes: _hmToMinutes(parsed.start) ?? 0,
            endMinutes: _hmToMinutes(parsed.end) ?? 0,
            recordedHours: parsed.hours ?? 0,
          ),
        );
      }
    }
  }

  if (shifts.isEmpty) {
    warnings.add('识别到 ${dateCols.length} 个日期列，但没解析出班次时间');
  }
  return TableParseResult(
    shifts: shifts,
    dates: dateCols.values.toList(),
    names: names,
    warnings: warnings,
  );
}

int? _hmToMinutes(String text) {
  final parts = text.split(':');
  if (parts.length != 2) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null) return null;
  return h * 60 + m;
}
