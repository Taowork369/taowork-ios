import Foundation

// MARK: - 数据模型
// 字段与 v2 `lib/features/tv/maccms.dart`、`source_registry.dart` 对齐，
// 并补齐 cattv `conf.json` 的 lives / parses 结构。

/// 一个标准采集站点。type 兼容 cattv：显式 type 优先，否则按 api 路径 at/xml 推断。
struct MaccmsSite: Identifiable, Codable {
  let key: String
  let name: String
  let api: String
  let type: Int

  var id: String { key.isEmpty ? api : key }
  var isXML: Bool { type == 0 }

  init(key: String, name: String, api: String, type: Int) {
    self.key = key
    self.name = name
    self.api = api
    self.type = type
  }

  /// cattv 站点没有 type 字段，api 含 `at/xml` → 0，否则 1。
  static func inferType(api: String, explicit: Any?) -> Int {
    if let e = explicit {
      if let i = e as? Int { return i }
      if let n = e as? NSNumber { return n.intValue }
      if let s = e as? String, let i = Int(s) { return i }
    }
    return api.lowercased().contains("at/xml") ? 0 : 1
  }
}

/// 一条影片条目。字段映射与 maccms.dart `_itemsJson` 一致。
struct VodItem: Identifiable, Hashable, Codable {
  let id: String
  let name: String
  let pic: String
  let remarks: String
  let category: String
  let year: String
  let area: String
  let tag: String

  init(id: String, name: String, pic: String, remarks: String,
       category: String, year: String, area: String, tag: String) {
    self.id = id
    self.name = name
    self.pic = pic
    self.remarks = remarks
    self.category = category
    self.year = year
    self.area = area
    self.tag = tag
  }

  init?(json: [String: Any]) {
    let id = Self.asString(json["vod_id"] ?? json["id"])
    guard !id.isEmpty else { return nil }
    self.id = id
    name = Self.asString(json["vod_name"] ?? json["name"] ?? "未命名")
    // 封面容错：部分采集站用 vod_pic/pic，个别用 small_pic，且值可能是数字。
    pic = Self.asString(json["vod_pic"] ?? json["pic"] ?? json["small_pic"])
    remarks = Self.asString(json["vod_remarks"] ?? json["remarks"] ?? json["type_name"])
    category = Self.asString(json["type_name"] ?? json["category"] ?? json["vod_class"])
    year = Self.asString(json["vod_year"] ?? json["year"])
    area = Self.asString(json["vod_area"] ?? json["area"])
    tag = Self.asString(json["vod_tag"] ?? json["tag"] ?? json["vod_class"])
  }

  // MARK: - 容错取值（对齐 V2 `_asList` / `_asMap` / `_s`）
  // 真实采集站返回千差万别：list/class 有时是数组，有时是单个 dict，有时包一层，
  // 字段值可能是数字/bool/null。严格 `as? [[String: Any]]` 会整批解析失败导致封面全空。

  /// 任意值 → 字典数组：数组逐项转字典；单字典包一层；其余空。
  static func asList(_ v: Any?) -> [[String: Any]] {
    if let arr = v as? [[String: Any]] { return arr }
    if let arr = v as? [Any] { return arr.compactMap { $0 as? [String: Any] } }
    if let dict = v as? [String: Any] { return [dict] }
    return []
  }

  /// 任意值 → 字符串（含 bool / 数字 / null 容错）。
  static func asString(_ v: Any?) -> String {
    if let s = v as? String { return s }
    if let n = v as? NSNumber {
      if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
      return n.stringValue
    }
    return ""
  }
}

/// 直播频道（cattv lives[].channels[]，可多线路）。
/// sourceName / sourceURL 记录该频道来自哪个直播源，便于发现失效频道时定位并删除该源。
struct LiveChannel: Identifiable, Hashable, Codable {
  let id: String
  let name: String
  let urls: [String]
  var sourceName: String
  var sourceURL: String

  init(name: String, urls: [String], sourceName: String = "", sourceURL: String = "") {
    self.name = name
    self.urls = urls
    // id 不含来源，保证同源同名频道仍合并去重。
    self.id = name + "|" + (urls.first ?? "")
    self.sourceName = sourceName
    self.sourceURL = sourceURL
  }

  enum CodingKeys: String, CodingKey {
    case id, name, urls, sourceName, sourceURL
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    name = try c.decode(String.self, forKey: .name)
    urls = try c.decode([String].self, forKey: .urls)
    id = try c.decodeIfPresent(String.self, forKey: .id) ?? (name + "|" + (urls.first ?? ""))
    // 兼容旧缓存（无来源字段）。
    sourceName = try c.decodeIfPresent(String.self, forKey: .sourceName) ?? ""
    sourceURL = try c.decodeIfPresent(String.self, forKey: .sourceURL) ?? ""
  }
}

/// 一条直播源（m3u / txt 列表地址 + 用户可见名称）。
struct LiveSource: Identifiable, Hashable, Codable {
  let name: String
  let url: String
  var id: String { url }
}

/// 直播分组（cattv lives[]）。
struct LiveGroup: Identifiable, Hashable, Codable {
  let id: String
  let name: String
  let channels: [LiveChannel]

  init(name: String, channels: [LiveChannel]) {
    self.name = name
    self.channels = channels
    self.id = name
  }
}

/// 解析器（cattv parses[]）。
struct VodParse: Identifiable, Codable {
  let name: String
  let url: String
  var id: String { name + url }
}

/// 配置缓存：一次解析结果整体落盘，下次启动秒显。
struct CachedConfig: Codable {
  let sites: [MaccmsSite]
  let liveGroups: [LiveGroup]
  let parses: [VodParse]
  let sourceName: String
  /// v3.1 新增：分开存两类直播来源，兼容旧缓存（缺字段则为空）。
  let embeddedLiveGroups: [LiveGroup]?
  let manualLiveGroups: [LiveGroup]?

  enum CodingKeys: String, CodingKey {
    case sites, liveGroups, parses, sourceName, embeddedLiveGroups, manualLiveGroups
  }

  init(sites: [MaccmsSite], liveGroups: [LiveGroup], parses: [VodParse],
       sourceName: String, embeddedLiveGroups: [LiveGroup], manualLiveGroups: [LiveGroup]) {
    self.sites = sites
    self.liveGroups = liveGroups
    self.parses = parses
    self.sourceName = sourceName
    self.embeddedLiveGroups = embeddedLiveGroups
    self.manualLiveGroups = manualLiveGroups
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    sites = try c.decode([MaccmsSite].self, forKey: .sites)
    liveGroups = try c.decode([LiveGroup].self, forKey: .liveGroups)
    parses = try c.decode([VodParse].self, forKey: .parses)
    sourceName = try c.decode(String.self, forKey: .sourceName)
    embeddedLiveGroups = try c.decodeIfPresent([LiveGroup].self, forKey: .embeddedLiveGroups)
    manualLiveGroups = try c.decodeIfPresent([LiveGroup].self, forKey: .manualLiveGroups)
  }
}

/// 真实分类（maccms `ac=list` 的 `class[]`：`type_id` / `type_name`）。
/// 对齐 V2 `VodCategory`：首页分类 chips 用源返回的真实分类，不再写死入口名做关键词猜测。
struct VodCategory: Identifiable, Hashable, Codable {
  let id: String   // type_id，用于 ac=list&tid= 拉该分类
  let name: String // type_name
}

/// 单集（maccms `vod_play_url` 中 `名称$地址` 的一段）。
struct VodEpisode: Identifiable, Hashable {
  let name: String
  let url: String
  var id: String { name + "|" + url }
}

/// 一条播放线路（maccms `vod_play_from` 用 `$$$` 分隔）。
struct VodPlayLine: Identifiable, Hashable {
  let name: String
  let episodes: [VodEpisode]
  var id: String { name }
}

/// 影片详情：简介 + 多线路选集。
struct VodDetail: Identifiable {
  let id: String
  let name: String
  let pic: String
  let content: String
  let remarks: String
  let lines: [VodPlayLine]
}

/// 一条已保存的订阅源。id 用地址，避免同一地址重复添加。
struct TVSource: Identifiable, Hashable {
  let name: String
  let input: String
  var id: String { input }
}

/// 加载状态：驱动骨架屏 / 空态 / 错误态（HIG `loading.md`、`feedback.md`）。
enum LoadState: Equatable {
  case idle
  case loading
  case loaded
  case failed(String)
}

/// TV 数据仓库：SwiftUI 侧接现有 TV 数据的唯一入口。
/// 流程与 v2 一致：解析订阅配置 → 取 sites/lives/parses → 请求 `ac=list` → 映射条目。
/// 纯 Foundation 实现，零新依赖，iOS 15 兼容。
final class TVRepository: ObservableObject {
  static let shared = TVRepository()

