import Foundation

/// 一条收藏影片。与 WatchHistory 同构，持久化完整封面、名称与站点身份：
/// 首页「喜欢」卡片与喜欢列表都能直接显示最新加入的影视封面，
/// 即使该片当前不在已加载片源列表中也不会丢。
struct FavoriteEntry: Identifiable, Codable, Hashable {
  let id: String
  let name: String
  let pic: String
  let category: String
  let remarks: String
  let favoritedAt: Date
  var siteApi: String
  var siteName: String

  init(id: String, name: String, pic: String, category: String, remarks: String,
       favoritedAt: Date, siteApi: String, siteName: String) {
    self.id = id
    self.name = name
    self.pic = pic
    self.category = category
    self.remarks = remarks
    self.favoritedAt = favoritedAt
    self.siteApi = siteApi
    self.siteName = siteName
  }

  init(from item: VodItem) {
    self.id = item.id
    self.name = item.name
    self.pic = item.pic
    self.category = item.category
    self.remarks = item.remarks
    self.favoritedAt = Date()
    self.siteApi = item.siteApi
    self.siteName = item.siteName
  }

  /// 兼容旧 watch_history / favorites 序列化缺省字段。
  enum CodingKeys: String, CodingKey {
    case id, name, pic, category, remarks, favoritedAt, siteApi, siteName
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    name = try c.decodeIfPresent(String.self, forKey: .name) ?? "未命名"
    pic = try c.decodeIfPresent(String.self, forKey: .pic) ?? ""
    category = try c.decodeIfPresent(String.self, forKey: .category) ?? ""
    remarks = try c.decodeIfPresent(String.self, forKey: .remarks) ?? ""
    favoritedAt = try c.decodeIfPresent(Date.self, forKey: .favoritedAt) ?? Date()
    siteApi = try c.decodeIfPresent(String.self, forKey: .siteApi) ?? ""
    siteName = try c.decodeIfPresent(String.self, forKey: .siteName) ?? ""
  }

  func toVodItem() -> VodItem {
    VodItem(
      id: id, name: name, pic: pic, remarks: remarks,
      category: category, year: "", area: "", tag: "",
      siteApi: siteApi, siteName: siteName
    )
  }
}

/// 喜欢仓库：按加入时间倒序（最新加入在前），持久化完整条目。
/// 继续同步旧的 `tv.favorites` 逗号分隔 id 集合，保证小豆控制 / HTTP API / 源管理兼容。
final class FavoriteStore: ObservableObject {
  static let shared = FavoriteStore()

  @Published private(set) var entries: [FavoriteEntry] = []
  private let key = "tv.favorites.items"
  private let legacyKey = "tv.favorites"
  private let limit = 100

  private init() {
    let saved = Store.shared.json([FavoriteEntry].self, key) ?? []
    entries = saved.sorted { $0.favoritedAt > $1.favoritedAt }
    migrateLegacyIfNeeded()
  }

  /// 旧版只存 id 集合：从当前已加载片源补出封面与名称；找不到的旧 id 也保留，
  /// 不丢用户收藏。迁移完成后同步回写旧键，之后统一以本仓库为准。
  private func migrateLegacyIfNeeded() {
    guard entries.isEmpty else { return }
    let ids = Set(Store.shared.string(legacyKey)?.split(separator: ",").map(String.init) ?? [])
    guard !ids.isEmpty else { return }
    let found = TVRepository.shared.items.filter { ids.contains($0.id) }
    var migrated = found.map { FavoriteEntry(from: $0) }
    let foundIDs = Set(found.map(\.id))
    for id in ids.subtracting(foundIDs) {
      migrated.append(FavoriteEntry(
        id: id, name: id, pic: "", category: "", remarks: "",
        favoritedAt: Date(), siteApi: "", siteName: ""
      ))
    }
    entries = migrated.sorted { $0.favoritedAt > $1.favoritedAt }
    persist()
  }

  var count: Int { entries.count }

  func contains(_ id: String) -> Bool { entries.contains { $0.id == id } }

  @discardableResult
  func toggle(_ item: VodItem) -> Bool {
    if contains(item.id) {
      remove(item.id)
      return false
    }
    add(item)
    return true
  }

  func add(_ item: VodItem) {
    var kept = entries.filter { $0.id != item.id }
    kept.insert(FavoriteEntry(from: item), at: 0)
    if kept.count > limit { kept = Array(kept.prefix(limit)) }
    entries = kept
    persist()
  }

  func remove(_ id: String) {
    entries.removeAll { $0.id == id }
    persist()
  }

  func clear() {
    entries = []
    Store.shared.remove(key)
    Store.shared.remove(legacyKey)
  }

  private func persist() {
    Store.shared.setJSON(entries, key)
    Store.shared.setString(Set(entries.map(\.id)).joined(separator: ","), legacyKey)
  }
}
