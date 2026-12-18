/// 把一段口述/识别文本解析成报数字段。
/// 支持两种说法：
///  1) "Comps 30，FP 45，Sales 一万零三百二十" —— 名称 + 数字
///  2) "康普斯三十，FP四十五" —— 中文别名 + 中文数字
///
/// 返回命中的字段 id -> 文本值（未命中的不变）。
class SmartParseResult {
  final Map<String, String> values;
  final List<String> unmatched;

  const SmartParseResult({
    required this.values,
    required this.unmatched,
  });
}

class SmartInputParser {
  /// 字段别名：正规英文名 + 中文谐音/简称。
  static const Map<String, List<String>> aliases = <String, List<String>>{
    'comps': <String>['comps', '康普斯', '康波斯', '竞争', '客单价占比'],
    'fp': <String>['fp', '弗普', '毛利', '毛利率'],
    'sales': <String>['sales', '赛欧', '销售额', '营业额', '销售', '营收'],
    'adt': <String>['adt', 'adt', '客数', '交易笔数', '人数'],
    'at': <String>['at', '客单价', '单均价'],
    'posAdt': <String>['posadt', 'pos adt', 'pos客数', '收银客数'],
    'mopAdt': <String>['mopadt', 'mop adt', '移动客数'],
    'sr': <String>['sr', 'sr usd', '人效'],
    'foodUsd': <String>['food usd', 'foodusd', '餐饮美元'],
    'foodStore': <String>['food in store', 'foodstore', '店内餐饮'],
    'mer': <String>['mer', '酶', '人时产出'],
    'cupMix': <String>['cupmix', '升杯', '加类'],
    'mopScan': <String>['mopscan', '扫码率', '扫瞄率'],
    'ext': <String>['ext', '延伸服务', '延伸'],
    'lto': <String>['lto', '活动', '促销'],
    'bev1': <String>['bev1', '饮料一', '饮品一'],
    'bev2': <String>['bev2', '饮料二', '饮品二'],
  };

  /// 从文本解析字段值。existing 用于保留未提及字段。
  static SmartParseResult parse(String text, Map<String, String> existing) {
    final values = Map<String, String>.from(existing);
    final normalized = _normalize(text);
    final unmatched = <String>[];

    for (final entry in aliases.entries) {
      final id = entry.key;
      final names = entry.value;
      String? matchedName;
      for (final name in names) {
        final needle = _normalize(name);
        final idx = normalized.indexOf(needle);
        if (idx >= 0) {
          matchedName = needle;
          break;
        }
      }
      if (matchedName == null) continue;

      // 从匹配到的名称之后截取一段数字
      final start = normalized.indexOf(matchedName) + matchedName.length;
      final tail = normalized.substring(start);
      final number = _extractNumber(tail);
      if (number != null) {
        values[id] = number;
      } else {
        unmatched.add(id);
      }
    }

    return SmartParseResult(values: values, unmatched: unmatched);
  }

  /// 归一化：小写、去分隔标点、中文数字转阿拉伯、全角转半角。
  static String _normalize(String text) {
    var s = text.toLowerCase();
    final fullwidth = RegExp(r'[\uFF01-\uFF5E]');
    s = s.replaceAllMapped(fullwidth, (m) =>
        String.fromCharCode(m.group(0)!.codeUnitAt(0) - 0xFEE0));
    // 中文数字 -> 阿拉伯（覆盖常见表达）
    const cn = <String>[
      '一', '二', '三', '四', '五', '六', '七', '八', '九',
    ];
    for (var i = 0; i < cn.length; i++) {
      s = s.replaceAll(cn[i], '${i + 1}');
    }
    s = s.replaceAll('零', '0').replaceAll('点', '.').replaceAll('十', '10');
    // 常见单位与连接词
    s = s.replaceAll(RegExp(r'[，,。；;、\s%％元块]'), ' ');
    return s;
  }

  /// 从字符串开头附近提取第一个数字（含小数）。
  static String? _extractNumber(String tail) {
    final m = RegExp(r'\d+(?:\.\d+)?').firstMatch(tail);
    if (m == null) return null;
    var raw = m.group(0)!;
    // "10 320.5" 这种千分位口述：若紧跟空格+3位数字，尝试拼接
    const int limit = 40;
    final window = tail.substring(0, tail.length < limit ? tail.length : limit);
    final spaced = RegExp(r'(\d+)\s+(\d{3}(?:\.\d+)?)').firstMatch(window);
    if (spaced != null && spaced.group(1) == raw) {
      raw = '${spaced.group(1)}${spaced.group(2)}';
    }
    return raw;
  }
}
