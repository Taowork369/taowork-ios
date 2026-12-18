import 'dart:math' as math;

import '../../models/models.dart';
import 'table_parser.dart';

/// 把 Vision OCR 识别出的排班表（打印表格照片）还原成班次记录。
/// 思路：按文字框位置重建「日期列 × 人员行」，逐单元格解析时间段与工时。
class _Token {
  final String text;
  final double x;
  final double y;
  final double w;
  final double h;

  _Token(this.text, this.x, this.y, this.w, this.h);

  double get cx => x + w / 2;

  /// Vision 坐标原点在左下角，转成自上而下的 y（0 在顶部）。
  double get cy => 1 - (y + h / 2);
}

class _DateColumn {
  final String date;
  final double cx;

  _DateColumn(this.date, this.cx);
}

final RegExp _fullDate = RegExp(
  r'(20\d{2})\s*[-/.年]\s*(\d{1,2})\s*[-/.月]\s*(\d{1,2})\s*日?',
);
final RegExp _shortDate = RegExp(r'(?<!\d)(\d{1,2})\s*[-/.月]\s*(\d{1,2})\s*日?(?!\d)');
final RegExp _summaryWords = RegExp(
  '出勤|全职|兼职|人数|重叠|每日工时|合计|总计|备注|说明|注释|任务|编码|签章|审核|制表|签名|'
  '周总计|差异|当周|累计|排班|班次|工时|岗位|部门|职级|门店|星期|周[一二三四五六日天]',
);
final RegExp _weekdayOnly = RegExp(r'^(周|星期|礼拜)[一二三四五六日天]$');

double _num(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse('${value ?? ''}') ?? 0;
}

String _pad2(int n) => n < 10 ? '0$n' : '$n';

List<_Token> _readTokens(List<Map<String, dynamic>> items) {
  final out = <_Token>[];
  for (final item in items) {
    final text = (item['text'] as String? ?? '').trim();
    if (text.isEmpty) continue;
    final x = _num(item['x']);
    final y = _num(item['y']);
    final w = _num(item['w']);
    final h = _num(item['h']);
    if (w <= 0 || h <= 0) continue;
    out.add(_Token(text, x, y, w, h));
  }
  return out;
}

List<_DateColumn> _findDateColumns(List<_Token> tokens, int year) {
  final full = <_DateColumn>[];
  final short = <_DateColumn>[];
  for (final token in tokens) {
    final s = normalize(token.text);
    if (s.isEmpty || s.contains(':')) continue;
    for (final m in _fullDate.allMatches(s)) {
      final y = int.tryParse(m.group(1) ?? '') ?? year;
      final month = int.tryParse(m.group(2) ?? '') ?? 0;
      final day = int.tryParse(m.group(3) ?? '') ?? 0;
      if (month < 1 || month > 12 || day < 1 || day > 31) continue;
      final fraction = s.isEmpty ? 0.5 : ((m.start + m.end) / 2) / s.length;
      full.add(_DateColumn(
        '${y.toString().padLeft(4, '0')}-${_pad2(month)}-${_pad2(day)}',
        token.x + token.w * fraction,
      ));
    }
  }

  if (full.isEmpty) {
    // 表头没写年份时退化为「月-日」，只在页面上半部分找，避免误把别的数字当日期。
    for (final token in tokens) {
      if (token.cy > 0.5) continue;
      final s = normalize(token.text);
      if (s.isEmpty || s.contains(':') || _fullDate.hasMatch(s)) continue;
      for (final m in _shortDate.allMatches(s)) {
        final month = int.tryParse(m.group(1) ?? '') ?? 0;
        final day = int.tryParse(m.group(2) ?? '') ?? 0;
        if (month < 1 || month > 12 || day < 1 || day > 31) continue;
        final fraction = s.isEmpty ? 0.5 : ((m.start + m.end) / 2) / s.length;
        short.add(_DateColumn(
          '$year-${_pad2(month)}-${_pad2(day)}',
          token.x + token.w * fraction,
        ));
      }
    }
  }

  final chosen = full.isNotEmpty ? full : short;
  final byDate = <String, _DateColumn>{};
  for (final col in chosen) {
    byDate.putIfAbsent(col.date, () => col);
  }
  final cols = byDate.values.toList()..sort((a, b) => a.cx.compareTo(b.cx));
  return cols;
}

String? _nameOfToken(_Token token) {
  final raw = normalize(token.text);
  if (raw.isEmpty || _summaryWords.hasMatch(raw)) return null;
  if (_weekdayOnly.hasMatch(raw)) return null;
  final name = extractName(raw);
  if (name == null) return null;
  if (name.length < 2 || name.length > 4) return null;
  if (!RegExp(r'^[\u4e00-\u9fa5]{2,4}$').hasMatch(name)) return null;
  if (_summaryWords.hasMatch(name)) return null;
  return name;
}

double _median(List<double> values) {
  if (values.isEmpty) return 0;
  final sorted = values.toList()..sort();
  final mid = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[mid];
  return (sorted[mid - 1] + sorted[mid]) / 2;
}

