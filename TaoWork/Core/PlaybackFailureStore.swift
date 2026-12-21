import Foundation

/// 播放失败记忆：按「播放 URL」记录失败次数与最近失败时间，避免坏线路反复被点到。
///
/// 设计原则：
/// - 不硬删除源：源会恢复，永久屏蔽太绝对；改为「降权 + 标注」，成功播放即清除记录。
/// - 时间衰减：超过 24h 的失败记录自动失效，给源一次重新证明自己的机会。
/// - 次数分级：连续失败越多，降权越靠后；成功一次即清零。
/// - 纯 UserDefaults 持久化，零新依赖；写入走后台，读取同步快路径。
final class PlaybackFailureStore {
  static let shared = PlaybackFailureStore()

  private struct Entry: Codable {
    var count: Int
    var lastFailure: TimeInterval
  }

  private let storageKey = "playback.failure.registry"
  private let queue = DispatchQueue(label: "tw.playback.failure", qos: .utility)
  private let lock = NSLock()
  private var entries: [String: Entry] = [:]
  /// 失败记录有效期：24 小时后衰减清零，允许源重试。
  private let ttl: TimeInterval = 24 * 3600

  private init() {
    if let raw = UserDefaults.standard.string(forKey: storageKey),
       let data = raw.data(using: .utf8),
       let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) {
      let now = Date().timeIntervalSince1970
      entries = decoded.filter { now - $0.value.lastFailure < ttl }
    }
  }

  /// 记录一次播放失败（AVPlayerItem.status == .failed）。
  func record(url: String) {
    guard !url.isEmpty else { return }
    lock.lock()
    var entry = entries[url] ?? Entry(count: 0, lastFailure: 0)
    entry.count += 1
    entry.lastFailure = Date().timeIntervalSince1970
    entries[url] = entry
    let snapshot = entries
    lock.unlock()
    persist(snapshot)
  }

  /// 播放成功：清除该 URL 的失败记录（源恢复了）。
  func clear(url: String) {
    guard !url.isEmpty else { return }
    lock.lock()
    let removed = entries.removeValue(forKey: url) != nil
    let snapshot = entries
    lock.unlock()
    if removed { persist(snapshot) }
  }

  /// 该 URL 当前是否处于失败降权状态。
  func isFailing(_ url: String) -> Bool {
    guard !url.isEmpty else { return false }
    lock.lock(); defer { lock.unlock() }
    guard let entry = entries[url] else { return false }
    return Date().timeIntervalSince1970 - entry.lastFailure < ttl
  }

  /// 失败权重（越大越靠后）。用于线路排序：0 = 从未失败。
  func weight(_ url: String) -> Int {
    guard !url.isEmpty else { return 0 }
    lock.lock(); defer { lock.unlock() }
    guard let entry = entries[url], Date().timeIntervalSince1970 - entry.lastFailure < ttl else { return 0 }
    return entry.count
  }

  /// 在一组 URL 中挑出「未失败」的首选；全失败时返回 nil（调用方退回第一条）。
  func preferred(in urls: [String]) -> String? {
    urls.first { !isFailing($0) }
  }

  private func persist(_ snapshot: [String: Entry]) {
    queue.async {
      guard let data = try? JSONEncoder().encode(snapshot),
            let raw = String(data: data, encoding: .utf8) else { return }
      UserDefaults.standard.set(raw, forKey: self.storageKey)
    }
  }
}
