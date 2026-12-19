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

  init(id: String = UUID().uuidString, name: String, date: Date,
       startMinutes: Int, endMinutes: Int, recordedMinutes: Int) {
    self.id = id
    self.name = name
    self.date = date
    self.startMinutes = startMinutes
    self.endMinutes = endMinutes
    self.recordedMinutes = recordedMinutes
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

/// 工时数据的持久化仓库（UserDefaults，tw.v3 前缀）。
final class WorkStore: ObservableObject {
  static let shared = WorkStore()

  @Published var shifts: [ShiftRecord] = []
  @Published var wages: [String: Double] = [:]
  @Published var reportValues: [String: String] = [:]
  @Published var storeName: String = ""

  private let shiftsKey = "work_shifts"
  private let wagesKey = "work_wages"
  private let reportKey = "work_report_values"
  private let storeKey = "work_store_name"

  private init() {
    shifts = Store.shared.json([ShiftRecord].self, shiftsKey) ?? []
    wages = Store.shared.json([String: Double].self, wagesKey) ?? [:]
    reportValues = Store.shared.json([String: String].self, reportKey) ?? [:]
    storeName = Store.shared.string(storeKey) ?? ""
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