/// 识别排班表，返回与粘贴导入相同结构的结果（可直接写入同一份班次列表）。
TableParseResult parseScheduleOcr(
  List<Map<String, dynamic>> items, {
  int? year,
}) {
  final y = year ?? DateTime.now().year;
  final warnings = <String>[];
  final tokens = _readTokens(items);
  if (tokens.isEmpty) {
    return const TableParseResult(
      shifts: <ShiftRecord>[],
      dates: <String>[],
      names: <String>[],
      warnings: <String>['图片里没有识别到文字，请换一张更清晰的照片'],
    );
  }

  final columns = _findDateColumns(tokens, y);
  if (columns.isEmpty) {
    return const TableParseResult(
      shifts: <ShiftRecord>[],
      dates: <String>[],
      names: <String>[],
      warnings: <String>['没有识别到日期表头（如 2026-12-07 周一），请确认是排班表'],
    );
  }

  final spacing = columns.length > 1
      ? _median(<double>[
          for (var i = 1; i < columns.length; i++)
            (columns[i].cx - columns[i - 1].cx).abs(),
        ])
      : 0.14;
  final leftBoundary = columns.first.cx - spacing * 0.52;

  // 1. 左侧区域里所有像「中文姓名」的文字框，作为员工行锚点。
  final anchors = <_Token>[];
  final anchorNames = <String>[];
  for (final token in tokens) {
    if (token.cx >= leftBoundary) continue;
    if (_nameOfToken(token) == null) continue;
    final name = _nameOfToken(token)!;
    var duplicate = false;
    for (var i = 0; i < anchors.length; i++) {
      if (anchorNames[i] == name && (anchors[i].cy - token.cy).abs() < 0.012) {
        duplicate = true;
        break;
      }
    }
    if (duplicate) continue;
    anchors.add(token);
    anchorNames.add(name);
  }

  if (anchors.isEmpty) {
    return TableParseResult(
      shifts: const <ShiftRecord>[],
      dates: columns.map((c) => c.date).toList(),
      names: const <String>[],
      warnings: const <String>['识别到日期列，但没有识别到人员姓名'],
    );
  }

  final anchorOrder = List<int>.generate(anchors.length, (i) => i)
    ..sort((a, b) => anchors[a].cy.compareTo(anchors[b].cy));
  final sortedAnchors = anchorOrder.map((i) => anchors[i]).toList();
  final sortedNames = anchorOrder.map((i) => anchorNames[i]).toList();

  final pitches = <double>[
    for (var i = 1; i < sortedAnchors.length; i++)
      sortedAnchors[i].cy - sortedAnchors[i - 1].cy,
  ];
  final pitch = pitches.isEmpty ? 0.06 : _median(pitches);
  final rowTolerance = math.max(0.018, pitch * 0.62);

  // 2. 把每个文字框按 x 分到日期列、按 y 分到最近的人员行。
  final cells = <int, Map<int, List<_Token>>>{};
  for (final token in tokens) {
    if (token.cx < leftBoundary) continue;
    final normalized = normalize(token.text);
    if (normalized.isEmpty || _weekdayOnly.hasMatch(normalized)) continue;
    if (_fullDate.hasMatch(normalized)) continue;

    var colIndex = -1;
    var bestCol = spacing * 0.55;
    for (var i = 0; i < columns.length; i++) {
      final d = (token.cx - columns[i].cx).abs();
      if (d <= bestCol) {
        bestCol = d;
        colIndex = i;
      }
    }
    if (colIndex < 0) continue;

    var anchorIndex = -1;
    var bestRow = rowTolerance;
    for (var i = 0; i < sortedAnchors.length; i++) {
      final d = (token.cy - sortedAnchors[i].cy).abs();
      if (d <= bestRow) {
        bestRow = d;
        anchorIndex = i;
      }
    }
    if (anchorIndex < 0) continue;

    cells
        .putIfAbsent(anchorIndex, () => <int, List<_Token>>{})
        .putIfAbsent(colIndex, () => <_Token>[])
        .add(token);
  }

  // 3. 逐单元格拼回文本并解析时间段；纯工时文字补到同格时间后面。
  final shifts = <ShiftRecord>[];
  final namesWithShift = <String>[];
  final seen = <String>{};
  for (final anchorEntry in cells.entries) {
    final anchorIndex = anchorEntry.key;
    final name = sortedNames[anchorIndex];
    final byCol = anchorEntry.value;
    final colIndices = byCol.keys.toList()..sort();
    for (final colIndex in colIndices) {
      final list = byCol[colIndex]!..sort((a, b) {
          final dy = a.cy.compareTo(b.cy);
          return dy != 0 ? dy : a.cx.compareTo(b.cx);
        });
      final text = list.map((t) => t.text).join(' ');
      if (text.trim().isEmpty) continue;
      final parsedList = extractShifts(text);
      if (parsedList.isEmpty) continue;
      // 如果时间是单独一个文字框、工时「11H」被 OCR 拆成另一个框，前面已按顺序拼接。
      for (final parsed in parsedList) {
        final start = _hmToMinutes(parsed.start);
        final end = _hmToMinutes(parsed.end);
        if (start == null || end == null || start == end) continue;
        final date = columns[colIndex].date;
        final key = '$name|$date|$start|$end|${parsed.hours ?? 0}';
        if (!seen.add(key)) continue;
        shifts.add(ShiftRecord(
          id: 'doc_${anchorIndex}_${colIndex}_${shifts.length}',
          name: name,
          date: DateTime.parse(date),
          startMinutes: start,
          endMinutes: end,
          recordedHours: parsed.hours ?? 0,
        ));
        if (!namesWithShift.contains(name)) namesWithShift.add(name);
      }
    }
  }

  if (shifts.isEmpty) {
    warnings.add(
      '识别到 ${columns.length} 个日期列、${namesWithShift.isEmpty ? sortedNames.length : namesWithShift.length} 人，但没有解析出班次时间',
    );
  }

  return TableParseResult(
    shifts: shifts,
    dates: columns.map((c) => c.date).toList(),
    names: namesWithShift.isEmpty ? sortedNames : namesWithShift,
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
