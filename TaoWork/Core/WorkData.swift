import Foundation

// MARK: - 报数（对齐 v2 report_logic.dart 的计算规则）

/// 报数的一个字段配置。rule: direct 直接填 / percent 加 % / base 除以基数×1000 / ratio 两数相除。
struct ReportField: Identifiable, Codable, Hashable {
  let id: String
  let label: String
  let placeholder: String
  let suffix: String
  let rule: String      // direct / percent / base / ratio
  let base: String      // base 规则时的基数字段 id
  let isDivider: Bool

  init(id: String = "", label: String = "", placeholder: String = "",
       suffix: String = "", rule: String = "direct", base: String = "adt",
       isDivider: Bool = false) {
    self.id = id
    self.label = label
    self.placeholder = placeholder
    self.suffix = suffix
    self.rule = rule
    self.base = base
    self.isDivider = isDivider
  }
}

enum ReportData {
  /// 默认字段顺序，与 v2 lineOrder 一致（含一条分隔线）。
  static let defaultFields: [ReportField] = [
    ReportField(id: "comps", label: "Comps", placeholder: "如 30", suffix: "%"),
    ReportField(id: "fp", label: "FP", placeholder: "如 45", suffix: "%"),
    ReportField(id: "sales", label: "Sales", placeholder: "如 10320.5"),
    ReportField(id: "adt", label: "ADT", placeholder: "如 233"),
    ReportField(id: "at", label: "AT", placeholder: "如 44.29"),
    ReportField(id: "posAdt", label: "POS ADT", placeholder: "如 96"),
    ReportField(id: "mopAdt", label: "MOP ADT", placeholder: "如 51"),
    ReportField(isDivider: true),
    ReportField(id: "sr", label: "SR usd/upt", placeholder: "手填 22", rule: "base", base: "adt"),
    ReportField(id: "foodUsd", label: "Food USD/upt", placeholder: "手填 45", rule: "base", base: "adt"),
    ReportField(id: "foodStore", label: "Food in store upt", placeholder: "手填 8", rule: "base", base: "posAdt"),
    ReportField(id: "mer", label: "MER", placeholder: "如 2"),
    ReportField(id: "bevApu", label: "Bev apu", placeholder: "两数相除", rule: "ratio"),
    ReportField(id: "cupMix", label: "升杯/加类", placeholder: "可留空"),
    ReportField(id: "mopScan", label: "Mop 扫码率", placeholder: "如 72", suffix: "%"),
    ReportField(id: "ext", label: "延伸服务", placeholder: "如 9"),
    ReportField(id: "lto", label: "lto", placeholder: "如 49"),
  ]

  static let divider = "…………………………………………"

