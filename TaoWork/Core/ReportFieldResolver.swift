import Foundation

/// 报数字段白名单 + 标签/别名归一（对齐 V2 control_server 的 report.fill 语义）。
/// XiaoDouCommand 与 XiaoDouRouter 共用同一份定义，避免两处白名单再次漂移。
enum ReportFieldResolver {

  /// 默认字段（非 divider）+ bev1/bev2 + 自定义字段的 id / id1 / id2。
  static func allowedKeys(customFields: [ReportData.CustomField]) -> Set<String> {
    var set = Set(ReportData.defaultFields.filter { !$0.isDivider }.map { $0.id })
    set.insert("bev1")
    set.insert("bev2")
    for field in customFields {
      set.insert(field.id)
      set.insert(field.id + "1")
      set.insert(field.id + "2")
    }
    return set
  }

  /// V2 报表别名表：key / label / 常见大小写与下划线写法。
  private static var defaultAliases: [String: [(String, String)]] {
    [
      "comps": [("comps%", "comps")],
      "posAdt": [("pos_adt", "posAdt"), ("posadt", "posAdt")],
      "mopAdt": [("mop_adt", "mopAdt"), ("mopadt", "mopAdt")],
      "sr": [("sr", "sr")],
      "foodUsd": [("food_usd", "foodUsd"), ("foodusd", "foodUsd")],
      "foodStore": [("food_store", "foodStore"), ("foodstore", "foodStore")],
      "mopScan": [("mop_scan", "mopScan"), ("mopscan", "mopScan")],
      "lto": [("lto", "lto")],
      "bev1": [("bev 数值1", "bev1"), ("bev1", "bev1")],
      "bev2": [("bev 数值2", "bev2"), ("bev2", "bev2")]
    ]
  }

  /// 把外部键归一到真实字段 key；大小写与首尾空白不敏感。
  static func canonicalKey(_ raw: String, customFields: [ReportData.CustomField]) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return raw }
    let lowered = trimmed.lowercased()
    if allowedKeys(customFields: customFields).contains(trimmed) { return trimmed }

    var table: [String: String] = [:]
    func add(_ alias: String, _ key: String) {
      let value = alias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      if !value.isEmpty { table[value] = key }
    }

    for field in ReportData.defaultFields where !field.isDivider {
      add(field.id, field.id)
      add(field.label, field.id)
      for (alias, key) in defaultAliases[field.id] ?? [] { add(alias, key) }
    }
    for field in customFields {
      add(field.id, field.id)
      add(field.id + "1", field.id + "1")
      add(field.id + "2", field.id + "2")
      let label = field.label.trimmingCharacters(in: .whitespacesAndNewlines)
      if !label.isEmpty {
        if field.rule == "ratio" {
          add(label + "1", field.id + "1")
          add(label + "2", field.id + "2")
        } else {
          add(label, field.id)
        }
      }
    }
    return table[lowered] ?? raw
  }

  /// 归一结果 + 未识别键（保持原文，交给调用方 fail，不写入任何值）。
  static func normalize(
    _ incoming: [String: Any],
    customFields: [ReportData.CustomField]
  ) -> (values: [String: Any], unknown: [String]) {
    let allowed = allowedKeys(customFields: customFields)
    var values: [String: Any] = [:]
    var unknown: [String] = []
    for (key, value) in incoming {
      let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { continue }
      let resolved = canonicalKey(trimmed, customFields: customFields)
      guard allowed.contains(resolved) else {
        unknown.append(trimmed)
        continue
      }
      values[resolved] = value
    }
    return (values, unknown.sorted())
  }
}
