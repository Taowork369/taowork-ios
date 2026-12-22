import Foundation

// ============================================================================
// 真实热播榜（Netflix 风格 "Trending Now" 行）
//
// 设计原则（对齐 Netflix Tech Blog "What's trending on Netflix"）：
// - 热播榜必须来自**真实外部榜单数据**，不靠本地信号猜测（用户硬要求）。
// - 数据源：豆瓣 movie.douban.com 的 search_subjects（热门电影 / 热门剧集），
//   返回真实「热门」排序 + 评分 + 高清封面；这是社区公开接口，带 UA/Referer 限速使用。
// - 用真实榜单片名去**本地片库**匹配，匹配到的作品按榜单名次排序展示；
//   这样热播行里点进去播放的仍是用户自己导入的源（App 不内置资源）。
// - 缓存 6 小时落 UserDefaults：冷启动秒显缓存，后台静默刷新；失败降级到缓存，
//   绝不因为热榜接口慢/挂而阻塞首页（避免复现多源重载卡死）。
// - 全异步、低优先级，不参与 TV 源重载管线。
// ============================================================================

/// 榜单里的一部作品（真实热榜条目 + 匹配到的本地影片 id）。
struct HotTitle: Codable, Hashable, Identifiable {
  let name: String
  let rating: String
  let cover: String
  /// 本地片库命中的 VodItem.id（空 = 榜单有但用户片库暂无该片）。
  var localID: String
  /// 榜单名次（越小越热）。
  let rank: Int
  /// Identifiable：榜单名 + 名次唯一，避免同名不同片冲突。
  var id: String { "\(rank)-\(name)" }
}

final class HotRankingService: ObservableObject {
  static let shared = HotRankingService()

  private let cacheKey = "hot.ranking.cache"
  private let timeKey = "hot.ranking.updatedAt"
  private let ttl: TimeInterval = 6 * 3600
  private let lock = NSLock()

  @Published private(set) var titles: [HotTitle] = []
  private var inFlight = false

  private init() {
    titles = loadCache()
  }

  /// 缓存是否新鲜。
  private var cacheFresh: Bool {
    let at = UserDefaults.standard.double(forKey: timeKey)
    return at > 0 && Date().timeIntervalSince1970 - at < ttl
  }

  /// 请求真实热榜并与本地片库匹配。force=true 忽略缓存新鲜度。
  /// 调用方在主线程传入片库快照（避免后台线程读取正在变化的 @Published 数组）；
  /// 匹配全程后台执行，主线程只做最终赋值；失败/无网时保留旧缓存。
  func refresh(force: Bool = false, localItems: () -> [VodItem]) {
    let items = localItems()
    lock.lock()
    if inFlight { lock.unlock(); return }
    inFlight = true
    lock.unlock()

    if !force, cacheFresh, !titles.isEmpty {
      lock.lock(); inFlight = false; lock.unlock()
      return
    }

    let groups: [(type: String, tag: String)] = [
      ("movie", "热门"), ("tv", "热门")
    ]
    let group = DispatchGroup()
    let resultLock = NSLock()
    struct RawEntry { let name: String; let rating: String; let cover: String; let order: Int }
    var collected: [RawEntry] = []

    for (idx, g) in groups.enumerated() {
      group.enter()
      let url = "https://movie.douban.com/j/search_subjects?type=\(g.type)&tag=\(Self.urlEncode(g.tag))&sort=recommend&page_limit=20&page_start=0"
      NetworkClient.shared.fetchData(
        url, cacheKey: "hot|douban|\(g.type)", ttl: ttl,
        priority: .background, timeout: 8, retries: 0
      ) { data in
        defer { group.leave() }
        guard let data,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let subjects = obj["subjects"] as? [[String: Any]] else { return }
        for (i, s) in subjects.enumerated() {
          let name = (s["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
          guard !name.isEmpty else { continue }
          let rating = s["rate"] as? String ?? ""
          let cover = s["cover"] as? String ?? ""
          resultLock.lock()
          collected.append(RawEntry(name: name, rating: rating, cover: cover, order: idx * 100 + i))
          resultLock.unlock()
        }
      }
    }

    group.notify(queue: .global(qos: .utility)) { [weak self] in
      guard let self else { return }
      let ranked = collected
        .sorted { $0.order < $1.order }
        .map { entry -> HotTitle in
          let matched = Self.match(entry.name, in: items)
          return HotTitle(name: entry.name, rating: entry.rating, cover: entry.cover,
                          localID: matched?.id ?? "", rank: entry.order)
        }
      // 只保留本地片库命中的作品（热播行必须可点可播），并重排连续名次。
      let matched = ranked.filter { !$0.localID.isEmpty }
      let playable = matched.enumerated().map { offset, item -> HotTitle in
        HotTitle(name: item.name, rating: item.rating, cover: item.cover,
                 localID: item.localID, rank: offset)
      }
      DispatchQueue.main.async {
        self.lock.lock(); self.inFlight = false; self.lock.unlock()
        if !playable.isEmpty {
          self.titles = playable
          self.saveCache(playable)
        }
        // 拉取失败或无匹配时保留旧缓存，不清空、不报错打扰用户。
      }
    }
  }

  /// 片名归一化匹配：去空格/标点/「第X季」/大小写，本地与榜单双向包含。
  private static func match(_ title: String, in items: [VodItem]) -> VodItem? {
    let key = normalize(title)
    guard !key.isEmpty else { return nil }
    // 精确优先。
    if let exact = items.first(where: { normalize($0.name) == key }) { return exact }
    // 榜单片名是本地片名子串（如榜单"庆余年" vs 本地"庆余年 第一季"）。
    if let contained = items.first(where: { normalize($0.name).contains(key) || key.contains(normalize($0.name)) }) {
      return contained
    }
    return nil
  }

  private static func normalize(_ s: String) -> String {
    var out = ""
    for ch in s.lowercased() {
      if ch.isLetter || ch.isNumber || ch.unicodeScalars.first?.value ?? 0 >= 0x4E00 {
        out.append(ch)
      }
    }
    // 去掉常见的季/部后缀词，提升匹配率。
    for suffix in ["第一季", "第二季", "第三季", "第1季", "第2季", "第3季", "season1", "season2"] {
      if out.hasSuffix(suffix) { out.removeLast(suffix.count) }
    }
    return out
  }

  private static func urlEncode(_ s: String) -> String {
    s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
  }

  private func loadCache() -> [HotTitle] {
    guard let data = UserDefaults.standard.data(forKey: cacheKey),
          let list = try? JSONDecoder().decode([HotTitle].self, from: data) else { return [] }
    return list
  }

  private func saveCache(_ list: [HotTitle]) {
    guard let data = try? JSONEncoder().encode(list) else { return }
    let defaults = UserDefaults.standard
    defaults.set(data, forKey: cacheKey)
    defaults.set(Date().timeIntervalSince1970, forKey: timeKey)
  }
}