  static func number(_ s: String) -> Double? {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return nil }
    return Double(t)
  }

  /// base 规则：manual ÷ base × 1000（v2 computeValue）。
  static func baseValue(_ manual: String, _ base: String) -> String {
    guard let m = number(manual) else { return "" }
    guard let b = number(base), b != 0 else { return manual + "/" }
    return "\(manual)/\(Int((m / b * 1000).rounded()))"
  }

  /// ratio 规则：bev1 ÷ bev2，保留 2 位（v2 computeRatio）。
  static func ratio(_ a: String, _ b: String) -> String {
    guard let x = number(a), let y = number(b), y != 0 else { return "" }
    return String(format: "%.2f", x / y)
  }

  /// 计算某字段的展示值。
  static func display(_ field: ReportField, values: [String: String]) -> String {
    if field.isDivider { return "" }
    let raw = values[field.id] ?? ""
    switch field.rule {
    case "base":
      return baseValue(raw, values[field.base] ?? "")
    case "ratio":
      return ratio(values["bev1"] ?? "", values["bev2"] ?? "")
    case "percent":
      return raw.isEmpty ? "" : (raw.hasSuffix("%") ? raw : raw + "%")
    default:
      // v2 applySuffix：static 字段的 suffix（如 comps/fp/mopScan 的 %）必须自动补上。
      // 之前遗漏导致这些字段复制出去没有 %，报数内容不对。
      guard !raw.isEmpty, !field.suffix.isEmpty else { return raw }
      return raw.hasSuffix(field.suffix) ? raw : raw + field.suffix
    }
  }

  /// 生成可复制的报数文本（对齐 v2 buildText 的对齐格式）。
  static func buildText(store: String, fields: [ReportField], values: [String: String]) -> String {
    var rows: [(label: String, value: String)] = []
    for f in fields where !f.isDivider {
      rows.append((f.label, display(f, values: values)))
    }
    let labelWidth = rows.map { $0.label.count + 1 }.max() ?? 0
    let valueWidth = rows.map { $0.value.count }.max() ?? 0
    var lines: [String] = ["门店：\(store)"]
    for f in fields {
      if f.isDivider {
        lines.append(divider)
        continue
      }
      let body = padRight(f.label + "：", labelWidth) + padLeft(display(f, values: values), valueWidth)
      lines.append(body)
    }
    return lines.joined(separator: "\n")
  }

  private static func padRight(_ s: String, _ width: Int) -> String {
    s + String(repeating: " ", count: max(0, width - s.count))
  }
  private static func padLeft(_ s: String, _ width: Int) -> String {
    String(repeating: " ", count: max(0, width - s.count)) + s
  }

  // MARK: - v2 完整功能补充

  /// emoji 池（对齐 v2 emojiPool）。
  static let emojiPool: [String] = [
    "💪", "🔥", "🌟", "🚀", "👍", "🎯", "💯", "🏆", "🥇", "🍀",
    "🙌", "😊", "💫", "🌈", "👏", "🎉", "🌻", "🥳", "💐", "🎈",
    "🍭", "🐯", "🦁", "🐬", "🌸", "🎵", "🔆", "🎊",
  ]

  /// 为每个字段分配一个 emoji（可复现：固定字段按序，不随机抖动）。
  static func emojis(for fields: [ReportField]) -> [String: String] {
    var map: [String: String] = [:]
    var k = 0
    for f in fields where !f.isDivider {
      map[f.id] = emojiPool[k % emojiPool.count]
      k += 1
    }
    return map
  }

  /// 自定义类目：支持 4 种规则（对齐 v2 CustomField）。
  struct CustomField: Identifiable, Codable, Hashable {
    var id: String
    var label: String
    var rule: String   // direct / percent / base / ratio
    var base: String   // base 规则的基数字段
    init(id: String = "", label: String = "", rule: String = "direct", base: String = "adt") {
      self.id = id.isEmpty ? "c_\(UUID().uuidString.prefix(8))" : id
      self.label = label
      self.rule = rule
      self.base = base
    }
    static let rules: [(key: String, name: String)] = [
      ("direct", "直接填写"), ("percent", "自动加%"),
      ("base", "÷基数×1000"), ("ratio", "两数相除"),
    ]
    static let baseIDs = ["comps", "fp", "sales", "adt", "at", "posAdt", "mopAdt",
                          "mer", "cupMix", "mopScan", "ext", "lto"]
  }

  /// 自定义类目的展示值（对齐 v2 customValue）。
  static func customValue(_ field: CustomField, values: [String: String]) -> String {
    let raw = values[field.id] ?? ""
    switch field.rule {
    case "ratio": return ratio(values[field.id + "1"] ?? "", values[field.id + "2"] ?? "")
    case "base":  return baseValue(raw, values[field.base] ?? "")
    case "percent": return raw.isEmpty ? "" : (raw.hasSuffix("%") ? raw : raw + "%")
    default: return raw
    }
  }

  /// 生成含 emoji + 全角对齐的报数文本（对齐 v2 buildLines/buildText）。
  static func buildTextWithEmoji(store: String, fields: [ReportField], custom: [CustomField],
                                 values: [String: String], showEmoji: Bool) -> String {
    struct Row { let key: String; let label: String; let value: String; let divider: Bool }
    var rows: [Row] = []
    for f in fields {
      if f.isDivider { rows.append(Row(key: "divider", label: "", value: "", divider: true)); continue }
      rows.append(Row(key: f.id, label: f.label, value: display(f, values: values), divider: false))
    }
    let visibleCustom = custom.filter { !$0.label.trimmingCharacters(in: .whitespaces).isEmpty }
    if !visibleCustom.isEmpty {
      rows.append(Row(key: "custom-divider", label: "", value: "", divider: true))
      for c in visibleCustom {
        rows.append(Row(key: c.id, label: c.label, value: customValue(c, values: values), divider: false))
      }
    }
    let emojiMap = emojis(for: fields + custom.map { ReportField(id: $0.id, label: $0.label, rule: $0.rule, base: $0.base) })
    let fieldsOnly = rows.filter { !$0.divider }
    let labelWidth = fieldsOnly.map { displayWidth($0.label + "：") + 1 }.max() ?? 0
    let valueWidth = fieldsOnly.map { displayWidth($0.value) }.max() ?? 0

    var lines: [String] = ["门店：\(store)"]
    for r in rows {
      if r.divider { lines.append(divider); continue }
      let body = padFullRight(r.label + "：", labelWidth) + padFullLeft(r.value, valueWidth)
      lines.append(showEmoji ? "\(emojiMap[r.key] ?? "✨") \(body)" : body)
    }
    return lines.joined(separator: "\n")
  }

  /// 快速摘要（对齐 v2 _copyQuickSummary）：门店 + 日期 + 关键指标。
  static func quickSummary(store: String, values: [String: String], now: Date) -> String {
    func val(_ key: String) -> String {
      let t = (values[key] ?? "").trimmingCharacters(in: .whitespaces)
      return t.isEmpty ? "—" : t
    }
    let cal = Calendar.current
    let date = String(format: "%d月%d日 %02d:%02d",
                      cal.component(.month, from: now), cal.component(.day, from: now),
                      cal.component(.hour, from: now), cal.component(.minute, from: now))
    let storePart = store.trimmingCharacters(in: .whitespaces).isEmpty ? "" : store.trimmingCharacters(in: .whitespaces) + " · "
    return "\(storePart)\(date)\nSales \(val("sales"))  ADT \(val("adt"))  AT \(val("at"))\nfood \(val("foodStore"))  sr \(val("sr"))"
  }

  /// 全角字符按 2 列宽计算（对齐 v2 displayWidth）。
  private static func displayWidth(_ s: String) -> Int {
    s.unicodeScalars.reduce(0) { $0 + ($1.value > 0x2e80 ? 2 : 1) }
  }
  private static func padFullRight(_ s: String, _ width: Int) -> String {
    let gap = width - displayWidth(s)
    if gap <= 0 { return s }
    return s + String(repeating: "\u{3000}", count: gap / 2) + String(repeating: " ", count: gap % 2)
  }
  private static func padFullLeft(_ s: String, _ width: Int) -> String {
    let gap = width - displayWidth(s)
    if gap <= 0 { return s }
    return String(repeating: " ", count: gap % 2) + String(repeating: "\u{3000}", count: gap / 2) + s
  }
}

