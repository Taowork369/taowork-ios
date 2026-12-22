import Foundation

/// 本地持久化封装。沿用 v2 的 UserDefaults 键名前缀，保证后续数据迁移能直接对齐。
/// v3 阶段页面尚未迁入，这里先提供类型安全的读写接口备用。
final class Store {
  static let shared = Store()
  private let defaults = UserDefaults.standard
  private let prefix = "tw.v3."

  func string(_ key: String) -> String? { defaults.string(forKey: prefix + key) }
  func setString(_ value: String, _ key: String) { defaults.set(value, forKey: prefix + key) }

  func bool(_ key: String, default: Bool = false) -> Bool {
    defaults.object(forKey: prefix + key) as? Bool ?? `default`
  }
  func setBool(_ value: Bool, _ key: String) { defaults.set(value, forKey: prefix + key) }

  func double(_ key: String) -> Double? { defaults.object(forKey: prefix + key) as? Double }
  func setDouble(_ value: Double, _ key: String) { defaults.set(value, forKey: prefix + key) }

  func json<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
    guard let data = defaults.data(forKey: prefix + key) else { return nil }
    return try? JSONDecoder().decode(type, from: data)
  }
  func setJSON<T: Encodable>(_ value: T, _ key: String) {
    guard let data = try? JSONEncoder().encode(value) else { return }
    defaults.set(data, forKey: prefix + key)
  }

  func remove(_ key: String) { defaults.removeObject(forKey: prefix + key) }

  /// 一键清空：只清 v3 前缀的键，不误伤系统设置。
  func clearAll() {
    let keys = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) }
    for key in keys { defaults.removeObject(forKey: key) }
  }

  private init() {}
}