  @Published private(set) var state: LoadState = .idle
  @Published private(set) var items: [VodItem] = []
  @Published private(set) var sites: [MaccmsSite] = []
  /// 最终展示的直播分组 = 配置内嵌直播 + 手动 m3u 源解析，二者分开维护，互不覆盖。
  @Published private(set) var liveGroups: [LiveGroup] = []
  /// 订阅配置 JSON 里 lives[] 内嵌的直播分组（刷新配置时更新，不影响手动源）。
  private var embeddedLiveGroups: [LiveGroup] = []
  /// 手动添加的 m3u/txt 直播源解析出的分组（loadLiveChannels 更新，不影响内嵌直播）。
  private var manualLiveGroups: [LiveGroup] = []
  @Published private(set) var parses: [VodParse] = []
  /// 源 `ac=list` 返回的真实分类（class[]）。对齐 V2 VodCategory，替代写死的关键词映射。
  @Published private(set) var vodCategories: [VodCategory] = []
  @Published private(set) var sourceName: String = ""

  /// mm 的核心机制：同一份配置里有很多站点，但只有一个「当前使用站点/片源」。
  /// 空字符串 = 全部已导入源合并加载（兼容旧行为）；非空 = 只加载该条订阅源。
  @Published private(set) var activeSourceInput: String = ""
  @Published private(set) var activeLiveSourceURL: String = ""

  /// 新键：订阅源列表（JSON 数组 [{name,input}]）。保留 v2 的 tv_source_registry 读取兼容。
  private let registryKey = "tv_source_registry"
  private let activeSourceKey = "tv3_active_source"
  private let activeLiveSourceKey = "tv3_active_live_source"
  private let legacyKey = "tv_maccms_sites"
  private var cache: [String: (date: Date, items: [VodItem])] = [:]
  /// 列表 TTL 对齐 V2（3 分钟），减少重复网络等待。
  private let cacheTTL: TimeInterval = 180

  // 持久化缓存：配置解析结果 + 影片列表落 UserDefaults，实现秒开 + 离线可见。
  private let configCacheKey = "tv3_config_cache"
  private let itemsCacheKey = "tv3_items_cache"
  private let cacheTimeKey = "tv3_cache_time"
  private let liveURLsKey = "tv3_live_urls"  // m3u/txt 直播源地址（对齐 V2 tv_live_urls）
  private let refreshInterval: TimeInterval = 180  // 3 分钟后台静默刷新

  private init() {
    let defaults = UserDefaults.standard
    activeSourceInput = defaults.string(forKey: activeSourceKey) ?? ""
    activeLiveSourceURL = defaults.string(forKey: activeLiveSourceKey) ?? ""
    // 一次性迁移：旧版本导入时会自动选中第一条源，导致多源只用一个。
    // 升级后清掉这个"自动选中"态，回到 V2 的"全部合并"默认；用户此后主动"使用"仍可切单源。
    let migrationKey = "tv3_multi_source_migration_v1"
    if !defaults.bool(forKey: migrationKey) {
      activeSourceInput = ""
      activeLiveSourceURL = ""
      defaults.removeObject(forKey: activeSourceKey)
      defaults.removeObject(forKey: activeLiveSourceKey)
      defaults.set(true, forKey: migrationKey)
    }
  }

  // MARK: - 公开接口

  /// 首次进入：先秒显缓存，再按策略后台刷新。避免「要点分类才出现」的等待。
  func loadIfNeeded() {
    if case .idle = state {
      let hasCache = restoreCache()
      state = hasCache ? .loaded : .loading
      refreshIfStale(force: !hasCache)
    }
  }

  /// 强制刷新（下拉 / 用户主动）。不内置任何源：未导入时给出明确引导。
  func reload() {
    state = .loading
    let saved = activeSources()
    guard !saved.isEmpty else {
      // 没有点播配置：仍要刷新手动 m3u 直播源（对齐 V2：直播与点播互不依赖）。
      loadLiveChannels { }
      // V2 产品原则：App 不内置任何资源，请自行导入你有权限访问的配置。
      state = items.isEmpty ? .failed("尚未导入订阅源，请到「我的 · 订阅源」导入") : .loaded
      return
    }
    // 直播源统一在配置解析完成后加载（此时 lives[].url 已提取入库），避免两次并发互相覆盖。
    resolveFirstValidConfig(from: saved) { [weak self] in
      guard let strongSelf = self else { return }
      if strongSelf.sites.isEmpty && strongSelf.liveGroups.isEmpty {
        // 配置拉取失败但只要缓存有内容，就保持可用，不把用户踢到失败态。
        if strongSelf.items.isEmpty {
          strongSelf.state = .failed("订阅源不可用，请在「我的 · 订阅源」更换或添加")
        } else {
          strongSelf.state = .loaded
        }
      } else {
        strongSelf.fetchAllItems()
      }
    }
  }

  /// 缓存过期（>3 分钟）或强制时，后台静默刷新，不影响已显示内容。
  private func refreshIfStale(force: Bool) {
    let last = UserDefaults.standard.double(forKey: cacheTimeKey)
    let stale = force || Date().timeIntervalSince1970 - last > refreshInterval
    guard stale else { return }
    reload(silent: true)
  }

  /// silent=YES 时不切 loading 态，避免后台刷新让已显示内容闪成骨架屏。
  private func reload(silent: Bool) {
    let saved = activeSources()
    guard !saved.isEmpty else { return }  // 未导入源：静默刷新直接跳过。
    if !silent { state = .loading }
    resolveFirstValidConfig(from: saved) { [weak self] in
      guard let strongSelf = self else { return }
      if strongSelf.sites.isEmpty && strongSelf.liveGroups.isEmpty {
        // 静默刷新失败：保留缓存内容，不打扰用户。
        if strongSelf.items.isEmpty, !silent {
          strongSelf.state = .failed("订阅源不可用，请在「我的 · 订阅源」更换或添加")
        }
      } else {
        strongSelf.fetchAllItems(silent: silent)
      }
    }
  }

  // MARK: - 持久化缓存

  private func restoreCache() -> Bool {
    let defaults = UserDefaults.standard
    var restored = false
    if let data = defaults.data(forKey: configCacheKey),
       let dict = try? JSONDecoder().decode(CachedConfig.self, from: data) {
      sites = dict.sites
      parses = dict.parses
      sourceName = dict.sourceName
      if let embedded = dict.embeddedLiveGroups, let manual = dict.manualLiveGroups {
        // 新缓存：分别恢复两类直播来源，秒显且刷新时互不覆盖。
        embeddedLiveGroups = embedded
        manualLiveGroups = manual
        mergeLiveGroups()
      } else {
        // 旧缓存：只有合并后的 liveGroups，临时当作内嵌展示，下次刷新会重建。
        liveGroups = dict.liveGroups
        embeddedLiveGroups = dict.liveGroups
        manualLiveGroups = []
      }
      restored = true
    }
    if let data = defaults.data(forKey: itemsCacheKey),
       let list = try? JSONDecoder().decode([VodItem].self, from: data), !list.isEmpty {
      items = list
      restored = true
    }
    return restored
  }