/// 报数历史/草稿条目（对齐 v2 ReportEntry）。
struct ReportEntry: Identifiable, Codable, Hashable {
  var id: String
  var createdAt: Date
  var values: [String: String]
  var store: String
  init(id: String = UUID().uuidString, createdAt: Date = Date(),
       values: [String: String], store: String = "") {
    self.id = id
    self.createdAt = createdAt
    self.values = values
    self.store = store
  }
}

// MARK: - 工时 / 排班（对齐 v2 schedule_logic.dart / wage_logic.dart）

/// 一条班次记录。
struct ShiftRecord: Identifiable, Codable, Hashable {
  var id: String
  var name: String
  var date: Date
  var startMinutes: Int
  var endMinutes: Int
  var recordedMinutes: Int
  /// 岗位角色：SM / BA / SS / 空（用于分组与着色，对齐 v2 ShiftRecord.role）。
  var role: String
  /// 员工编号（导入时的身份锚点，对齐 v2 staffId）。
  var staffId: String

  init(id: String = UUID().uuidString, name: String, date: Date,
       startMinutes: Int, endMinutes: Int, recordedMinutes: Int,
       role: String = "", staffId: String = "") {
    self.id = id
    self.name = name
    self.date = date
    self.startMinutes = startMinutes
    self.endMinutes = endMinutes
    self.recordedMinutes = recordedMinutes
    self.role = role.uppercased()
    self.staffId = staffId
  }

  enum CodingKeys: String, CodingKey {
    case id, name, date, startMinutes, endMinutes, recordedMinutes, role, staffId
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
    name = try c.decode(String.self, forKey: .name)
    date = try c.decode(Date.self, forKey: .date)
    startMinutes = try c.decode(Int.self, forKey: .startMinutes)
    endMinutes = try c.decode(Int.self, forKey: .endMinutes)
    recordedMinutes = try c.decodeIfPresent(Int.self, forKey: .recordedMinutes) ?? 0
    role = try c.decodeIfPresent(String.self, forKey: .role) ?? ""
    staffId = try c.decodeIfPresent(String.self, forKey: .staffId) ?? ""
  }

  /// 实际时长（跨 midnight 自动 +1440）。
  var actualMinutes: Int {
    var e = endMinutes
    if e <= startMinutes { e += 1440 }
    return max(0, e - startMinutes)
  }

