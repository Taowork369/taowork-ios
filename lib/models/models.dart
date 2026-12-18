class ReportEntry {
  final String id;
  final DateTime createdAt;
  final Map<String, String> values;
  final List<String> images;

  ReportEntry({
    required this.id,
    required this.createdAt,
    required this.values,
    this.images = const <String>[],
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'values': values,
        'images': images,
      };

  factory ReportEntry.fromJson(Map<String, dynamic> json) {
    return ReportEntry(
      id: json['id'] as String? ?? DateTime.now().microsecondsSinceEpoch.toString(),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      values: (json['values'] as Map? ?? const <String, dynamic>{}).map(
        (key, value) => MapEntry(key.toString(), value.toString()),
      ),
      images: (json['images'] as List? ?? const <dynamic>[])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class ShiftRecord {
  final String id;
  final String name;
  final DateTime date;
  final int startMinutes;
  final int endMinutes;
  final int breakMinutes;
  final double recordedHours;

  /// 岗位角色：SM / BA / SS / 空。用于周视图色块区分，可选且向后兼容。
  final String role;

  /// 员工编号：小豆导入时用 staffId 做身份锚点，写入后持久化。
  final String staffId;

  const ShiftRecord({
    required this.id,
    required this.name,
    required this.date,
    required this.startMinutes,
    required this.endMinutes,
    this.breakMinutes = 0,
    this.recordedHours = 0,
    this.role = '',
    this.staffId = '',
  });

  double get rawHours {
    var end = endMinutes;
    if (end <= startMinutes) end += 24 * 60;
    final total = (end - startMinutes - breakMinutes) / 60.0;
    return total < 0 ? 0 : total;
  }

  double get hours => recordedHours > 0 ? recordedHours : rawHours;

  ShiftRecord copyWith({
    String? name,
    DateTime? date,
    int? startMinutes,
    int? endMinutes,
    int? breakMinutes,
    double? recordedHours,
    String? role,
    String? staffId,
  }) {
    return ShiftRecord(
      id: id,
      name: name ?? this.name,
      date: date ?? this.date,
      startMinutes: startMinutes ?? this.startMinutes,
      endMinutes: endMinutes ?? this.endMinutes,
      breakMinutes: breakMinutes ?? this.breakMinutes,
      recordedHours: recordedHours ?? this.recordedHours,
      role: role ?? this.role,
      staffId: staffId ?? this.staffId,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'date': date.toIso8601String(),
        'startMinutes': startMinutes,
        'endMinutes': endMinutes,
        'breakMinutes': breakMinutes,
        'recordedHours': recordedHours,
        'role': role,
        'staffId': staffId,
      };

  factory ShiftRecord.fromJson(Map<String, dynamic> json) {
    return ShiftRecord(
      id: json['id'] as String? ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: json['name'] as String? ?? '',
      date: DateTime.tryParse(json['date'] as String? ?? '') ?? DateTime.now(),
      startMinutes: (json['startMinutes'] as num?)?.toInt() ?? 540,
      endMinutes: (json['endMinutes'] as num?)?.toInt() ?? 1080,
      breakMinutes: (json['breakMinutes'] as num?)?.toInt() ?? 0,
      recordedHours: (json['recordedHours'] as num?)?.toDouble() ?? 0,
      role: json['role'] as String? ?? '',
      staffId: json['staffId'] as String? ?? '',
    );
  }
}

class WageResult {
  final String name;
  final double hours;
  final double hourly;
  final bool missingRecord;

  const WageResult({
    required this.name,
    required this.hours,
    required this.hourly,
    this.missingRecord = false,
  });

  double get amount => hours * hourly;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        'hours': hours,
        'hourly': hourly,
        'missingRecord': missingRecord,
      };
}