  private func persistCache() {
    let defaults = UserDefaults.standard
    let config = CachedConfig(sites: sites, liveGroups: liveGroups, parses: parses,
                              sourceName: sourceName,
                              embeddedLiveGroups: embeddedLiveGroups,
                              manualLiveGroups: manualLiveGroups)
    if let data = try? JSONEncoder().encode(config) { defaults.set(data, forKey: configCacheKey) }
    if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: itemsCacheKey) }
    defaults.set(Date().timeIntervalSince1970, forKey: cacheTimeKey)
  }

  /// 清空缓存（卸载源 / 一键清空时调用）。
  func clearCache() {
    let defaults = UserDefaults.standard
    defaults.removeObject(forKey: configCacheKey)
    defaults.removeObject(forKey: itemsCacheKey)
    defaults.removeObject(forKey: cacheTimeKey)
    cache.removeAll()
    NetworkClient.shared.clearCache()
    embeddedLiveGroups = []
    manualLiveGroups = []
    mergeLiveGroups()
  }

  // MARK: - 订阅源管理（我的 · 订阅源 页面调用）

  /// 已保存的订阅源。兼容三种历史格式：新数组、v2 的 tv_source_registry、v2 的 tv_maccms_sites。
  func savedSources() -> [TVSource] {
    let defaults = UserDefaults.standard
    // 1) 新格式：[{name,input}]
    if let raw = defaults.string(forKey: registryKey),
       let data = raw.data(using: .utf8),
       let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
      let list = arr.compactMap { d -> TVSource? in
        guard let input = d["input"] as? String, !input.isEmpty else { return nil }
        return TVSource(name: (d["name"] as? String) ?? "订阅源", input: input)
      }
      if !list.isEmpty { return list }
    }
    // 2) v2 旧格式：tv_source_registry 里 [{input}]，或 tv_maccms_sites 里的站点 api
    if let raw = defaults.string(forKey: legacyKey),
       let data = raw.data(using: .utf8),
       let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
      let list = arr.compactMap { d -> TVSource? in
        guard let api = d["api"] as? String, api.hasPrefix("http") else { return nil }
        return TVSource(name: (d["name"] as? String) ?? "旧订阅源", input: api)
      }
      if !list.isEmpty { return list }
    }
    return []
  }

  /// 保存订阅源列表（覆盖）。
  func saveSources(_ sources: [TVSource]) {
    let arr: [[String: String]] = sources.map { ["name": $0.name, "input": $0.input] }
    if let data = try? JSONSerialization.data(withJSONObject: arr),
       let raw = String(data: data, encoding: .utf8) {
      UserDefaults.standard.set(raw, forKey: registryKey)
    }
    if !activeSourceInput.isEmpty, !sources.contains(where: { $0.input == activeSourceInput }) {
      activeSourceInput = ""
      UserDefaults.standard.removeObject(forKey: activeSourceKey)
    }
  }

  // MARK: - 当前使用源（mm `activeSite` 语义）

  /// 当前用于点播的订阅源。空 = 全部合并，兼容旧版本。
  func activeSources() -> [TVSource] {
    let all = savedSources()
    guard !activeSourceInput.isEmpty else { return all }
    if let hit = all.first(where: { $0.input == activeSourceInput }) { return [hit] }
    // 源被删掉后不要留死引用，退回全部，避免「导入了却没内容」。
    activeSourceInput = ""
    UserDefaults.standard.removeObject(forKey: activeSourceKey)
    return all
  }

  /// 当前用于直播的 m3u/txt 源。空 = 全部合并。
  func activeLiveSources() -> [LiveSource] {
    let all = savedLiveSources()
    guard !activeLiveSourceURL.isEmpty else { return all }
    if let hit = all.first(where: { $0.url == activeLiveSourceURL }) { return [hit] }
    activeLiveSourceURL = ""
    UserDefaults.standard.removeObject(forKey: activeLiveSourceKey)
    return all
  }

  /// 选择一条点播源；空字符串表示「全部源合并」。与 mm 的 `store.selectSite(site)` 一致：切换后立即重载。
  func setActiveSource(_ input: String) {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
      activeSourceInput = ""
      UserDefaults.standard.removeObject(forKey: activeSourceKey)
    } else {
      guard savedSources().contains(where: { $0.input == trimmed }) else { return }
      activeSourceInput = trimmed
      UserDefaults.standard.set(trimmed, forKey: activeSourceKey)
    }
    reloadAll()
  }

  /// 选择一条直播源；空字符串表示「全部直播源合并」。
  func setActiveLiveSource(_ url: String) {
    let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
      activeLiveSourceURL = ""
      UserDefaults.standard.removeObject(forKey: activeLiveSourceKey)
    } else {
      guard savedLiveSources().contains(where: { $0.url == trimmed }) else { return }
      activeLiveSourceURL = trimmed
      UserDefaults.standard.set(trimmed, forKey: activeLiveSourceKey)
    }
    loadLiveChannels { }
  }

  /// 切回旧行为：所有已导入源合并加载。
  func useAllSources() {
    activeSourceInput = ""
    activeLiveSourceURL = ""
    UserDefaults.standard.removeObject(forKey: activeSourceKey)
    UserDefaults.standard.removeObject(forKey: activeLiveSourceKey)
    reloadAll()
  }

  /// 清空全部数据 / 小豆 `source/clear` 时同步清掉当前使用源。
  func resetActiveSources() {
    activeSourceInput = ""
    activeLiveSourceURL = ""
    UserDefaults.standard.removeObject(forKey: activeSourceKey)
    UserDefaults.standard.removeObject(forKey: activeLiveSourceKey)
  }

  var activeSourceDisplayName: String {
    if activeSourceInput.isEmpty { return "全部源" }
    return savedSources().first { $0.input == activeSourceInput }?.name ?? "当前片源"
  }

  var activeLiveSourceDisplayName: String {
    if activeLiveSourceURL.isEmpty { return "全部直播" }
    return savedLiveSources().first { $0.url == activeLiveSourceURL }?.name ?? "当前直播"
  }

  // MARK: - m3u / txt 直播源（V2 兼容：订阅里的 lives[].url 指向 m3u 列表）

  /// 判断输入是不是 m3u/txt 直播源地址（而非 JSON 采集配置）。
  /// 对齐 V2：不只看后缀，动态输出（.php/.nzk/无后缀）的直播地址按 query/路径关键词识别，
  /// 真正的判定由 testSource 的内容探测兜底（#EXTM3U / #EXTINF / 频道行）。
  static func isLiveListURL(_ input: String) -> Bool {
    let s = input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    let path = s.components(separatedBy: "?").first ?? s
    if path.hasSuffix(".m3u") || path.hasSuffix(".m3u8") || path.hasSuffix(".txt") { return true }
    // m3u 内容本身（粘贴文本）
    if s.hasPrefix("#extm3u") || s.hasPrefix("#extinf") { return true }
    // 动态直播接口：query 里出现 m3u/列表语义，或路径/域名是常见直播订阅命名。
    let liveHints = ["m3u", "live", "iptv", "channel", "playlist", "tvlist", "channelList"]
    if liveHints.contains(where: { s.contains($0) }) { return true }
    return false
  }

  /// 已保存的直播源（带名称）。兼容旧版纯 URL 数组格式。
  func savedLiveSources() -> [LiveSource] {
    let defaults = UserDefaults.standard
    guard let raw = defaults.string(forKey: liveURLsKey),
          let data = raw.data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
    // 新格式：[{name, url}]
    if let arr = obj as? [[String: Any]] {
      let list = arr.compactMap { d -> LiveSource? in
        guard let url = d["url"] as? String, !url.isEmpty else { return nil }
        return LiveSource(name: (d["name"] as? String) ?? "", url: url)
      }
      if !list.isEmpty { return list }
    }
    // 旧格式：[String] —— 名称回退为 URL 文件名/host。
    if let arr = obj as? [String] {
      return arr.compactMap { url in
        guard !url.isEmpty else { return nil }
        return LiveSource(name: Self.liveSourceFallbackName(url), url: url)
      }
    }
    return []
  }

  /// 旧格式读取（纯 URL），供兼容逻辑使用。
  func savedLiveURLs() -> [String] { savedLiveSources().map { $0.url } }

  static func liveSourceFallbackName(_ url: String) -> String {
    guard let u = URL(string: url) else { return "直播源" }
    let last = u.lastPathComponent
    if !last.isEmpty, last != "/" {
      return (last as NSString).deletingPathExtension
    }
    return u.host ?? "直播源"
  }

  func addLiveSource(name: String, url: String) {
    let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    var list = savedLiveSources()
    guard !list.contains(where: { $0.url == trimmed }) else { return }
    let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      ? Self.liveSourceFallbackName(trimmed) : name
    list.append(LiveSource(name: displayName, url: trimmed))
    saveLiveSources(list)
    // 默认保持「全部直播源合并加载」：多条 m3u 源同时解析、频道并集展示。
    // 只有用户主动点「使用」某条直播源时才切到单源（activeLiveSourceURL 非空）。
  }

  /// 兼容旧调用：仅 URL，无名称。
  func addLiveURL(_ url: String) { addLiveSource(name: "", url: url) }

  func removeLiveURL(_ url: String) {
    var list = savedLiveSources()
    list.removeAll { $0.url == url }
    saveLiveSources(list)
    if activeLiveSourceURL == url {
      activeLiveSourceURL = list.first?.url ?? ""
      if activeLiveSourceURL.isEmpty {
        UserDefaults.standard.removeObject(forKey: activeLiveSourceKey)
      } else {
        UserDefaults.standard.set(activeLiveSourceURL, forKey: activeLiveSourceKey)
      }
    }
    // 删除单个直播源后重新解析剩余手动源，保留配置内嵌直播。
    loadLiveChannels { }
  }

  /// 批量删除点播源。
  func removeSources(inputs: [String]) {
    var list = savedSources()
    list.removeAll { inputs.contains($0.input) }
    saveSources(list)
    if inputs.contains(activeSourceInput) {
      activeSourceInput = list.first?.input ?? ""
      if activeSourceInput.isEmpty {
        UserDefaults.standard.removeObject(forKey: activeSourceKey)
      } else {
        UserDefaults.standard.set(activeSourceInput, forKey: activeSourceKey)
      }
    }
    if list.isEmpty {
      items = []; sites = []; parses = []; sourceName = ""
      clearCache()
      state = .failed("尚未导入订阅源，请到「我的 · 订阅源」导入")
    } else {
      reloadAll()
    }
  }

  /// 批量删除直播源。
  func removeLiveSources(urls: [String]) {
    var list = savedLiveSources()
    list.removeAll { urls.contains($0.url) }
    saveLiveSources(list)
    if urls.contains(activeLiveSourceURL) {
      activeLiveSourceURL = list.first?.url ?? ""
      if activeLiveSourceURL.isEmpty {
        UserDefaults.standard.removeObject(forKey: activeLiveSourceKey)
      } else {
        UserDefaults.standard.set(activeLiveSourceURL, forKey: activeLiveSourceKey)
      }
    }
    loadLiveChannels { }
  }

  func saveLiveSources(_ sources: [LiveSource]) {
    let arr: [[String: String]] = sources.map { ["name": $0.name, "url": $0.url] }
    if let data = try? JSONSerialization.data(withJSONObject: arr),
       let raw = String(data: data, encoding: .utf8) {
      UserDefaults.standard.set(raw, forKey: liveURLsKey)
    }
    if !activeLiveSourceURL.isEmpty, !sources.contains(where: { $0.url == activeLiveSourceURL }) {
      activeLiveSourceURL = ""
      UserDefaults.standard.removeObject(forKey: activeLiveSourceKey)
    }
  }

  /// 兼容旧调用。
  func saveLiveURLs(_ urls: [String]) {
    saveLiveSources(urls.map { LiveSource(name: Self.liveSourceFallbackName($0), url: $0) })
  }

  /// 解析 m3u 文本为直播分组（对齐 V2 Subscription.parseM3uChannels）。
  /// 支持 #EXTINF 的 group-title 分组，多线路 URL 合并到同一频道。
  static func parseM3UGroups(_ text: String, fallback: String = "直播",
                             sourceName: String = "", sourceURL: String = "") -> [LiveGroup] {
    var groups: [String: [LiveChannel]] = [:]
    var order: [String] = []
    var pendingName = ""
    var group = fallback
    var idx = 0
    // 对齐 V2：用正则精确提取 group-title="..."。旧版用 lowerBound 硬切会把
    // group-title 截成 "roup-title=" 并把属性残片当成频道名（截图里的 redirect / roup-title= / live）。
    let grpRegex = try? NSRegularExpression(pattern: #"group-title="([^"]*)""#, options: [.caseInsensitive])
    for raw in text.replacingOccurrences(of: "\u{FEFF}", with: "").components(separatedBy: .newlines) {
      let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if line.isEmpty { continue }
      if line.hasPrefix("#EXTINF:") {
        // 频道名取最后一个逗号后的内容，兼容 tvg-name/group-title 等属性写在前面的行。
        let parts = line.split(separator: ",", omittingEmptySubsequences: false)
        let n = parts.last.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        if let regex = grpRegex,
           let gm = regex.firstMatch(in: line, options: [], range: NSRange(line.startIndex..., in: line)),
           let r = Range(gm.range(at: 1), in: line) {
          let g = String(line[r]).trimmingCharacters(in: .whitespacesAndNewlines)
          if !g.isEmpty { group = g }
        }
        pendingName = n
      } else if line.hasPrefix("#") {
        continue
      } else {
        let plausible = line.hasPrefix("http") &&
          (line.contains(".m3u8") || line.contains(".mp4") || line.contains("://"))
        guard plausible else { continue }
        idx += 1
        let name = pendingName.isEmpty ? "\(fallback) \(idx)" : pendingName
        let channel = LiveChannel(name: name, urls: [line], sourceName: sourceName, sourceURL: sourceURL)
        if groups[group] == nil { order.append(group); groups[group] = [] }
        // 同名频道合并线路（V2 多线路等价）。
        if let at = groups[group]?.firstIndex(where: { $0.name == name }) {
          var urls = groups[group]![at].urls
          if !urls.contains(line) { urls.append(line) }
          groups[group]![at] = LiveChannel(name: name, urls: urls,
                                           sourceName: sourceName, sourceURL: sourceURL)
        } else {
          groups[group]?.append(channel)
        }
        pendingName = ""
      }
    }
    return order.compactMap { name in
      guard let channels = groups[name], !channels.isEmpty else { return nil }
      return LiveGroup(name: name, channels: channels)
    }
  }

  /// 下载并解析所有已保存的 m3u 地址，只更新「手动源」部分，再统一合并展示。
  /// 关键：不再读取/覆盖 liveGroups，避免刷新时把其他来源的直播抹掉。
  func loadLiveChannels(done: @escaping () -> Void) {
    let sources = activeLiveSources()
    guard !sources.isEmpty else {
      // 没有手动源时也要清空旧的手动结果并合并，避免删除最后一个源后残留。
      manualLiveGroups = []
      mergeLiveGroups()
      done()
      return
    }
    let group = DispatchGroup()
    let lock = NSLock()
    var merged: [LiveGroup] = []
    for source in sources {
      guard let url = URL(string: source.url) else { continue }
      group.enter()
      fetchData(url: url) { data in
        defer { group.leave() }
        guard let data else { return }
        // 对齐 V2 原生 GB18030 解码：国内直播 m3u 多为 GBK 中文，isoLatin1 会乱码导致频道名不可用。
        let text = NetworkClient.decode(data)
        var parsed = Self.parseM3UGroups(text, sourceName: source.name, sourceURL: source.url)
        // 单条 m3u8 直链：不是列表，解析不出频道时把该地址本身作为一个频道，避免"添加后消失"。
        if parsed.isEmpty && Self.isSingleStreamURL(source.url) {
          let ch = LiveChannel(name: source.name, urls: [source.url],
                               sourceName: source.name, sourceURL: source.url)
          parsed = [LiveGroup(name: source.name.isEmpty ? "直播" : source.name, channels: [ch])]
        }
        lock.lock(); merged.append(contentsOf: parsed); lock.unlock()
      }
    }
    group.notify(queue: .main) { [weak self] in
      guard let strongSelf = self else { done(); return }
      strongSelf.manualLiveGroups = merged
      strongSelf.mergeLiveGroups()
      strongSelf.persistCache()
      done()
    }
  }

  /// 单条视频流直链（m3u8/mp4），不是 m3u 列表。
  static func isSingleStreamURL(_ raw: String) -> Bool {
    let e = extOf(raw).lowercased()
    return e == "m3u8" || e == "mp4" || e == "m4v" || e == "mov"
  }

  private static func extOf(_ raw: String) -> String {
    let path = raw.components(separatedBy: "?").first ?? raw
    guard let dot = path.lastIndex(of: ".") else { return "" }
    return String(path[path.index(after: dot)...])
  }

  /// 统一合并「配置内嵌直播 + 手动源直播」，同名分组归并、频道去重（对齐 V2 多线路）。
  private func mergeLiveGroups() {
    var byName: [String: [LiveChannel]] = [:]
    var order: [String] = []
    for g in embeddedLiveGroups + manualLiveGroups {
      if byName[g.name] == nil { order.append(g.name); byName[g.name] = [] }
      var seen = Set(byName[g.name]?.map { $0.id } ?? [])
      for ch in g.channels where seen.insert(ch.id).inserted {
        byName[g.name]?.append(ch)
      }
    }
    liveGroups = order.compactMap { name in
      guard let chs = byName[name], !chs.isEmpty else { return nil }
      return LiveGroup(name: name, channels: chs)
    }
  }

  func addSource(name: String, input: String) {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    // m3u/txt 直播源单独存，不走采集配置（保留用户输入的名称）。
    if Self.isLiveListURL(trimmed) {
      addLiveSource(name: name, url: trimmed)
      return
    }
    var list = savedSources()
    guard !list.contains(where: { $0.input == trimmed }) else { return }
    list.append(TVSource(name: name.isEmpty ? "订阅源 \(list.count + 1)" : name, input: trimmed))
    saveSources(list)
    // 默认保持「全部源合并加载」：V2 语义是多源并集，任一源失败不影响其他源。
    // 只有用户在订阅页主动点「使用」某条源时才切到单源（activeSourceInput 非空）。
  }

  /// 对齐 V2 的导入：先按内容探测类型，再决定存为点播配置还是直播源。
  /// 解决 .php/.nzk 等动态 m3u 地址被 isLiveListURL 漏判、误存成点播配置导致直播拿不到源的问题。
  /// - isLive: true 存直播源；false 存点播配置；nil 表示无法连接/无法识别。
  func classifyAndAdd(name: String, input: String, done: @escaping (_ ok: Bool, _ isLive: Bool, _ message: String) -> Void) {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: trimmed) else {
      done(false, false, "地址格式不正确")
      return
    }
    let hintM3U = Self.isLiveListURL(trimmed)
    fetchData(url: url) { [weak self] data in
      guard let strongSelf = self, let data else {
        done(false, false, "无法连接或源已失效")
        return
      }
      let text = NetworkClient.decode(data)
      let stripped = text.trimmingCharacters(in: .whitespacesAndNewlines)
      let isConfig = stripped.hasPrefix("{") || stripped.hasPrefix("[")
      let channelCount = Self.parseM3UGroups(text).reduce(0, { $0 + $1.channels.count })
      if isConfig {
        // 点播配置：同时可能含 lives[].url，交给 reloadAll 统一提取。
        strongSelf.addSource(name: name, input: trimmed)
        done(true, false, "点播配置")
      } else if channelCount > 0 || Self.isSingleStreamURL(trimmed) || hintM3U {
        // M3U 直播列表（含动态输出）、单条 m3u8 直链，或后缀/关键词已判定为直播源。
        strongSelf.addLiveSource(name: name, url: trimmed)
        done(true, true, "直播源")
      } else {
        done(false, false, "既不是配置也不是 M3U 列表")
      }
    }
  }

  func removeSource(input: String) {
    var list = savedSources()
    list.removeAll { $0.input == input }
    saveSources(list)
    if activeSourceInput == input {
      activeSourceInput = list.first?.input ?? ""
      if activeSourceInput.isEmpty {
        UserDefaults.standard.removeObject(forKey: activeSourceKey)
      } else {
        UserDefaults.standard.set(activeSourceInput, forKey: activeSourceKey)
      }
    }
    if list.isEmpty {
      // 产品硬要求：不内置任何源。删空后清空内容与缓存，回到明确的引导态。
      items = []
      sites = []
      embeddedLiveGroups = []
      mergeLiveGroups()  // 保留手动 m3u 源直播
      parses = []
      sourceName = ""
      clearCache()
      state = .failed("尚未导入订阅源，请到「我的 · 订阅源」导入")
    }
  }

  /// 导入前测活：返回是否解析出站点/直播，附带统计。
  func testSource(input: String, done: @escaping (Bool, String) -> Void) {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: trimmed) else {
      done(false, "地址格式不正确")
      return
    }
    let hintM3U = Self.isLiveListURL(trimmed)
    fetchData(url: url) { [weak self] data in
      guard let strongSelf = self, let data else {
        done(false, "无法连接或源已失效")
        return
      }
      let text = NetworkClient.decode(data)
      // 对齐 V2：以「内容」判断类型，URL 后缀/关键词只作参考。
      // 这样 .php/.nzk 动态输出的 m3u 不会被误判成采集配置。
      let isConfig = !hintM3U && (text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{")
                        || text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("["))
      if isConfig {
        let sites = strongSelf.parseSites(data: data)
        let lives = strongSelf.parseLives(data: data)
        if sites.isEmpty && lives.isEmpty {
          done(false, "能连接，但未识别到有效站点或直播")
        } else {
          done(true, "可用 · \(sites.count) 个采集站 · \(lives.count) 个直播分组")
        }
        return
      }
      // 直播源（含动态 m3u）：按文本解析频道（GB18030 解码中文频道名）。
      let groups = Self.parseM3UGroups(text)
      let count = groups.reduce(0) { $0 + $1.channels.count }
      if count > 0 {
        done(true, "可用 · \(count) 个直播频道（\(groups.count) 组）")
      } else {
        done(false, "能连接，但未解析到频道")
      }
    }
  }

  /// 追加一个源并立即刷新（不覆盖已有源）。保留兼容入口，新导入走 addSource + reloadAll。
  func applySource(_ source: TVSource) {
    addSource(name: source.name, input: source.input)
    reloadAll()
  }

  /// 按「当前使用源」加载：选中某条时只加载该条（mm activeSite 语义）；
  /// 未选择（空）时保持旧行为，合并全部已保存源。
  func reloadAll() {
    state = .loading
    let saved = activeSources()
    guard !saved.isEmpty || !activeLiveSources().isEmpty else {
      state = items.isEmpty ? .failed("尚未导入订阅源，请到「我的 · 订阅源」导入") : .loaded
      return
    }
    guard !saved.isEmpty else {
      // 只有直播源、没有点播配置：刷新 m3u 直播源，状态按直播结果给。
      loadLiveChannels { }
      state = .loaded
      return
    }
    // 直播源统一在配置解析完成后加载（此时 lives[].url 已提取入库）。
    resolveAllConfigs(from: saved) { [weak self] in
      guard let strongSelf = self else { return }
      strongSelf.fetchAllItems()
    }
  }

  /// 入口大类名 → 源里真实分类的关键词。源的分类名五花八门（电视剧/欧美剧、电影/院线…），
  /// 直接用入口名 contains 会匹配不到导致空页，所以这里做一层语义映射。
  /// 精度要点：剧集与电影关键词互斥——「喜剧片」含「剧」字，绝不能被剧集入口误吞；
  /// 因此剧集侧不收单字「剧」，电影侧用完整词「喜剧片」等。
  static func categoryKeywords(for entry: String) -> [String] {
    switch entry {
    case "剧集":
      return ["电视剧", "国产剧", "港剧", "台剧", "欧美剧", "美剧", "韩剧", "日剧",
              "泰剧", "连续剧", "剧集", "华语剧", "新加坡剧", "越南剧", "家庭剧", "爱情剧"]
    case "电影":
      return ["电影", "院线", "影片", "动作片", "喜剧片", "爱情片", "科幻片", "恐怖片",
              "剧情片", "冒险片", "悬疑片", "犯罪片", "奇幻片", "战争片", "高清"]
    case "综艺":
      return ["综艺", "真人秀", "脱口秀", "选秀", "娱乐"]
    case "动漫":
      return ["动漫", "动画", "番剧", "卡通"]
    default:
      return []
    }
  }

  /// 一个条目是否属于某个入口大类。只看分类字段与类型标签，不看片名——
  /// 片名里出现「剧」「电影」等字属于噪声，会导致分类串门（用户反馈「分类不精准」）。
  private static func item(_ item: VodItem, matchesEntry entry: String) -> Bool {
    let kws = categoryKeywords(for: entry)
    if kws.isEmpty { return false }
    let hay = item.category + " " + item.tag
    return kws.contains { hay.localizedCaseInsensitiveContains($0) }
  }

  /// 某个入口下的条目（剧集/电影/综艺）。严格按分类匹配，匹配不到返回空——
  /// 宁可显示空态，也不把无关内容塞进分类（用户硬要求「分类要准」）。
  func items(forEntry entry: String) -> [VodItem] {
    guard !entry.isEmpty, entry != "全部" else { return items }
    return items.filter { Self.item($0, matchesEntry: entry) }
  }

  /// 某个入口的代表封面：在该入口的真实影片里取一张有海报的图。
  /// 不同入口用不同偏移量取图，保证「剧集」「电影」卡片不会显示同一张海报（用户反馈点）。
  func cover(forEntry entry: String) -> String {
    let pool = items(forEntry: entry).filter { !$0.pic.isEmpty }
    guard !pool.isEmpty else { return "" }
    // 用入口名的哈希做稳定偏移，让各门类落到不同海报。
    let hash = entry.unicodeScalars.reduce(0) { $0 + Int($1.value) }
    let offset = abs(hash) % pool.count
    let ordered = (offset..<pool.count).map { pool[$0] } + Array(pool.prefix(offset))
    for it in ordered {
      let url = CoverImage.absolute(it.pic, base: it.pic)
      if !url.isEmpty { return url }
    }
    return ""
  }

  /// 某个入口下实际出现的真实分类（用于 chips），基于该入口匹配到的条目。
  func categories(forEntry entry: String) -> [String] {
    let pool = items(forEntry: entry)
    var seen: Set<String> = []
    var result: [String] = []
    for it in pool {
      let c = it.category
      if !c.isEmpty, !seen.contains(c) {
        seen.insert(c)
        result.append(c)
        if result.count >= 12 { break }
      }
    }
    // 没有细分分类时给个兜底，chips 不至于只剩「全部」。
    return result.isEmpty ? ["全部"] : result
  }

  /// 按分类筛选（二级页 chips）。
  func items(for category: String?) -> [VodItem] {
    guard let c = category, !c.isEmpty, c != "全部" else { return items }
    var matched = items.filter { $0.category.contains(c) || $0.tag.contains(c) }
    if matched.isEmpty {
      // 传进来的是入口大类（剧集/电影/…）时，用语义映射兜底。
      matched = items(forEntry: c)
    }
    return matched
  }

  var categories: [String] {
    var seen: Set<String> = []
    var result: [String] = []
    for it in items {
      let c = it.category
      if !c.isEmpty, !seen.contains(c) {
        seen.insert(c)
        result.append(c)
        if result.count >= 8 { break }
      }
    }
    return result
  }

  // MARK: - 订阅配置解析

  /// 兼容旧调用：合并加载所有源（不再只取第一个）。
  private func resolveFirstValidConfig(from sources: [TVSource], done: @escaping () -> Void) {
    resolveAllConfigs(from: sources, done: done)
  }

  /// 并行拉取所有订阅配置，取站点/直播/解析器的并集（多源共存，任一源失败不影响其他源）。
  private func resolveAllConfigs(from sources: [TVSource], done: @escaping () -> Void) {
    let group = DispatchGroup()
    let lock = NSLock()
    var allSites: [MaccmsSite] = []
    var allLives: [LiveGroup] = []
    var allParses: [VodParse] = []
    var allLiveURLs: [String] = []
    var names: [String] = []

    for source in sources {
      group.enter()
      NetworkClient.shared.fetchData(source.input, done: { [weak self] data in
        defer { group.leave() }
        guard let strongSelf = self, let data, !data.isEmpty else { return }
        let parsedSites = strongSelf.parseSites(data: data)
        let parsedLives = strongSelf.parseLives(data: data)
        let parsedLiveURLs = Self.parseLiveURLs(data: data)
        let parsedParses = strongSelf.parseParses(data: data)
        guard !parsedSites.isEmpty || !parsedLives.isEmpty || !parsedLiveURLs.isEmpty else { return }
        lock.lock()
        allSites.append(contentsOf: parsedSites)
        allLives.append(contentsOf: parsedLives)
        allParses.append(contentsOf: parsedParses)
        allLiveURLs.append(contentsOf: parsedLiveURLs)
        if !source.name.isEmpty { names.append(source.name) }
        lock.unlock()
      })
    }

    group.notify(queue: .main) { [weak self] in
      guard let strongSelf = self else { done(); return }
      // 站点按 api 去重（保序），直播配置按组名去重，解析器按 name+url 去重。
      var seenSite = Set<String>()
      strongSelf.sites = allSites.filter { seenSite.insert($0.api).inserted }
      var seenGroup = Set<String>()
      // 只更新配置内嵌直播，不覆盖手动 m3u 源；随后统一合并展示。
      strongSelf.embeddedLiveGroups = allLives.filter { seenGroup.insert($0.name).inserted }
      var seenParse = Set<String>()
      strongSelf.parses = allParses.filter { seenParse.insert($0.id).inserted }
      for u in allLiveURLs { strongSelf.addLiveURL(u) }
      // 顶部胶囊显示当前使用源；全部模式才显示合并名称。
      if !strongSelf.activeSourceInput.isEmpty {
        strongSelf.sourceName = strongSelf.activeSourceDisplayName
      } else if !names.isEmpty {
        strongSelf.sourceName = names.joined(separator: " · ")
      }
      strongSelf.mergeLiveGroups()
      strongSelf.persistCache()
      // 关键：配置里 lives[].url 刚被 addLiveURL 提取入库，此时再拉 m3u 才能解析出频道。
      // 不要放在 reload/reloadAll 开头——那时新地址尚未入库，直播页会一直空。
      strongSelf.loadLiveChannels {
        done()
      }
    }
  }

  /// 解析一个订阅配置地址：site / lives / parses 一次拿全。
  private func resolveConfig(from input: String, sourceName: String, done: @escaping (Bool) -> Void) {
    guard let url = URL(string: input) else { done(false); return }
    fetchData(url: url) { [weak self] data in
      guard let strongSelf = self, let data else { done(false); return }
      let parsedSites = strongSelf.parseSites(data: data)
      let parsedLives = strongSelf.parseLives(data: data)
      let parsedLiveURLs = Self.parseLiveURLs(data: data)
      let parsedParses = strongSelf.parseParses(data: data)
      let ok = !parsedSites.isEmpty || !parsedLives.isEmpty || !parsedLiveURLs.isEmpty
      DispatchQueue.main.async {
        if !parsedSites.isEmpty { strongSelf.sites = parsedSites }
        // 只更新配置内嵌直播，不覆盖手动 m3u 源。
        if !parsedLives.isEmpty { strongSelf.embeddedLiveGroups = parsedLives }
        if !parsedParses.isEmpty { strongSelf.parses = parsedParses }
        if !sourceName.isEmpty { strongSelf.sourceName = sourceName }
        // V2 语义：配置里的 lives[].url 是 m3u 地址，存下来供直播页下载解析。
        for u in parsedLiveURLs { strongSelf.addLiveURL(u) }
        strongSelf.mergeLiveGroups()
        if ok { strongSelf.persistCache() }
        done(ok)
      }
    }
  }

  /// 从配置 JSON 提取 lives[].url（m3u/txt 直播地址），对齐 V2 Subscription.parse。
  private static func parseLiveURLs(data: Data) -> [String] {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any],
          let lives = dict["lives"] as? [[String: Any]] else { return [] }
    return lives.compactMap { raw -> String? in
      let url = str(raw["url"]).trimmingCharacters(in: .whitespacesAndNewlines)
      // 对齐 V2：不再只认 .m3u/.txt，动态输出（.php/.nzk/无后缀）的直播地址也收，
      // 是否能解析出频道交给后面的真实请求检测决定。
      guard url.hasPrefix("http://") || url.hasPrefix("https://") else { return nil }
      return url
    }
  }

  /// 解析 sites。兼容 FongMi（显式 type）与 cattv（靠 api 路径推断）。
  private func parseSites(data: Data) -> [MaccmsSite] {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any] else { return [] }
    let candidates = dict["sites"] as? [[String: Any]] ?? dict["site"] as? [[String: Any]] ?? []
    return candidates.compactMap { raw -> MaccmsSite? in
      let api = Self.str(raw["api"] ?? raw["url"])
      guard !api.isEmpty else { return nil }
      let type = MaccmsSite.inferType(api: api, explicit: raw["type"])
      guard type == 0 || type == 1 else { return nil }
      return MaccmsSite(
        key: Self.str(raw["key"] ?? raw["id"]),
        name: Self.str(raw["name"]),
        api: api,
        type: type
      )
    }
  }

  /// 解析 cattv lives：group + channels(name + urls 多线路)。
  private func parseLives(data: Data) -> [LiveGroup] {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any],
          let lives = dict["lives"] as? [[String: Any]] else { return [] }
    return lives.compactMap { raw -> LiveGroup? in
      let groupName = Self.str(raw["group"])
      guard !groupName.isEmpty else { return nil }
      let channels = (raw["channels"] as? [[String: Any]] ?? []).compactMap { ch -> LiveChannel? in
        let name = Self.str(ch["name"])
        guard !name.isEmpty else { return nil }
        let urls = (ch["urls"] as? [Any] ?? []).compactMap { Self.str($0) }.filter {
          $0.hasPrefix("http://") || $0.hasPrefix("https://")
        }
        guard !urls.isEmpty else { return nil }
        return LiveChannel(name: name, urls: urls)
      }
      return LiveGroup(name: groupName, channels: channels)
    }
  }

  /// 解析 cattv parses（解析器）。
  private func parseParses(data: Data) -> [VodParse] {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any],
          let rows = dict["parses"] as? [[String: Any]] else { return [] }
    return rows.compactMap { raw -> VodParse? in
      let name = Self.str(raw["name"])
      let url = Self.str(raw["url"])
      guard !name.isEmpty, !url.isEmpty else { return nil }
      return VodParse(name: name, url: url)
    }
  }

  /// 解析 maccms `ac=list` 的 `class[]` 真实分类（对齐 V2 `_homeJson`）。
  /// JSON 用 type_id/type_name；XML 用 <class> 块。
  private func parseCategories(data: Data, isXML: Bool) -> [VodCategory] {
    if isXML {
      return XMLCategoriesParser().parse(data)
    }
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any] else { return [] }
    let rows = VodItem.asList(dict["class"])
    return rows.compactMap { raw -> VodCategory? in
      let name = VodItem.asString(raw["type_name"] ?? raw["name"])
      guard !name.isEmpty else { return nil }
      return VodCategory(id: VodItem.asString(raw["type_id"] ?? raw["id"]), name: name)
    }
  }

  /// 首页分类名：优先用源 `class[]` 的真实分类；源没给时从已加载内容聚合作兜底。
  /// 保序去重，最多 12 个，避免多源合并后分类爆炸。
  var realCategoryNames: [String] {
    if !vodCategories.isEmpty {
      return Array(vodCategories.map { $0.name }.prefix(12))
    }
    return Array(categories.prefix(12))
  }

  /// 按真实分类名精确匹配（不再用关键词 contains 模糊猜测，避免"喜剧片"被剧集吞）。
  func items(inCategory category: String) -> [VodItem] {
    guard !category.isEmpty, category != "全部" else { return items }
    return items.filter {
      $0.category.trimmingCharacters(in: .whitespacesAndNewlines) == category
        || $0.tag.trimmingCharacters(in: .whitespacesAndNewlines) == category
    }
  }

  // MARK: - maccms 列表拉取

  private func fetchAllItems(silent: Bool = false) {
    // 覆盖用户导入的全部源（原 12 个上限导致导入 50-60 个源只用到 12 个，内容不完整）。
    // 增量展示保证首屏不被最慢站点拖住；URLSession 内部按 host 限流，不会打满网络。
    let targets = Array(sites.prefix(80))
    guard !targets.isEmpty else {
      if !silent {
        DispatchQueue.main.async {
          self.state = .failed("未找到可用采集站，请到「我的 · 订阅源」添加")
        }
      }
      return
    }

    // 修复排序乱：按站点在配置中的固定索引位置归位，而不是按网络完成顺序 append。
    // 修复加载慢：每个站点一返回就增量合并展示，首个成功即离开 loading，不等最慢站点。
    let group = DispatchGroup()
    let lock = NSLock()
    var slotResults = [[VodItem]](repeating: [], count: targets.count)
    var collectedCategories: [VodCategory] = []

    // 按站点索引稳定归并 + 去重，生成展示顺序。
    func merged() -> [VodItem] {
      var seen: Set<String> = []
      var out: [VodItem] = []
      for slot in slotResults {
        for item in slot where seen.insert(item.id).inserted {
          out.append(item)
        }
      }
      return out
    }

    for (index, site) in targets.enumerated() {
      guard let url = endpoint(site: site, params: ["ac": "list"]) else { continue }
      let cacheKey = site.api + "|home"
      if let hit = cache[cacheKey], Date().timeIntervalSince(hit.date) < cacheTTL {
        lock.lock()
        slotResults[index] = hit.items
        let snapshot = merged()
        lock.unlock()
        DispatchQueue.main.async { [weak self] in self?.applyIncremental(snapshot, silent: silent) }
        continue
      }
      group.enter()
      NetworkClient.shared.fetchText(url.absoluteString, cacheKey: site.api + "|list", ttl: NetworkClient.TTL.list) { [weak self] text in
        defer { group.leave() }
        guard let strongSelf = self, let text, !text.isEmpty else { return }
        let data = Data(text.utf8)
        let parsed = site.isXML
          ? strongSelf.parseItemsXML(data: data, base: site.api)
          : strongSelf.parseItemsJSON(data: data, base: site.api)
        // 真实分类：与列表同一次 ac=list 响应里解析 class[]，按站点索引归并。
        let cats = strongSelf.parseCategories(data: data, isXML: site.isXML)
        lock.lock()
        collectedCategories.append(contentsOf: cats)
        lock.unlock()
        guard !parsed.isEmpty else { return }
        strongSelf.cache[cacheKey] = (date: Date(), items: parsed)
        lock.lock()
        slotResults[index] = parsed
        let snapshot = merged()
        lock.unlock()
        DispatchQueue.main.async { [weak self] in self?.applyIncremental(snapshot, silent: silent) }
      }
    }

    group.notify(queue: .main) { [weak self] in
      guard let strongSelf = self else { return }
      let final = merged()
      // 真实分类按 name 去重（保序），多源同名分类只保留一个。
      if !collectedCategories.isEmpty {
        var seenCat = Set<String>()
        let unique = collectedCategories.filter { seenCat.insert($0.name).inserted }
        strongSelf.vodCategories = unique
      }
      if !final.isEmpty {
        strongSelf.items = final
        strongSelf.persistCache()
      }
      if !silent {
        strongSelf.state = strongSelf.items.isEmpty ? .failed("暂时没有加载到内容，下拉重试") : .loaded
      }
    }
  }

  /// 增量应用：首个站点返回就把状态切到 loaded，后续站点继续追加内容。
  private func applyIncremental(_ newItems: [VodItem], silent: Bool) {
    guard !newItems.isEmpty else { return }
    items = newItems
    if !silent, case .loading = state { state = .loaded }
  }

  /// 拼接 maccms 采集参数。与 maccms.dart `_endpoint` 一致：保留原 query 再覆盖。
  private func endpoint(site: MaccmsSite, params: [String: String]) -> URL? {
    guard var comps = URLComponents(string: site.api) else { return nil }
    var query = comps.queryItems ?? []
    for (k, v) in params {
      query.removeAll { $0.name == k }
      query.append(URLQueryItem(name: k, value: v))
    }
    comps.queryItems = query
    return comps.url
  }

  private func parseItemsJSON(data: Data, base: String = "") -> [VodItem] {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any] else { return [] }
    // 容错 list：数组 / 单字典 / 混合都能解析（对齐 V2 `_asList`）。
    let list = VodItem.asList(dict["list"])
    return list.compactMap { raw -> VodItem? in
      guard var item = VodItem(json: raw) else { return nil }
      // V2 absolutePic：相对封面必须按站点 api 补全，否则列表不显示封面。
      if !base.isEmpty, !item.pic.hasPrefix("http") {
        item = VodItem(id: item.id, name: item.name,
                       pic: NetworkClient.absolutePic(item.pic, base: base),
                       remarks: item.remarks, category: item.category,
                       year: item.year, area: item.area, tag: item.tag)
      }
      return item
    }
  }

  /// 解析 maccms XML（`at/xml`）：用 XMLParser 提取 <video> 节点字段。
  private func parseItemsXML(data: Data, base: String = "") -> [VodItem] {
    let parser = XMLItemsParser()
    guard parser.parse(data) else { return [] }
    guard !base.isEmpty else { return parser.items }
    return parser.items.map { item in
      guard !item.pic.hasPrefix("http") else { return item }
      return VodItem(id: item.id, name: item.name,
                     pic: NetworkClient.absolutePic(item.pic, base: base),
                     remarks: item.remarks, category: item.category,
                     year: item.year, area: item.area, tag: item.tag)
    }
  }

  // MARK: - 搜索

  /// 跨站点搜索（ac=detail&wd），与 v2 `MaccmsApi.search` 一致。
  func search(keyword: String, done: @escaping ([VodItem]) -> Void) {
    let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { done([]); return }
    let targets = Array(sites.prefix(8))
    let group = DispatchGroup()
    var collected: [VodItem] = []
    let lock = NSLock()
    for site in targets {
      guard let url = endpoint(site: site, params: ["ac": "detail", "wd": q]) else { continue }
      group.enter()
      NetworkClient.shared.fetchText(
        url.absoluteString,
        cacheKey: site.api + "|search|" + q,
        ttl: NetworkClient.TTL.search
      ) { [weak self] text in
        defer { group.leave() }
        guard let strongSelf = self, let text, !text.isEmpty else { return }
        let data = Data(text.utf8)
        let parsed = site.isXML
          ? strongSelf.parseItemsXML(data: data, base: site.api)
          : strongSelf.parseItemsJSON(data: data, base: site.api)
        lock.lock(); collected.append(contentsOf: parsed); lock.unlock()
      }
    }
    group.notify(queue: .main) {
      var seen: Set<String> = []
      done(collected.filter { seen.insert($0.id).inserted })
    }
  }

  // MARK: - 详情 / 选集（cattv 交互：进详情 → 选线路 → 选集 → 系统播放器）

  /// 跨站点取详情：同一 ids 并行请求，首个带播放线路的站点立即回调（等价「寻找片源」）。
  /// 性能关键：不等全部 8 个站点（最慢 8s），谁先返回可用线路就用谁，进详情更快。
  func detail(for id: String, done: @escaping (VodDetail?) -> Void) {
    let targets = Array(sites.prefix(8))
    guard !targets.isEmpty, !id.isEmpty else { done(nil); return }
    let group = DispatchGroup()
    let lock = NSLock()
    var delivered = false

    func deliver(_ detail: VodDetail?) {
      lock.lock()
      if delivered { lock.unlock(); return }
      delivered = true
      lock.unlock()
      DispatchQueue.main.async { done(detail) }
    }

    for site in targets {
      guard let url = endpoint(site: site, params: ["ac": "detail", "ids": id]) else { continue }
      group.enter()
      NetworkClient.shared.fetchText(
        url.absoluteString,
        cacheKey: site.api + "|detail|" + id,
        ttl: NetworkClient.TTL.detail
      ) { [weak self] text in
        defer { group.leave() }
        guard let strongSelf = self, let text, !text.isEmpty else { return }
        let data = Data(text.utf8)
        let parsed = site.isXML
          ? strongSelf.parseDetailXML(data: data, fallbackID: id, base: site.api)
          : strongSelf.parseDetailJSON(data: data, fallbackID: id, base: site.api)
        guard let detail = parsed, !detail.lines.isEmpty else { return }
        deliver(detail)
      }
    }
    // 全部站点都无可用线路时才回调 nil（此时尚未成功过）。
    group.notify(queue: .main) {
      lock.lock()
      let hasResult = delivered
      lock.unlock()
      if !hasResult { done(nil) }
    }
  }

  private func parseDetailJSON(data: Data, fallbackID: String, base: String = "") -> VodDetail? {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any],
          let list = dict["list"] as? [[String: Any]],
          let row = list.first else { return nil }
    let rawPic = Self.str(row["vod_pic"] ?? row["pic"])
    return VodDetail(
      id: Self.str(row["vod_id"] ?? fallbackID),
      name: Self.str(row["vod_name"] ?? row["name"] ?? "未命名"),
      pic: base.isEmpty ? rawPic : NetworkClient.absolutePic(rawPic, base: base),
      content: Self.str(row["vod_content"] ?? row["content"]),
      remarks: Self.str(row["vod_remarks"] ?? row["remarks"]),
      lines: Self.parseLines(from: Self.str(row["vod_play_from"] ?? row["play_from"]),
                             text: Self.str(row["vod_play_url"] ?? row["play_url"]))
    )
  }

  private func parseDetailXML(data: Data, fallbackID: String, base: String = "") -> VodDetail? {
    let parser = XMLDetailParser(fallbackID: fallbackID)
    guard parser.parse(data) else { return nil }
    guard var detail = parser.detail, !base.isEmpty, !detail.pic.hasPrefix("http") else { return parser.detail }
    detail = VodDetail(id: detail.id, name: detail.name,
                       pic: NetworkClient.absolutePic(detail.pic, base: base),
                       content: detail.content, remarks: detail.remarks, lines: detail.lines)
    return detail
  }

  /// maccms 线路格式：from = "线路A$$$线路B"；url = "第1集$http...#第2集$http...$$$..."。
  fileprivate static func parseLines(from: String, text: String) -> [VodPlayLine] {
    guard !text.isEmpty else { return [] }
    let froms = from.components(separatedBy: "$$$")
    let blocks = text.components(separatedBy: "$$$")
    var lines: [VodPlayLine] = []
    for (i, block) in blocks.enumerated() {
      let rawName = i < froms.count
        ? froms[i].trimmingCharacters(in: .whitespacesAndNewlines) : ""
      let lineName = rawName.isEmpty ? "线路 \(i + 1)" : rawName
      var episodes: [VodEpisode] = []
      for segment in block.components(separatedBy: "#") {
        let piece = segment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !piece.isEmpty else { continue }
        var epName = ""
        var epURL = piece
        if let dollar = piece.firstIndex(of: "$") {
          epName = String(piece[..<dollar]).trimmingCharacters(in: .whitespacesAndNewlines)
          epURL = String(piece[piece.index(after: dollar)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard epURL.hasPrefix("http") || epURL.hasPrefix("file") else { continue }
        episodes.append(VodEpisode(
          name: epName.isEmpty ? "第 \(episodes.count + 1) 集" : epName,
          url: epURL
        ))
      }
      if !episodes.isEmpty {
        lines.append(VodPlayLine(name: lineName, episodes: episodes))
      }
    }
    return lines
  }

  // MARK: - 网络

  /// 统一走 NetworkClient：放行自签证书、GBK 解码、okhttp UA、失败重试。
  private func fetchData(url: URL, done: @escaping (Data?) -> Void) {
    NetworkClient.shared.fetchData(url.absoluteString, done: done)
  }

  private static func str(_ v: Any?) -> String {
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return n.stringValue }
    return ""
  }
}

// MARK: - maccms XML 解析器

/// 轻量 XMLParser 委托：按 <video> 节点收集 vod_* 字段。
private final class XMLItemsParser: NSObject, XMLParserDelegate {
  private(set) var items: [VodItem] = []
  private var current: [String: String] = [:]
  private var element = ""

  func parse(_ data: Data) -> Bool {
    let parser = XMLParser(data: data)
    parser.delegate = self
    return parser.parse()
  }

  func parser(_ parser: XMLParser, didStartElement name: String,
              namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String] = [:]) {
    element = name.lowercased()
    if element == "video" { current = [:] }
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) {
    guard !element.isEmpty else { return }
    current[element] = (current[element] ?? "") + string
  }

  func parser(_ parser: XMLParser, didEndElement name: String,
              namespaceURI: String?, qualifiedName qName: String?) {
    if name.lowercased() == "video" {
      let value: (String) -> String = { key in
        self.current[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      }
      let id = value("vod_id")
      if !id.isEmpty {
        items.append(VodItem(
          id: id,
          name: value("vod_name").isEmpty ? "未命名" : value("vod_name"),
          pic: value("vod_pic"),
          remarks: value("vod_remarks"),
          category: value("type_name").isEmpty ? value("vod_class") : value("type_name"),
          year: value("vod_year"),
          area: value("vod_area"),
          tag: value("vod_tag")
        ))
      }
      current = [:]
    }
    element = ""
  }
}

/// 详情 XML 解析器：提取 vod_* / play_* 字段，线路解析复用 TVRepository.parseLines。
private final class XMLDetailParser: NSObject, XMLParserDelegate {
  private(set) var detail: VodDetail?
  private var current: [String: String] = [:]
  private var element = ""
  private let fallbackID: String

  init(fallbackID: String) { self.fallbackID = fallbackID }

  func parse(_ data: Data) -> Bool {
    let parser = XMLParser(data: data)
    parser.delegate = self
    return parser.parse()
  }

  func parser(_ parser: XMLParser, didStartElement name: String,
              namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String] = [:]) {
    element = name.lowercased()
    if element == "video" { current = [:] }
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) {
    guard !element.isEmpty else { return }
    current[element] = (current[element] ?? "") + string
  }

  func parser(_ parser: XMLParser, didEndElement name: String,
              namespaceURI: String?, qualifiedName qName: String?) {
    if name.lowercased() == "video" {
      let value: ([String]) -> String = { keys in
        for key in keys {
          let s = self.current[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
          if !s.isEmpty { return s }
        }
        return ""
      }
      let id = value(["vod_id", "id"])
      let name = value(["vod_name", "name"])
      detail = VodDetail(
        id: id.isEmpty ? fallbackID : id,
        name: name.isEmpty ? "未命名" : name,
        pic: value(["vod_pic", "pic"]),
        content: value(["vod_content", "content"]),
        remarks: value(["vod_remarks", "remarks"]),
        lines: TVRepository.parseLines(from: value(["vod_play_from", "play_from"]),
                                       text: value(["vod_play_url", "play_url"]))
      )
      current = [:]
    }
    element = ""
  }
}

/// XML 分类解析器：从 `<class><id>..</id><name>..</name></class>` 提取真实分类。
/// 对齐 V2 `_homeXml` 的 classBlock 解析，兼容 `<type_id>/<type_name>` 字段名。
private final class XMLCategoriesParser: NSObject, XMLParserDelegate {
  private(set) var categories: [VodCategory] = []
  private var current: [String: String] = [:]
  private var element = ""
  private var inClass = false

  func parse(_ data: Data) -> [VodCategory] {
    let parser = XMLParser(data: data)
    parser.delegate = self
    parser.parse()
    return categories
  }

  func parser(_ parser: XMLParser, didStartElement name: String,
              namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String] = [:]) {
    let lower = name.lowercased()
    element = lower
    if lower == "class" { current = [:]; inClass = true }
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) {
    guard !element.isEmpty else { return }
    current[element] = (current[element] ?? "") + string
  }

  func parser(_ parser: XMLParser, didEndElement name: String,
              namespaceURI: String?, qualifiedName qName: String?) {
    let lower = name.lowercased()
    if lower == "class", inClass {
      let id = (current["type_id"] ?? current["id"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let label = (current["type_name"] ?? current["name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      if !label.isEmpty { categories.append(VodCategory(id: id, name: label)) }
      current = [:]
      inClass = false
    }
    element = ""
  }
}