  /// 休息时间：实际 − 记录 + 每满 4 小时补 10 分钟（v2 硬规则）。
  /// 钳制到 0...actualMinutes，保证 effectiveMinutes 落在 0...actualMinutes（A6）。
  var restMinutes: Int {
    guard actualMinutes > 0 else { return 0 }
    let raw = actualMinutes - recordedMinutes + (actualMinutes / 240) * 10
    return max(0, min(actualMinutes, raw))
  }

  /// 有效工时 = 实际 − 休息。
  var effectiveMinutes: Int { actualMinutes - restMinutes }
}

enum WorkMath {
  static func toMinutes(_ text: String) -> Int? {
    let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
    guard parts.count == 2,
          let h = Int(parts[0]), let m = Int(parts[1]),
          h >= 0, h <= 24, m >= 0, m <= 59 else { return nil }
    return h * 60 + m
  }

  static func timeText(_ minutes: Int) -> String {
    let m = ((minutes % 1440) + 1440) % 1440
    return String(format: "%02d:%02d", m / 60, m % 60)
  }

  static func hoursText(_ minutes: Int) -> String {
    let h = Double(minutes) / 60.0
    return h == h.rounded() ? "\(Int(h))h" : String(format: "%.1fh", h)
  }

  static func money(_ value: Double) -> String {
    String(format: "¥%.2f", value)
  }

  /// 按班次数组汇总（A1）：有效工时、休息、薪资。纯函数，不依赖任何全局状态。
  /// 供周期统计使用，保证「总工时」「每人行」「合计」口径一致。
  /// - shifts: 周期内的班次（已过滤）
  /// - wages: 姓名 → 时薪
  static func summarize(_ shifts: [ShiftRecord], wages: [String: Double]) -> (minutes: Int, rest: Int, salary: Double) {
    let minutes = shifts.reduce(0) { $0 + $1.effectiveMinutes }
    let rest = shifts.reduce(0) { $0 + $1.restMinutes }
    var salary = 0.0
    for name in Set(shifts.map { $0.name }) {
      let personMinutes = shifts.filter { $0.name == name }.reduce(0) { $0 + $1.effectiveMinutes }
      salary += Double(personMinutes) / 60.0 * (wages[name] ?? 0)
    }
    return (minutes, rest, salary)
  }
}

