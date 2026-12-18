import 'dart:math' as math;

const List<String> emojiPool = <String>[
  '💪', '🔥', '🌟', '🚀', '👍', '🎯', '💯', '🏆', '🥇', '🍀',
  '🙌', '😊', '💫', '🌈', '👏', '🎉', '🌻', '🥳', '💐', '🎈',
  '🍭', '🐯', '🦁', '🐬', '🌸', '🎵', '🔆', '🎊',
];

const String divider = '…………………………………………';

class LineConfig {
  final String id;
  final String label;
  final String placeholder;
  final String suffix;
  final String? base;
  final bool ratio;
  final bool isDivider;

  const LineConfig({
    this.id = '',
    this.label = '',
    this.placeholder = '',
    this.suffix = '',
    this.base,
    this.ratio = false,
    this.isDivider = false,
  });
}

const List<LineConfig> lineOrder = <LineConfig>[
  LineConfig(id: 'comps', label: 'Comps', placeholder: '如 30', suffix: '%'),
  LineConfig(id: 'fp', label: 'FP', placeholder: '如 45', suffix: '%'),
  LineConfig(id: 'sales', label: 'Sales', placeholder: '如 10320.5'),
  LineConfig(id: 'adt', label: 'ADT', placeholder: '如 233'),
  LineConfig(id: 'at', label: 'AT', placeholder: '如 44.29'),
  LineConfig(id: 'posAdt', label: 'POS ADT', placeholder: '如 96'),
  LineConfig(id: 'mopAdt', label: 'MOP ADT', placeholder: '如 51'),
  LineConfig(isDivider: true),
  LineConfig(id: 'sr', label: 'SR usd/upt', placeholder: '手填 22', base: 'adt'),
  LineConfig(id: 'foodUsd', label: 'Food USD/upt', placeholder: '手填 45', base: 'adt'),
  LineConfig(id: 'foodStore', label: 'Food in store upt', placeholder: '手填 8', base: 'posAdt'),
  LineConfig(id: 'mer', label: 'MER', placeholder: '如 2'),
  LineConfig(id: 'bevApu', label: 'Bev apu', placeholder: '如 21.4', ratio: true),
  LineConfig(id: 'cupMix', label: '升杯/加类', placeholder: '可留空'),
  LineConfig(id: 'mopScan', label: 'Mop 扫码率', placeholder: '如 72', suffix: '%'),
  LineConfig(id: 'ext', label: '延伸服务', placeholder: '如 9'),
  LineConfig(id: 'lto', label: 'lto', placeholder: '如 49'),
];

const List<String> baseIds = <String>[
  'comps', 'fp', 'sales', 'adt', 'at', 'posAdt', 'mopAdt',
  'mer', 'cupMix', 'mopScan', 'ext', 'lto',
];

const List<String> inputIds = <String>[
  'comps', 'fp', 'sales', 'adt', 'at', 'posAdt', 'mopAdt',
  'sr', 'foodUsd', 'foodStore', 'mer', 'cupMix', 'mopScan', 'ext', 'lto',
  'bev1', 'bev2',
];

const List<String> calcIds = <String>['sr', 'foodUsd', 'foodStore'];

const List<Map<String, String>> rules = <Map<String, String>>[
  <String, String>{'key': 'direct', 'name': '直接填写'},
  <String, String>{'key': 'percent', 'name': '自动加 %'},
  <String, String>{'key': 'base', 'name': '÷基数×1000'},
  <String, String>{'key': 'ratio', 'name': '两数相除'},
];

class CustomField {
  String id;
  String label;
  String rule;
  String base;

