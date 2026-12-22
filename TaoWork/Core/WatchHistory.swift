import Foundation

/// 一条观看历史。字段从 VodItem 精简而来，避免整包持久化体积过大。
struct HistoryEntry: Identifiable, Codable, Hashable {
  let id: String
  let name: String
  let pic: String
  let category: String
  let remarks: String
  let watchedAt: Date
  /// 站点身份：历史直达详情时仍能把线路请求打到正确的源。
  var siteApi: String
  var siteName: String

  init(from item: VodItem) {
    self.id = item.id
    self.name = item.name
    self.pic = item.pic
    self.category = item.category
    self.remarks = item.remarks
    self.watchedAt = Date()
    self.siteApi = item.siteApi
    self.siteName = item.siteName
  }

  /// 兼容旧 watch_history：缺字段回退空。
  enum CodingKeys: String, CodingKey {
    case id, name, pic, category, remarks, watchedAt, siteApi, siteName
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    name = try c.decodeIfPresent(String.self, forKey: .name) ?? "未命名"
    pic = try c.decodeIfPresent(String.self, forKey: .pic) ?? ""
    category = try c.decodeIfPresent(String.self, forKey: .category) ?? ""
    remarks = try c.decodeIfPresent(String.self, forKey: .remarks) ?? ""
    watchedAt = try c.decodeIfPresent(Date.self, forKey: .watchedAt) ?? Date()
    siteApi = try c.decodeIfPresent(String.self, forKey: .siteApi) ?? ""
    siteName = try c.decodeIfPresent(String.self, forKey: .siteName) ?? ""
  }

  /// 还原成列表 / 详情页需要的 VodItem（历史记录只精简了存储字段）。
  func toVodItem() -> VodItem {
    VodItem(
      id: id, name: name, pic: pic, remarks: remarks,
      category: category, year: "", area: "", tag: "",
      siteApi: siteApi, siteName: siteName
    )
  }
}

/// 观看历史仓库：播放时记录，首页「观看历史」板块读取。
/// 按 id 去重、最近观看置顶，最多保留 30 条，落在 Store（tw.v3 前缀）里，
/// 一键清空数据时会被一并清掉。
final class WatchHistory: ObservableObject {
  static let shared = WatchHistory()

  @Published private(set) var entries: [HistoryEntry] = []
  private let key = "watch_history"
  private let limit = 30

  private init() {
    entries = Store.shared.json([HistoryEntry].self, key) ?? []
  }

  /// 播放某部影片后记录：去重并置顶。
  func record(_ item: VodItem) {
    var kept = entries.filter { $0.id != item.id }
    kept.insert(HistoryEntry(from: item), at: 0)
    if kept.count > limit { kept = Array(kept.prefix(limit)) }
    entries = kept
    persist()
  }

  /// 清空全部观看历史。
  func clear() {
    entries = []
    Store.shared.remove(key)
  }

  private func persist() {
    Store.shared.setJSON(entries, key)
  }
}