/// 班次增强逻辑（对齐 v2 schedule_logic.dart / shift_actions.dart）。
enum WorkLogic {
  /// 班次模板（可复用起止时间 + 角色）。
  struct Template: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var startMinutes: Int
    var endMinutes: Int
    var role: String
    init(id: String = UUID().uuidString, name: String, startMinutes: Int,
         endMinutes: Int, role: String = "") {
      self.id = id; self.name = name
      self.startMinutes = startMinutes; self.endMinutes = endMinutes
      self.role = role.uppercased()
    }
  }

  struct Conflict: Identifiable, Hashable {
    var id: String { "\(type)-\(withId)" }
    let type: String      // duplicate / overlap / short_gap
    let withId: String
    let message: String
  }

  static func dateKey(_ date: Date) -> String {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
    return f.string(from: date)
  }

  /// 检测同人同天的重复 / 重叠 / 间隔过短。
  static func conflicts(for candidate: ShiftRecord, in all: [ShiftRecord],
                        excludeId: String? = nil) -> [Conflict] {
    let sameDay = all.filter { s in
      if let ex = excludeId, s.id == ex { return false }
      return s.name.trimmingCharacters(in: .whitespaces) == candidate.name.trimmingCharacters(in: .whitespaces)
        && dateKey(s.date) == dateKey(candidate.date)
    }
    var out: [Conflict] = []
    for s in sameDay {
      if s.startMinutes == candidate.startMinutes && s.endMinutes == candidate.endMinutes {
        out.append(Conflict(type: "duplicate", withId: s.id,
                            message: "与 \(s.name) \(timeRange(s)) 完全重复"))
        continue
      }
      let cs = candidate.startMinutes
      let ce = candidate.endMinutes <= cs ? candidate.endMinutes + 1440 : candidate.endMinutes
      let ss = s.startMinutes
      let se = s.endMinutes <= ss ? s.endMinutes + 1440 : s.endMinutes
      if cs < se && ss < ce {
        out.append(Conflict(type: "overlap", withId: s.id,
                            message: "与 \(s.name) \(timeRange(s)) 时间重叠"))
      } else {
        let gap = ss >= ce ? ss - ce : cs - se
        if gap > 0 && gap < 30 {
          out.append(Conflict(type: "short_gap", withId: s.id,
                              message: "与上一班次仅间隔 \(gap) 分钟（建议 ≥30）"))
        }
      }
    }
    return out
  }

  private static func timeRange(_ s: ShiftRecord) -> String {
    "\(WorkMath.timeText(s.startMinutes))–\(WorkMath.timeText(s.endMinutes))"
  }

  /// 半月周期 key（每月 1-15 / 16-31，对齐 v2 periodKey）。
  static func periodKey(_ date: Date) -> String {
    let cal = Calendar.current
    let y = cal.component(.year, from: date)
    let m = cal.component(.month, from: date)
    let d = cal.component(.day, from: date)
    return String(format: "%04d-%02d-%02d", y, m, d >= 16 ? 16 : 1)
  }

  /// 班次文本导出（对齐 v2 exportText）。
  static func exportText(_ shifts: [ShiftRecord]) -> String {
    let f = DateFormatter(); f.dateFormat = "MM-dd"
    let sorted = shifts.sorted { ($0.date, $0.startMinutes) < ($1.date, $1.startMinutes) }
    var lines = ["班次汇总（共 \(shifts.count) 条）"]
    for s in sorted {
      let role = s.role.isEmpty ? "" : "[\(s.role)] "
      lines.append("\(f.string(from: s.date)) \(role)\(s.name) \(timeRange(s)) \(WorkMath.hoursText(s.effectiveMinutes)) 休\(WorkMath.hoursText(s.restMinutes))")
    }
    return lines.joined(separator: "\n")
  }

  /// 粘贴表格文本解析（对齐 v2 table_parser.parsePastedText 的核心能力）。
  /// 每行：首列姓名，后续列含时间段（09:00-18:00 / 9点-18点 / 09:00~18:00）；
  /// 首行若为日期表头（如 12/1 12/2）则按列取日期。
  static func parsePastedTable(_ text: String, year: Int? = nil) -> [ShiftRecord] {
    var found = false
    return parsePastedTable(text, year: year, dateHeaderFound: &found)
  }

  /// 带「是否定位到日期表头」回传的解析（A8）：导入时据此给出 toast 而非静默记成今天。
  static func parsePastedTable(_ text: String, year: Int? = nil,
                               dateHeaderFound: inout Bool) -> [ShiftRecord] {
    let normalized = normalizeTableText(text)
    let lines = normalized.components(separatedBy: .newlines).filter {
      !$0.trimmingCharacters(in: .whitespaces).isEmpty
    }
    guard !lines.isEmpty else { return [] }
    let cal = Calendar.current
    let y = year ?? cal.component(.year, from: Date())

    // 时间段正则（A8）：同时支持 9-18 / 9:00-18:00 / 9点-18点。
    // 分钟段（第 2、4 组）可选，分隔符 : . 点 可选。
    var timeRegex: NSRegularExpression?
    do {
      timeRegex = try NSRegularExpression(
        pattern: #"(\d{1,2})\s*(?:[:.:点]\s*(\d{1,2}))?\s*[-~至到—]\s*(\d{1,2})\s*(?:[:.:点]\s*(\d{1,2}))?"#)
    } catch { return [] }
    guard let regex = timeRegex else { return [] }

    // 日期表头：从首行提取所有 月/日 或 月.日（A8）
    var columnDates: [Date?] = []
    if let first = lines.first, extractDates(first, year: y).count >= 1 {
      columnDates = extractDates(first, year: y)
      dateHeaderFound = true
    } else {
      dateHeaderFound = false
    }

    var result: [ShiftRecord] = []
    for (li, line) in lines.enumerated() {
      if li == 0 && !columnDates.isEmpty { continue }  // 跳过表头行
      let cols = splitColumns(line)
      guard let firstCol = cols.first else { continue }
      let name = firstCol.trimmingCharacters(in: .whitespaces)
      // 跳过噪声行（姓名/合计/出勤等）
      if name.isEmpty || isNoiseName(name) { continue }
      var colIdx = 0
      for cell in cols.dropFirst() {
        let range = NSRange(cell.startIndex..., in: cell)
        let matches = regex.matches(in: cell, range: range)
        for m in matches {
          guard let g1 = Range(m.range(at: 1), in: cell),
                let g3 = Range(m.range(at: 3), in: cell) else { continue }
          let sh = Int(cell[g1]) ?? 0
          let eh = Int(cell[g3]) ?? 0
          let sm = m.range(at: 2).location != NSNotFound ? (Int(cell[Range(m.range(at: 2), in: cell)!]) ?? 0) : 0
          let em = m.range(at: 4).location != NSNotFound ? (Int(cell[Range(m.range(at: 4), in: cell)!]) ?? 0) : 0
          guard sh <= 24, eh <= 24, sm <= 59, em <= 59 else { continue }
          let startMin = sh * 60 + sm
          var endMin = eh * 60 + em
          if endMin <= startMin { endMin += 1440 }
          let date: Date
          if colIdx < columnDates.count, let d = columnDates[colIdx] {
            date = d
          } else {
            date = Date()
          }
          let recorded = max(0, endMin - startMin)
          result.append(ShiftRecord(name: name, date: date,
                                    startMinutes: startMin % 1440, endMinutes: endMin % 1440,
                                    recordedMinutes: recorded))
        }
        colIdx += 1
      }
    }
    return result
  }

  /// 全角转半角 + 统一分隔符。
  private static func normalizeTableText(_ text: String) -> String {
    var out = ""
    for scalar in text.unicodeScalars {
      let v = scalar.value
      if v >= 0xFF01 && v <= 0xFF5E {
        out.unicodeScalars.append(UnicodeScalar(v - 0xFEE0)!)
      } else if v == 0x3000 {
        out.append(" ")
      } else {
        out.unicodeScalars.append(scalar)
      }
    }
    return out.replacingOccurrences(of: "：", with: ":")
      .replacingOccurrences(of: "～", with: "~")
      .replacingOccurrences(of: "—", with: "-")
  }

  /// 按 Tab 或连续 2+ 空格分列（A8：保留空单元格占位，不压缩列索引）。
  private static func splitColumns(_ line: String) -> [String] {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    if trimmed.contains("\t") {
      // 不 filter 空串：空单元格必须占位，日期才能按原始列下标映射。
      return trimmed.components(separatedBy: "\t").map {
        $0.trimmingCharacters(in: .whitespaces)
      }
    }
    var parts: [String] = []
    var current = ""
    var spaceRun = 0
    for ch in trimmed {
      if ch == " " {
        spaceRun += 1
        if spaceRun >= 2 {
          if !current.isEmpty { parts.append(current); current = "" }
        } else {
          current.append(ch)
        }
      } else {
        spaceRun = 0
        current.append(ch)
      }
    }
    if !current.isEmpty { parts.append(current) }
    return parts
  }

  /// 从一行提取日期（M/D 或 M.D），返回与列对齐的数组。
  private static func extractDates(_ line: String, year: Int) -> [Date?] {
    var regex: NSRegularExpression?
    do { regex = try NSRegularExpression(pattern: #"(\d{1,2})\s*[/.\-]\s*(\d{1,2})"#) }
    catch { return [] }
    guard let r = regex else { return [] }
    var out: [Date?] = []
    let range = NSRange(line.startIndex..., in: line)
    for m in r.matches(in: line, range: range) {
      guard let g1 = Range(m.range(at: 1), in: line), let g2 = Range(m.range(at: 2), in: line),
            let mo = Int(line[g1]), let d = Int(line[g2]),
            mo >= 1, mo <= 12, d >= 1, d <= 31 else { continue }
      var comps = DateComponents(); comps.year = year; comps.month = mo; comps.day = d
      out.append(Calendar.current.date(from: comps))
    }
    return out
  }

  private static func isNoiseName(_ name: String) -> Bool {
    let noise = ["姓名", "员工", "店员", "合计", "总计", "出勤", "备注", "岗位", "工号", "日期",
                 "排班表", "人员", "序号", "班次", "时间", "小计", "店长", "主管", "星期",
                 "周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    return noise.contains(name) || name.count > 12
  }

  /// CSV 导出（对齐 v2 exportCsv）。
  static func exportCSV(_ shifts: [ShiftRecord]) -> String {
    var lines = ["日期,姓名,角色,开始,结束,记录工时,有效工时,休息"]
    for s in shifts.sorted(by: { ($0.date, $0.startMinutes) < ($1.date, $1.startMinutes) }) {
      let row = [dateKey(s.date), s.name, s.role,
                 WorkMath.timeText(s.startMinutes), WorkMath.timeText(s.endMinutes),
                 "\(s.recordedMinutes)", "\(s.effectiveMinutes)", "\(s.restMinutes)"]
      lines.append(row.joined(separator: ","))
    }
    return lines.joined(separator: "\n")
  }
}

/// 工时数据的持久化仓库（UserDefaults，tw.v3 前缀）。
final class WorkStore: ObservableObject {
  static let shared = WorkStore()

  @Published var shifts: [ShiftRecord] = []
  @Published var wages: [String: Double] = [:]
  @Published var reportValues: [String: String] = [:]
  @Published var storeName: String = ""
  @Published var customFields: [ReportData.CustomField] = []
  @Published var reportHistory: [ReportEntry] = []
  @Published var reportDrafts: [ReportEntry] = []
  @Published var templates: [WorkLogic.Template] = []
  /// 本人姓名（对齐 v2 AppState.myName，key = my_name），用于「当日视图 · 我的」。
  @Published var myName: String = ""

  /// 清空代次（仅内存态，不持久化）：每次 resetAll 递增。
  /// 持有 @State 镜像的页面（ReportView）据此判断数据已被清空，避免切后台写回旧值。
  @Published private(set) var resetEpoch: Int = 0

  /// 外部报数填充代次（G1）：小豆 report_fill 每次成功写入递增，
  /// ReportView 据此把 values/store/savedAt 从仓库同步到本地镜像，避免填充后页面不刷新。
  @Published private(set) var externalReportEpoch: Int = 0

  private let shiftsKey = "work_shifts"
  private let wagesKey = "work_wages"
  private let reportKey = "work_report_values"
  private let storeKey = "work_store_name"
  private let customKey = "work_report_custom"
  private let historyKey = "work_report_history"
  private let draftsKey = "work_report_drafts"
  private let templatesKey = "work_shift_templates"
  private let myNameKey = "my_name"

  private init() {
    shifts = Store.shared.json([ShiftRecord].self, shiftsKey) ?? []
    wages = Store.shared.json([String: Double].self, wagesKey) ?? [:]
    reportValues = Store.shared.json([String: String].self, reportKey) ?? [:]
    storeName = Store.shared.string(storeKey) ?? ""
    customFields = Store.shared.json([ReportData.CustomField].self, customKey) ?? []
    reportHistory = Store.shared.json([ReportEntry].self, historyKey) ?? []
    reportDrafts = Store.shared.json([ReportEntry].self, draftsKey) ?? []
    templates = Store.shared.json([WorkLogic.Template].self, templatesKey) ?? []
    myName = Store.shared.string(myNameKey) ?? ""
    if let t = Store.shared.double(reportSaveTimeKey) { saveReportAt = Date(timeIntervalSince1970: t) }
  }

  /// 一键清空：内存态全部置空，并删除全部持久化键。
  /// 与 Store.clearAll() 配合（后者删 tw.v3. 前缀键），确保清空后不会被
  /// ReportView 的 willResignActive 自动写回（豆包 P0-2「数据复活」）。
  func resetAll() {
    resetEpoch += 1
    shifts = []
    wages = [:]
    reportValues = [:]
    storeName = ""
    customFields = []
    reportHistory = []
    reportDrafts = []
    templates = []
    myName = ""
    // 先置 nil，避免 didSet 把时间再写回；随后单独删键。
    saveReportAt = nil
    let keys = [shiftsKey, wagesKey, reportKey, storeKey, customKey,
                historyKey, draftsKey, templatesKey, myNameKey, reportSaveTimeKey]
    for key in keys { Store.shared.remove(key) }
  }

  func addShift(_ s: ShiftRecord) {
    shifts.append(s)
    Store.shared.setJSON(shifts, shiftsKey)
  }
  func removeShift(_ id: String) {
    shifts.removeAll { $0.id == id }
    Store.shared.setJSON(shifts, shiftsKey)
  }
  func setMyName(_ value: String) {
    let v = value.trimmingCharacters(in: .whitespaces)
    guard v != myName else { return }
    myName = v
    Store.shared.setString(v, myNameKey)
  }

  func setWage(_ value: Double, for name: String) {
    var w = wages
    if value <= 0 { w.removeValue(forKey: name) } else { w[name] = value }
    wages = w
    Store.shared.setJSON(w, wagesKey)
  }
  func saveReport(values: [String: String], store: String) {
    reportValues = values
    storeName = store
    Store.shared.setJSON(values, reportKey)
    Store.shared.setString(store, storeKey)
    saveReportAt = Date()
  }

  /// 外部（小豆 report_fill）写入：保存一次并只递增一次代次（G1）。
  func applyExternalReport(values: [String: String], store: String) {
    saveReport(values: values, store: store)
    externalReportEpoch += 1
  }

  /// 自动暂存时间（对齐 v2 _lastSavedAt，概览卡显示"已自动保存 HH:mm"）。
  @Published var saveReportAt: Date? {
    didSet { if let d = saveReportAt { Store.shared.setDouble(d.timeIntervalSince1970, reportSaveTimeKey) } }
  }
  private let reportSaveTimeKey = "work_report_save_time"

  /// 自动暂存：编辑后立即落盘，切后台/重启不丢（对齐 v2 _scheduleAutoSave）。
  func autosave(values: [String: String], store: String) {
    saveReport(values: values, store: store)
  }

  // MARK: - 报数历史 / 草稿 / 自定义类目

  func saveCustomFields(_ fields: [ReportData.CustomField]) {
    customFields = fields
    Store.shared.setJSON(fields, customKey)
  }

  func saveHistory(_ entry: ReportEntry) {
    var list = reportHistory
    list.insert(entry, at: 0)
    reportHistory = Array(list.prefix(200))
    Store.shared.setJSON(reportHistory, historyKey)
  }

  func deleteHistory(_ id: String) {
    reportHistory.removeAll { $0.id == id }
    Store.shared.setJSON(reportHistory, historyKey)
  }

  func saveDraft(_ entry: ReportEntry) {
    var list = reportDrafts
    list.insert(entry, at: 0)
    reportDrafts = Array(list.prefix(50))
    Store.shared.setJSON(reportDrafts, draftsKey)
  }

  func deleteDraft(_ id: String) {
    reportDrafts.removeAll { $0.id == id }
    Store.shared.setJSON(reportDrafts, draftsKey)
  }

  // MARK: - 班次模板

  func saveTemplate(_ tpl: WorkLogic.Template) {
    var list = templates
    if let idx = list.firstIndex(where: { $0.name == tpl.name }) {
      var t = tpl; t.id = list[idx].id; list[idx] = t
    } else {
      list.insert(tpl, at: 0)
    }
    templates = list
    Store.shared.setJSON(list, templatesKey)
  }

  func deleteTemplate(_ id: String) {
    templates.removeAll { $0.id == id }
    Store.shared.setJSON(templates, templatesKey)
  }

  func deleteTemplates(at offsets: IndexSet) {
    templates.remove(atOffsets: offsets)
    Store.shared.setJSON(templates, templatesKey)
  }

  /// 编辑班次（对齐 v2 _editShift）。
  func updateShift(_ s: ShiftRecord) {
    if let idx = shifts.firstIndex(where: { $0.id == s.id }) {
      shifts[idx] = s
      Store.shared.setJSON(shifts, shiftsKey)
    }
  }

  /// 重命名员工：同步该人所有班次 + 时薪键（对齐 v2 _renamePerson）。
  func renamePerson(from old: String, to new: String) {
    let trimmed = new.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty, trimmed != old else { return }
    var updated = shifts
    for i in updated.indices where updated[i].name == old {
      updated[i].name = trimmed
    }
    shifts = updated
    Store.shared.setJSON(shifts, shiftsKey)
    if let wage = wages[old] {
      var w = wages
      w.removeValue(forKey: old)
      w[trimmed] = wage
      wages = w
      Store.shared.setJSON(w, wagesKey)
    }
  }

  /// 合并导入班次：新记录分配唯一 id，同人同天同时间段去重（对齐 v2 _mergeImported）。
  func importShifts(_ incoming: [ShiftRecord]) -> (added: Int, merged: Int) {
    var list = shifts
    var added = 0, merged = 0
    for var s in incoming {
      if let idx = list.firstIndex(where: { existing in
        existing.name == s.name && WorkLogic.dateKey(existing.date) == WorkLogic.dateKey(s.date)
          && existing.startMinutes == s.startMinutes && existing.endMinutes == s.endMinutes
      }) {
        // 已存在：合并时保留原 id（不要整体替换，否则引用该 id 的 UI 状态会失效），
        // 并保留较完整的记录工时（recordedMinutes 更大者）。
        let original = list[idx]
        s.id = original.id
        if s.recordedMinutes < original.recordedMinutes { s.recordedMinutes = original.recordedMinutes }
        list[idx] = s
        merged += 1
      } else {
        s.id = UUID().uuidString
        list.append(s)
        added += 1
      }
    }
    shifts = list
    Store.shared.setJSON(shifts, shiftsKey)
    return (added, merged)
  }

  /// 按人汇总：有效工时、加权工资。
  func summary(for name: String) -> (minutes: Int, salary: Double, rest: Int) {
    let rows = shifts.filter { $0.name == name }
    let minutes = rows.reduce(0) { $0 + $1.effectiveMinutes }
    let rest = rows.reduce(0) { $0 + $1.restMinutes }
    let hourly = wages[name] ?? 0
    return (minutes, Double(minutes) / 60.0 * hourly, rest)
  }

  var allNames: [String] {
    Array(Set(shifts.map { $0.name })).sorted()
  }
}
