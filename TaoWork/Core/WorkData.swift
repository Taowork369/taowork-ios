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
      return raw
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
  var restMinutes: Int {
    guard actualMinutes > 0 else { return 0 }
    return actualMinutes - recordedMinutes + (actualMinutes / 240) * 10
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

  private let shiftsKey = "work_shifts"
  private let wagesKey = "work_wages"
  private let reportKey = "work_report_values"
  private let storeKey = "work_store_name"
  private let customKey = "work_report_custom"
  private let historyKey = "work_report_history"
  private let draftsKey = "work_report_drafts"
  private let templatesKey = "work_shift_templates"

  private init() {
    shifts = Store.shared.json([ShiftRecord].self, shiftsKey) ?? []
    wages = Store.shared.json([String: Double].self, wagesKey) ?? [:]
    reportValues = Store.shared.json([String: String].self, reportKey) ?? [:]
    storeName = Store.shared.string(storeKey) ?? ""
    customFields = Store.shared.json([ReportData.CustomField].self, customKey) ?? []
    reportHistory = Store.shared.json([ReportEntry].self, historyKey) ?? []
    reportDrafts = Store.shared.json([ReportEntry].self, draftsKey) ?? []
    templates = Store.shared.json([WorkLogic.Template].self, templatesKey) ?? []
  }

  func addShift(_ s: ShiftRecord) {
    shifts.append(s)
    Store.shared.setJSON(shifts, shiftsKey)
  }
  func removeShift(_ id: String) {
    shifts.removeAll { $0.id == id }
    Store.shared.setJSON(shifts, shiftsKey)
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