  CustomField({
    required this.id,
    required this.label,
    this.rule = 'direct',
    this.base = 'adt',
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'label': label,
        'rule': rule,
        'base': base,
      };

  factory CustomField.fromJson(Map<String, dynamic> json) {
    final ruleValue = json['rule'] as String? ?? 'direct';
    return CustomField(
      id: json['id'] as String? ?? '',
      label: json['label'] as String? ?? '',
      rule: rules.any((r) => r['key'] == ruleValue) ? ruleValue : 'direct',
      base: baseIds.contains(json['base']) ? json['base'] as String : 'adt',
    );
  }
}

CustomField makeCustomField() {
  final suffix = math.Random().nextInt(1296).toRadixString(36);
  return CustomField(
    id: 'c_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}_$suffix',
    label: '',
  );
}

List<CustomField> sanitizeCustomFields(List<dynamic> list) {
  final out = <CustomField>[];
  final seen = <String>{};
  for (final item in list.take(30)) {
    if (item is! Map) continue;
    final rawId = item['id']?.toString() ?? '';
    final end = (rawId.length.clamp(0, 40) as num).toInt();
    final id = rawId.substring(0, end);
    if (id.isEmpty || seen.contains(id)) continue;
    seen.add(id);
    out.add(CustomField.fromJson(Map<String, dynamic>.from(item)));
  }
  return out;
}

int displayWidth(String input) {
  var width = 0;
  for (final rune in input.runes) {
    width += rune > 0x2e80 ? 2 : 1;
  }
  return width;
}

String padFullRight(String text, int target) {
  final gap = target - displayWidth(text);
  if (gap <= 0) return text;
  return text + '\u3000' * (gap ~/ 2) + ' ' * (gap % 2);
}

String padFullLeft(String text, int target) {
  final gap = target - displayWidth(text);
  if (gap <= 0) return text;
  return ' ' * (gap % 2) + '\u3000' * (gap ~/ 2) + text;
}

double? toNumber(Object? value) {
  if (value == null) return null;
  final s = value.toString().trim();
  if (s.isEmpty) return null;
  return double.tryParse(s);
}

String computeValue(Object? manual, Object? base) {
  final m = toNumber(manual);
  if (m == null) return '';
  final text = manual.toString().trim();
  final b = toNumber(base);
  if (b == null || b == 0) return '$text/';
  return '$text/${(m / b * 1000).round()}';
}

String computeRatio(Object? a, Object? b, [int digits = 2]) {
  final x = toNumber(a);
  final y = toNumber(b);
  if (x == null || y == null || y == 0) return '';
  return (x / y).toStringAsFixed(digits);
}

String computeBevApu(Map<String, String> values) =>
    computeRatio(values['bev1'], values['bev2'], 2);

String applySuffix(Object? value, String suffix) {
  final s = value?.toString().trim() ?? '';
  if (suffix.isEmpty || s.isEmpty) return s;
  return s.endsWith(suffix) ? s : '$s$suffix';
}

String customValue(CustomField field, Map<String, String> values) {
  final raw = values[field.id];
  switch (field.rule) {
    case 'ratio':
      return computeRatio(values['${field.id}1'], values['${field.id}2'], 2);
    case 'base':
      return computeValue(raw, values[field.base]);
    case 'percent':
      return applySuffix(raw, '%');
    default:
      return raw?.trim() ?? '';
  }
}

Map<String, String> createEmojis(List<CustomField> fields) {
  final pool = List<String>.from(emojiPool);
  final random = math.Random();
  for (var i = pool.length - 1; i > 0; i--) {
    final j = random.nextInt(i + 1);
    final tmp = pool[i];
    pool[i] = pool[j];
    pool[j] = tmp;
  }
  final map = <String, String>{};
  var k = 0;
  for (final cfg in lineOrder) {
    if (!cfg.isDivider) map[cfg.id] = pool[k++ % pool.length];
  }
  for (final cfg in fields) {
    map[cfg.id] = pool[k++ % pool.length];
  }
  return map;
}

class ReportRow {
  final String key;
  final bool isDivider;
  final String emoji;
  final String label;
  final String value;

  const ReportRow({
    required this.key,
    this.isDivider = false,
    this.emoji = '',
    this.label = '',
    this.value = '',
  });
}

List<ReportRow> buildRows({
  required String storeName,
  required Map<String, String> values,
  required Map<String, String> emojis,
  required bool showEmoji,
  required List<CustomField> customFields,
}) {
  final rows = <ReportRow>[
    ReportRow(key: 'store', label: '门店：$storeName'),
  ];

  for (final cfg in lineOrder) {
    if (cfg.isDivider) {
      rows.add(const ReportRow(key: 'divider', isDivider: true));
      continue;
    }
    final raw = values[cfg.id] ?? '';
    final value = cfg.ratio
        ? computeBevApu(values)
        : cfg.base != null
            ? computeValue(raw, values[cfg.base])
            : applySuffix(raw, cfg.suffix);
    rows.add(
      ReportRow(
        key: cfg.id,
        emoji: showEmoji ? (emojis[cfg.id] ?? emojiPool[math.Random().nextInt(emojiPool.length)]) : '',
        label: cfg.label,
        value: value,
      ),
    );
  }

  final custom = customFields.where((c) => c.label.trim().isNotEmpty).toList();
  if (custom.isNotEmpty) {
    rows.add(const ReportRow(key: 'custom-divider', isDivider: true));
    for (final cfg in custom) {
      rows.add(
        ReportRow(
          key: cfg.id,
          emoji: showEmoji ? (emojis[cfg.id] ?? emojiPool[math.Random().nextInt(emojiPool.length)]) : '',
          label: cfg.label,
          value: customValue(cfg, values),
        ),
      );
    }
  }
  return rows;
}

List<String> buildLines({
  required String storeName,
  required Map<String, String> values,
  required Map<String, String> emojis,
  required bool showEmoji,
  required List<CustomField> customFields,
}) {
  final rows = buildRows(
    storeName: storeName,
    values: values,
    emojis: emojis,
    showEmoji: showEmoji,
    customFields: customFields,
  );
  final fields = rows.where((r) => !r.isDivider && r.key != 'store').toList();
  var labelWidth = 0;
  var valueWidth = 0;
  for (final row in fields) {
    labelWidth = math.max(labelWidth, displayWidth('${row.label}：') + 1);
    valueWidth = math.max(valueWidth, displayWidth(row.value));
  }

  final lines = <String>['门店：$storeName'];
  for (final row in rows) {
    if (row.key == 'store') continue;
    if (row.isDivider) {
      lines.add(divider);
      continue;
    }
    final body = padFullRight('${row.label}：', labelWidth) +
        padFullLeft(row.value, valueWidth);
    lines.add(row.emoji.isEmpty ? body : '${row.emoji} $body');
  }
  return lines;
}

String buildText({
  required String storeName,
  required Map<String, String> values,
  required Map<String, String> emojis,
  required bool showEmoji,
  required List<CustomField> customFields,
}) {
  return buildLines(
    storeName: storeName,
    values: values,
    emojis: emojis,
    showEmoji: showEmoji,
    customFields: customFields,
  ).join('\n');
}
