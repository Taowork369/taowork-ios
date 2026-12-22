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

/// 同一部片在其它站点的可用身份，供详情页全源线路聚合使用。
struct VodSourceRef: Identifiable, Hashable, Codable {
  let siteApi: String
  let vodId: String
  let siteName: String
  var id: String { siteApi + "|" + vodId }
}

/// 一条影片条目。字段映射与 maccms.dart `_itemsJson` 一致。
struct VodItem: Identifiable, Hashable, Codable {
  let id: String
  let name: String
  /// 可变：解析时按站点补齐相对路径 / 从基线继承更好封面。
  var pic: String
  let remarks: String
  let category: String
  let year: String
  let area: String
  let tag: String
  /// 该条目来自哪个采集站（maccms api 地址），空串兼容旧缓存 / 旧 watch_history。
  var siteApi: String
  var siteName: String
  /// 跨站归并时命中的其它源身份。
  var altSources: [VodSourceRef]

  init(id: String, name: String, pic: String, remarks: String,
       category: String, year: String, area: String, tag: String,
       siteApi: String = "", siteName: String = "",
       altSources: [VodSourceRef] = []) {
    self.id = id
    self.name = name
    self.pic = pic
    self.remarks = remarks
    self.category = category
    self.year = year
    self.area = area
    self.tag = tag
    self.siteApi = siteApi
    self.siteName = siteName
    self.altSources = altSources
  }

  init?(json: [String: Any]) {
    let identifier = Self.firstString(json["vod_id"], json["id"])
    guard !identifier.isEmpty else { return nil }
    id = identifier
    let resolvedName = Self.firstString(json["vod_name"], json["name"], json["title"])
    name = resolvedName.isEmpty ? "未命名" : resolvedName
    pic = Self.firstString(json["vod_pic"], json["pic"], json["vod_pic_thumb"],
                           json["vod_pic_slide"], json["pic_thumb"],
                           json["small_pic"], json["vod_pic_ori"])
    remarks = Self.firstString(json["vod_remarks"], json["remarks"], json["type_name"], json["note"])
    category = Self.firstString(json["type_name"], json["vod_class"], json["category"], json["type"])
    year = Self.firstString(json["vod_year"], json["year"])
    area = Self.firstString(json["vod_area"], json["area"])
    tag = Self.firstString(json["vod_tag"], json["tag"], json["vod_class"])
    siteApi = ""
    siteName = ""
    altSources = []
  }

  enum CodingKeys: String, CodingKey {
    case id, name, pic, remarks, category, year, area, tag, siteApi, siteName, altSources
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    name = try c.decodeIfPresent(String.self, forKey: .name) ?? "未命名"
    pic = try c.decodeIfPresent(String.self, forKey: .pic) ?? ""
    remarks = try c.decodeIfPresent(String.self, forKey: .remarks) ?? ""
    category = try c.decodeIfPresent(String.self, forKey: .category) ?? ""
    year = try c.decodeIfPresent(String.self, forKey: .year) ?? ""
    area = try c.decodeIfPresent(String.self, forKey: .area) ?? ""
    tag = try c.decodeIfPresent(String.self, forKey: .tag) ?? ""
    // 兼容旧缓存 / 旧 watch_history：缺字段一律回退空。
    siteApi = try c.decodeIfPresent(String.self, forKey: .siteApi) ?? ""
    siteName = try c.decodeIfPresent(String.self, forKey: .siteName) ?? ""
    altSources = try c.decodeIfPresent([VodSourceRef].self, forKey: .altSources) ?? []
  }

  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    try c.encode(name, forKey: .name)
    try c.encode(pic, forKey: .pic)
    try c.encode(remarks, forKey: .remarks)
    try c.encode(category, forKey: .category)
    try c.encode(year, forKey: .year)
    try c.encode(area, forKey: .area)
    try c.encode(tag, forKey: .tag)
    try c.encode(siteApi, forKey: .siteApi)
    try c.encode(siteName, forKey: .siteName)
    try c.encode(altSources, forKey: .altSources)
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

  /// 多候选字段取第一个有效值：跳过 nil / NSNull / 空串 / 纯空白。
  /// 关键：V2 Dart 的 `??` 对 null 会回退，Swift 的 `??` 不会回退 NSNull / ""。
  static func firstString(_ candidates: Any?...) -> String {
    for value in candidates {
      guard let value, !(value is NSNull) else { continue }
      let text = asString(value).trimmingCharacters(in: .whitespacesAndNewlines)
      if !text.isEmpty { return text }
    }
    return ""
  }

  func withPic(_ newPic: String) -> VodItem {
    VodItem(id: id, name: name, pic: newPic, remarks: remarks, category: category,
            year: year, area: area, tag: tag,
            siteApi: siteApi, siteName: siteName, altSources: altSources)
  }

  func withAltSources(_ refs: [VodSourceRef]) -> VodItem {
    VodItem(id: id, name: name, pic: pic, remarks: remarks, category: category,
            year: year, area: area, tag: tag,
            siteApi: siteApi, siteName: siteName, altSources: refs)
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
  /// F6：真实分类缓存，冷启动 chips 不跳变；旧缓存缺字段视为空。
  let vodCategories: [VodCategory]?

  enum CodingKeys: String, CodingKey {
    case sites, liveGroups, parses, sourceName, embeddedLiveGroups, manualLiveGroups, vodCategories
  }

  init(sites: [MaccmsSite], liveGroups: [LiveGroup], parses: [VodParse],
       sourceName: String, embeddedLiveGroups: [LiveGroup], manualLiveGroups: [LiveGroup],
       vodCategories: [VodCategory]? = nil) {
    self.sites = sites
    self.liveGroups = liveGroups
    self.parses = parses
    self.sourceName = sourceName
    self.embeddedLiveGroups = embeddedLiveGroups
    self.manualLiveGroups = manualLiveGroups
    self.vodCategories = vodCategories
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    sites = try c.decode([MaccmsSite].self, forKey: .sites)
    liveGroups = try c.decode([LiveGroup].self, forKey: .liveGroups)
    parses = try c.decode([VodParse].self, forKey: .parses)
    sourceName = try c.decode(String.self, forKey: .sourceName)
    embeddedLiveGroups = try c.decodeIfPresent([LiveGroup].self, forKey: .embeddedLiveGroups)
    manualLiveGroups = try c.decodeIfPresent([LiveGroup].self, forKey: .manualLiveGroups)
    vodCategories = try c.decodeIfPresent([VodCategory].self, forKey: .vodCategories)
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
/// 全源聚合后同名线路会来自不同站点，id 必须跨源稳定唯一。
struct VodPlayLine: Identifiable, Hashable {
  let name: String
  let episodes: [VodEpisode]
  var sourceApi: String = ""
  var sourceName: String = ""
  var id: String {
    "\(sourceApi)|\(name)|\(episodes.first?.url ?? "")"
  }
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
  /// 源注册表版本号：每次增删源都递增，驱动订阅页 cards 重算。
  /// savedSources()/savedLiveSources() 直接读 UserDefaults，不经过 @Published，
  /// 过去删源只写 plist 不触发视图刷新，卡片还在 → 用户以为「删不掉」。
  @Published private(set) var sourceRevision: Int = 0

  /// 新键：订阅源列表（JSON 数组 [{name,input}]）。保留 v2 的 tv_source_registry 读取兼容。
  private let registryKey = "tv_source_registry"
  private let activeSourceKey = "tv3_active_source"
  private let activeLiveSourceKey = "tv3_active_live_source"
  private let legacyKey = "tv_maccms_sites"
  private var cache: [String: (date: Date, items: [VodItem])] = [:]
  /// 列表 TTL 对齐 V2（3 分钟），减少重复网络等待。
  private let cacheTTL: TimeInterval = 180

  // MARK: - 加载性能止血状态

  /// 代际 token：reload / reloadAll / 小豆 reload 不叠加，旧回调全部作废。
  private var loadGeneration: UInt64 = 0
  private var liveGeneration: UInt64 = 0
  /// 直播源解析结果常驻内存：慢源晚到可补上，空结果不覆盖已成功的历史频道。
  private var liveResults: [String: [LiveGroup]] = [:]
  /// 失败站点内存退避 60s + 0…30s 随机抖动；抖动在写入失败时刻固定，避免每次读取变化。
  private var failedSites: [String: Date] = [:]
  private let siteBackoff: TimeInterval = 60
  /// 合并 / 持久化全部离开主线程；persistWork 做 1.5s 防抖，避免多源回调反复编码落盘。
  private let computeQueue = DispatchQueue(label: "com.taowork.tv.compute", qos: .utility)
  private let persistQueue = DispatchQueue(label: "com.taowork.tv.persist", qos: .utility)
  private var persistWork: DispatchWorkItem?
  /// 分类过滤索引：items 变化时算一次，避免每次 items 变化全表 filter。
  private var categoryIndex: [String: [VodItem]] = [:]
  /// 增量快照节流：主线程 280ms 合并多次 apply，只写一次 items。
  private var pendingApply: [VodItem]?
  private var pendingApplySilent = false
  private var applyWork: DispatchWorkItem?
  /// 全量重载防抖：导入 / 选源 / 点 TV / 小豆指令可能在同一瞬间各自触发 reload，
  /// 70+ 条源时每次 reload 都是上百站点的请求洪流；300ms 内合并为一次，杜绝叠加。
  private var reloadCoalesceWork: DispatchWorkItem?
  /// 硬上限：多源场景下站点与条目无节制增长会把主线程 UI（分类索引 / 封面墙）拖垮。
  private let maxFetchSites = 30       // 每轮实际拉取的采集站上限
  private let maxDisplayItems = 4000   // 展示条目上限，超出截断，保证 body 重算可控
  /// 本轮已调度拉取的站点（静默刷新用于补拉新增站）。
  private var fetchedSiteAPIs: Set<String> = []
  /// 全源线路聚合缓存（按规范化片名，5 分钟）与请求代际。
  /// 聚合详情顺带回传的主站元信息（简介 / 大封面），首包到达即可渐进显示。
  struct AggregateMeta {
    var content: String = ""
    var pic: String = ""
    var hasValue: Bool { !content.isEmpty || !pic.isEmpty }
  }
  private struct AggregateCacheEntry {
    let at: Date
    let lines: [VodPlayLine]
    let meta: AggregateMeta
  }
  private var aggregateCache: [String: AggregateCacheEntry] = [:]
  private var aggregateGeneration: UInt64 = 0

  // 持久化缓存：配置解析结果 + 影片列表落 UserDefaults，实现秒开 + 离线可见。
  private let configCacheKey = "tv3_config_cache"
  private let itemsCacheKey = "tv3_items_cache"
  private let cacheTimeKey = "tv3_cache_time"
  private let liveURLsKey = "tv3_live_urls"  // m3u/txt 直播源地址（对齐 V2 tv_live_urls）
  private let refreshInterval: TimeInterval = 180  // 3 分钟后台静默刷新
  /// items 缓存版本号：旧格式（裸数组）仍可读，但会做质量校验。
  private let itemsCacheVersion = 2
  private struct CachedItems: Codable {
    let version: Int
    let items: [VodItem]
  }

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
  /// 启动止血：JSONDecoder 解码缓存放到后台队列，绝不在首帧主线程同步解码几千条 items
  /// （此前启动黑屏数秒、进入后卡首页的主因）。解码完回主线程一次性赋值并刷新。
  func loadIfNeeded() {
    if case .idle = state {
      state = .loading
      let startGen = loadGeneration
      DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        guard let self else { return }
        let snapshot = self.decodeCacheSnapshot()
        DispatchQueue.main.async {
          // 期间若发生清空数据 / 强制 reload 提升代际，放弃这次旧快照，避免旧数据复活。
          guard case .loading = self.state, self.loadGeneration == startGen else { return }
          if self.applyCacheSnapshot(snapshot) {
            self.state = .loaded
            self.refreshIfStale(force: false)
          } else {
            // 无缓存必须走非静默 reload：未导入源时落到明确的引导失败态，绝不停在 loading。
            self.reload()
          }
        }
      }
    }
  }

  /// 强制刷新（下拉 / 用户主动）。不内置任何源：未导入时给出明确引导。
  func reload() {
    // 真刷新发起即作废排队中的防抖重载，避免同一批源被拉两次。
    reloadCoalesceWork?.cancel()
    reloadCoalesceWork = nil
    let saved = activeSources()
    let gen = nextGeneration()
    // 已有内容刷新时保持旧列表可见，绝不整页打回骨架屏。
    if items.isEmpty { state = .loading }
    fetchedSiteAPIs = []
    guard !saved.isEmpty else {
      // 没有点播配置：仍要刷新手动 m3u 直播源（对齐 V2：直播与点播互不依赖）。
      loadLiveChannels { }
      state = items.isEmpty ? .failed("尚未导入订阅源，请到「我的 · 订阅源」导入") : .loaded
      return
    }
    resolveAllConfigs(from: saved, generation: gen) { [weak self] in
      guard let strongSelf = self, strongSelf.loadGeneration == gen else { return }
      if strongSelf.sites.isEmpty && strongSelf.liveGroups.isEmpty {
        // 配置拉取失败但只要缓存有内容，就保持可用，不把用户踢到失败态。
        if strongSelf.items.isEmpty {
          strongSelf.state = .failed("订阅源不可用，请在「我的 · 订阅源」更换或添加")
        } else {
          strongSelf.state = .loaded
        }
      } else {
        strongSelf.fetchAllItems(silent: false, generation: gen)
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

  /// 静默刷新：先用缓存 sites 立刻拉列表，同时后台校验配置；有新增站点再补拉。
  private func reload(silent: Bool) {
    let saved = activeSources()
    guard !saved.isEmpty else { return }  // 未导入源：静默刷新直接跳过。
    let gen = nextGeneration()
    if !silent { state = .loading }
    fetchedSiteAPIs = []
    if silent, !sites.isEmpty {
      fetchAllItems(silent: true, generation: gen)
    }
    // 记下预拉阶段已覆盖的站点，配置解析后据此判断是否真的出现新站。
    let prefetchedAPIs = fetchedSiteAPIs
    resolveAllConfigs(from: saved, generation: gen) { [weak self] in
      guard let strongSelf = self, strongSelf.loadGeneration == gen else { return }
      if strongSelf.sites.isEmpty && strongSelf.liveGroups.isEmpty {
        // 静默刷新失败：保留缓存内容，不打扰用户。
        if strongSelf.items.isEmpty, !silent {
          strongSelf.state = .failed("订阅源不可用，请在「我的 · 订阅源」更换或添加")
        }
        return
      }
      // 已有预拉（旧站缓存）且配置解析出新站时，必须在新代际里做一次全量拉取：
      // 旧代际回调会被 gen == loadGeneration 丢弃，避免两套 slotResults/baseline 并行互相覆盖。
      let hasNewSites = strongSelf.sites.contains { !prefetchedAPIs.contains($0.api) }
      if silent && !prefetchedAPIs.isEmpty && hasNewSites {
        let gen2 = strongSelf.nextGeneration()
        strongSelf.fetchAllItems(silent: true, generation: gen2)
      } else if !silent || prefetchedAPIs.isEmpty {
        // 冷启动没有预拉时仍需首次拉取；已有预拉且无新站时什么都不做。
        strongSelf.fetchAllItems(silent: silent, generation: gen)
      }
    }
  }

  private func nextGeneration() -> UInt64 {
    loadGeneration += 1
    return loadGeneration
  }

  // MARK: - 持久化缓存

  /// 后台解码缓存快照：只做 Data → 值类型的重活，不碰任何 @Published 状态。
  /// 这样首帧主线程不再同步解码几千条 items（启动黑屏 / 卡首页的根因）。
  private struct CacheSnapshot {
    var config: CachedConfig?
    var items: [VodItem]?
  }

  private func decodeCacheSnapshot() -> CacheSnapshot {
    let defaults = UserDefaults.standard
    var snapshot = CacheSnapshot()
    if let data = defaults.data(forKey: configCacheKey) {
      snapshot.config = try? JSONDecoder().decode(CachedConfig.self, from: data)
    }
    if let data = defaults.data(forKey: itemsCacheKey) {
      // 新格式带版本号；旧格式裸数组仍兼容，但应用时做质量校验。
      if let box = try? JSONDecoder().decode(CachedItems.self, from: data),
         box.version == itemsCacheVersion {
        snapshot.items = box.items
      } else {
        snapshot.items = try? JSONDecoder().decode([VodItem].self, from: data)
      }
    }
    return snapshot
  }

  /// 主线程应用已解码的快照：只做轻量赋值，不再有任何 JSON 解码。
  private func applyCacheSnapshot(_ snapshot: CacheSnapshot) -> Bool {
    var restored = false
    if let dict = snapshot.config {
      sites = dict.sites
      parses = dict.parses
      sourceName = dict.sourceName
      if let cats = dict.vodCategories { vodCategories = cats }  // F6 冷启动 chips 不跳变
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
    if let candidates = snapshot.items, !candidates.isEmpty {
      let cachedPics = candidates.filter { !$0.pic.isEmpty }.count
      let currentPics = items.filter { !$0.pic.isEmpty }.count
      // 全无封面的坏缓存绝不覆盖已有的好数据（用户反馈「轮播短暂出现后变占位图」）。
      if cachedPics > 0 || currentPics == 0 {
        assignItems(candidates)
        restored = true
      }
    }
    return restored
  }

  /// 持久化防抖：主线程只取值类型快照，1.5s 后在私有队列编码并写 UserDefaults。
  /// 多源回调密集到达时只落一次盘，JSON 编解码绝不占主线程。
  private func schedulePersist() {
    let config = CachedConfig(sites: sites, liveGroups: liveGroups, parses: parses,
                              sourceName: sourceName,
                              embeddedLiveGroups: embeddedLiveGroups,
                              manualLiveGroups: manualLiveGroups,
                              vodCategories: vodCategories)
    let box = CachedItems(version: itemsCacheVersion, items: items)
    let stamp = Date().timeIntervalSince1970
    persistWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.persistQueue.async {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(config) { defaults.set(data, forKey: self.configCacheKey) }
        if let data = try? JSONEncoder().encode(box) { defaults.set(data, forKey: self.itemsCacheKey) }
        defaults.set(stamp, forKey: self.cacheTimeKey)
      }
    }
    persistWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
  }

  /// 统一赋值入口：items 变化时同步重建分类索引，避免每次筛选全表 filter。
  private func assignItems(_ newValue: [VodItem]) {
    // 多源合并后条目可达上万；超上限直接截断，避免分类索引与封面墙把主线程拖垮。
    let capped = newValue.count > maxDisplayItems ? Array(newValue.prefix(maxDisplayItems)) : newValue
    items = capped
    entryCoverCache.removeAll()  // items 变化 → 入口代表封面失效，下一帧重算一次。
    var index: [String: [VodItem]] = ["全部": capped]
    for item in capped {
      let category = item.category.trimmingCharacters(in: .whitespacesAndNewlines)
      if !category.isEmpty {
        if index[category] == nil { index[category] = [] }
        index[category]?.append(item)
      }
      let tag = item.tag.trimmingCharacters(in: .whitespacesAndNewlines)
      if !tag.isEmpty, tag != category {
        if index[tag] == nil { index[tag] = [] }
        index[tag]?.append(item)
      }
    }
    categoryIndex = index
  }

  /// 清空缓存（卸载源 / 一键清空时调用）。
  func clearCache() {
    persistWork?.cancel()
    persistWork = nil
    let defaults = UserDefaults.standard
    defaults.removeObject(forKey: configCacheKey)
    defaults.removeObject(forKey: itemsCacheKey)
    defaults.removeObject(forKey: cacheTimeKey)
    cache.removeAll()
    failedSites.removeAll()
    aggregateCache.removeAll()
    aggregateGeneration += 1
    entryCoverCache.removeAll()
    NetworkClient.shared.clearCache()
    liveResults.removeAll()
    embeddedLiveGroups = []
    manualLiveGroups = []
    mergeLiveGroups()
  }

  /// 一键清空数据时调用：内存态与持久化一起复位，防止旧数据从内存"复活"。
  func resetForDataClear() {
    loadGeneration += 1
    liveGeneration += 1
    aggregateGeneration += 1
    applyWork?.cancel()
    applyWork = nil
    persistWork?.cancel()
    persistWork = nil
    pendingApply = nil
    fetchedSiteAPIs = []
    failedSites.removeAll()
    aggregateCache.removeAll()
    liveResults.removeAll()
    categoryIndex = [:]
    assignItems([])
    sites = []
    parses = []
    vodCategories = []
    sourceName = ""
    embeddedLiveGroups = []
    manualLiveGroups = []
    mergeLiveGroups()
    // 清空后回到明确的"未导入"引导态，而不是 .idle 空转。
    state = .failed("尚未导入订阅源，请到「我的 · 订阅源」导入")
  }

  // MARK: - 订阅源管理（我的 · 订阅源 页面调用）

  /// 已保存的订阅源。兼容三种历史格式：新数组、v2 的 tv_source_registry、v2 的 tv_maccms_sites。
  func savedSources() -> [TVSource] {
    let defaults = UserDefaults.standard
    // 1) 新格式：[{name,input}]。新键一旦存在就以它为准：解析为 [] 表示用户已删空，
    //    绝不能回退到旧格式把"已删除"的源又读回来（删空后旧缓存/旧键复活的根因）。
    if let raw = defaults.string(forKey: registryKey) {
      if let data = raw.data(using: .utf8),
         let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
        let list = arr.compactMap { d -> TVSource? in
          guard let input = d["input"] as? String, !input.isEmpty else { return nil }
          return TVSource(name: (d["name"] as? String) ?? "订阅源", input: input)
        }
        return list
      }
      // 新键有值但解析失败：同样不回退，避免脏数据触发旧源复活。
      return []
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
    // 源注册表变更 → 递增版本号，订阅页 @ObservedObject 收到通知后重算 cards。
    sourceRevision += 1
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
    requestReloadAll(immediate: true)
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
    requestReloadAll(immediate: true)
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
    NetworkClient.shared.removeCache(forKey: "live|" + url)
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
    // 精确清掉被删源的配置缓存，防止重载时从缓存复活已删源。
    for input in inputs { NetworkClient.shared.removeCache(forKey: "config|" + input) }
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
      assignItems([]); sites = []; parses = []; sourceName = ""
      clearCache()
      state = .failed("尚未导入订阅源，请到「我的 · 订阅源」导入")
    } else {
      // 删除后只读本地源列表刷新：走防抖入口，避免删除瞬间对剩余几十个站点发起请求洪流
      // （此前直接 reloadAll 造成订阅页卡死、"点了删不掉"的假象）。
      requestReloadAll()
    }
  }

  /// 批量删除直播源。
  func removeLiveSources(urls: [String]) {
    var list = savedLiveSources()
    list.removeAll { urls.contains($0.url) }
    for url in urls { NetworkClient.shared.removeCache(forKey: "live|" + url) }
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
    sourceRevision += 1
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
    liveGeneration += 1
    let gen = liveGeneration
    let sources = activeLiveSources()
    let lock = NSLock()
    var doneCalled = false

    /// doneOnce 只保证回调一次；超时不再写入空结果，也不持久化。
    func callDoneOnce() {
      lock.lock()
      guard !doneCalled else { lock.unlock(); return }
      doneCalled = true
      lock.unlock()
      DispatchQueue.main.async { done() }
    }

    func applyOnMain(_ work: @escaping () -> Void) {
      DispatchQueue.main.async { [weak self] in
        guard let self, self.liveGeneration == gen else { callDoneOnce(); return }
        work()
        callDoneOnce()
      }
    }

    guard !sources.isEmpty else {
      // 删除最后一个源后清空残留；这是唯一允许清空的路径。
      applyOnMain {
        self.manualLiveGroups = []
        self.mergeLiveGroups()
        self.schedulePersist()
      }
      return
    }

    for source in sources {
      guard let url = URL(string: source.url) else { continue }
      fetchData(
        url: url,
        cacheKey: "live|" + source.url,
        ttl: NetworkClient.TTL.config,
        priority: .interactive,
        timeout: 8,
        retries: 0
      ) { [weak self] data in
        guard let self, self.liveGeneration == gen else { return }
        // 对齐 V2 原生 GB18030 解码：国内直播 m3u 多为 GBK 中文。
        var parsed: [LiveGroup] = []
        if let data {
          let text = NetworkClient.decode(data)
          parsed = Self.parseM3UGroups(text, sourceName: source.name, sourceURL: source.url)
          // 单条 m3u8 直链：解析不出频道时把该地址本身作为一个频道，避免"添加后消失"。
          if parsed.isEmpty && Self.isSingleStreamURL(source.url) {
            let ch = LiveChannel(name: source.name, urls: [source.url],
                                 sourceName: source.name, sourceURL: source.url)
            parsed = [LiveGroup(name: source.name.isEmpty ? "直播" : source.name, channels: [ch])]
          }
        }
        // 空结果不覆盖已有成功结果；慢源晚到仍会补进 liveResults 并重建。
        guard !parsed.isEmpty else { return }
        lock.lock()
        self.liveResults[source.url] = parsed
        lock.unlock()
        applyOnMain { self.rebuildManualLiveGroups() }
      }
    }

    // 12s 总超时只释放 done：不用空结果覆盖 manualLiveGroups，也不写持久化。
    DispatchQueue.main.asyncAfter(deadline: .now() + 12) { callDoneOnce() }
  }

  /// 按当前生效直播源顺序，用 liveResults + 各源历史频道重建手动分组。
  private func rebuildManualLiveGroups() {
    let sources = activeLiveSources()
    let activeURLs = Set(sources.map { $0.url })
    var byName: [String: [LiveChannel]] = [:]
    var order: [String] = []

    func append(_ group: LiveGroup, channels: [LiveChannel]) {
      if byName[group.name] == nil { order.append(group.name) }
      byName[group.name, default: []].append(contentsOf: channels)
    }

    // 历史频道只保留仍属于生效源的，避免删源后"复活"。
    for group in manualLiveGroups {
      let kept = group.channels.filter { activeURLs.contains($0.sourceURL) }
      if !kept.isEmpty { append(group, channels: kept) }
    }
    // 最新结果按源顺序叠加；mergeLiveGroups 会按频道 id 去重。
    for source in sources {
      guard let parsed = liveResults[source.url] else { continue }
      for group in parsed { append(group, channels: group.channels) }
    }
    manualLiveGroups = order.compactMap { name in
      guard let channels = byName[name], !channels.isEmpty else { return nil }
      return LiveGroup(name: name, channels: channels)
    }
    mergeLiveGroups()
    schedulePersist()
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
    fetchData(url: url, priority: .interactive, timeout: 4, retries: 0) { [weak self] data in
      guard let strongSelf = self, let data else {
        done(false, false, "无法连接或源已失效")
        return
      }
      let text = NetworkClient.decode(data)
      let stripped = text.trimmingCharacters(in: .whitespacesAndNewlines)
      let isConfig = stripped.hasPrefix("{") || stripped.hasPrefix("[")
      let channelCount = Self.parseM3UGroups(text).reduce(0, { $0 + $1.channels.count })
      if isConfig {
        // 点播配置：写穿缓存，随后的 reloadAll 直接命中，不再二次下载。
        NetworkClient.shared.store(data, forKey: "config|" + trimmed, ttl: NetworkClient.TTL.config)
        strongSelf.addSource(name: name, input: trimmed)
        done(true, false, "点播配置")
      } else if channelCount > 0 || Self.isSingleStreamURL(trimmed) || hintM3U {
        // M3U 直播列表（含动态输出）、单条 m3u8 直链，或后缀/关键词已判定为直播源。
        NetworkClient.shared.store(data, forKey: "live|" + trimmed, ttl: NetworkClient.TTL.config)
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
    NetworkClient.shared.removeCache(forKey: "config|" + input)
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
      assignItems([])
      sites = []
      embeddedLiveGroups = []
      mergeLiveGroups()  // 保留手动 m3u 源直播
      parses = []
      sourceName = ""
      clearCache()
      state = .failed("尚未导入订阅源，请到「我的 · 订阅源」导入")
    } else {
      // 仍有源：刷新内容，移除已删源的影片；走防抖入口避免删除卡顿。
      requestReloadAll()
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

  /// 批量追加源。reload=true 时保存后统一刷新一次；批量导入可传 false，由调用方最后 reloadAll，
  /// 避免逐条 addSource 触发多次 reload 风暴。
  func addSources(_ sources: [TVSource], reload: Bool = true) {
    for s in sources { addSource(name: s.name, input: s.input) }
    if reload { requestReloadAll() }
  }

  /// 追加一个源并刷新（不覆盖已有源）。走防抖入口，避免逐条添加触发重载风暴。
  func applySource(_ source: TVSource) {
    addSource(name: source.name, input: source.input)
    requestReloadAll()
  }

  /// 统一防抖重载入口：所有"全量刷新"触发点（导入完成 / 选源 / 点 TV / 小豆指令）
  /// 都走这里。300ms 内的多次请求合并成一次，避免多套上百站点的请求洪流叠满主线程。
  func requestReloadAll(immediate: Bool = false) {
    reloadCoalesceWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.reloadCoalesceWork = nil
      self.reloadAll()
    }
    reloadCoalesceWork = work
    if immediate {
      DispatchQueue.main.async(execute: work)
    } else {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }
  }

  /// 按「当前使用源」加载：选中某条时只加载该条（mm activeSite 语义）；
  /// 未选择（空）时保持旧行为，合并全部已保存源。
  func reloadAll() {
    reloadCoalesceWork?.cancel()
    reloadCoalesceWork = nil
    let saved = activeSources()
    let gen = nextGeneration()
    if items.isEmpty { state = .loading }
    fetchedSiteAPIs = []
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
    // 配置解析拿到 sites 后立刻拉点播；直播在后台并行，互不阻塞。
    resolveAllConfigs(from: saved, generation: gen) { [weak self] in
      guard let strongSelf = self, strongSelf.loadGeneration == gen else { return }
      strongSelf.fetchAllItems(silent: false, generation: gen)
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

  /// 入口代表封面缓存：body 每次重绘都会调用 cover(forEntry:)，而它原本每次全表
  /// filter + 排序，items 几千条时是首页卡顿来源。结果只在 assignItems 时失效。
  private var entryCoverCache: [String: String] = [:]

  /// 某个入口的代表封面：在该入口的真实影片里取一张有海报的图。
  /// 不同入口用不同偏移量取图，保证「剧集」「电影」卡片不会显示同一张海报（用户反馈点）。
  func cover(forEntry entry: String) -> String {
    if let cached = entryCoverCache[entry] { return cached }
    let pool = items(forEntry: entry).filter { !$0.pic.isEmpty }
    guard !pool.isEmpty else { return "" }
    // 用入口名的哈希做稳定偏移，让各门类落到不同海报。
    let hash = entry.unicodeScalars.reduce(0) { $0 + Int($1.value) }
    let offset = abs(hash) % pool.count
    // 只取偏移位置起的一张有效图，不再构造整个重排数组（O(n) → 最多 O(n) 但零额外分配）。
    var result = ""
    for step in 0..<pool.count {
      let it = pool[(offset + step) % pool.count]
      let url = CoverImage.absolute(it.pic, base: it.pic)
      if !url.isEmpty { result = url; break }
    }
    entryCoverCache[entry] = result
    return result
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
  private func resolveFirstValidConfig(
    from sources: [TVSource],
    generation: UInt64? = nil,
    done: @escaping () -> Void
  ) {
    resolveAllConfigs(from: sources, generation: generation, done: done)
  }

  /// 并行拉取所有订阅配置，取站点/直播/解析器的并集（多源共存，任一源失败不影响其他源）。
  /// 配置请求走 NetworkClient 的 TTL 缓存（300s）+ 全局闸门 + in-flight 合并。
  private func resolveAllConfigs(
    from sources: [TVSource],
    generation: UInt64? = nil,
    done: @escaping () -> Void
  ) {
    let gen = generation ?? loadGeneration
    let group = DispatchGroup()
    let lock = NSLock()
    var allSites: [MaccmsSite] = []
    var allLives: [LiveGroup] = []
    var allParses: [VodParse] = []
    var allLiveURLs: [String] = []
    var names: [String] = []

    for source in sources {
      group.enter()
      NetworkClient.shared.fetchData(
        source.input,
        cacheKey: "config|" + source.input,
        ttl: NetworkClient.TTL.config,
        priority: .interactive,
        timeout: 6,
        retries: 0
      ) { [weak self] data in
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
      }
    }

    group.notify(queue: .main) { [weak self] in
      guard let strongSelf = self else { done(); return }
      guard gen == strongSelf.loadGeneration else { done(); return }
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
      strongSelf.schedulePersist()

      // P0-1：配置里 lives[].url 刚入库，直播并行后台加载，但绝不阻塞点播列表。
      // 慢直播源最多拖 6s（loadLiveChannels 内部总超时），点播这里立即 done()。
      strongSelf.loadLiveChannels { }
      done()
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
        if ok { strongSelf.schedulePersist() }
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
      let name = VodItem.firstString(raw["type_name"], raw["name"], raw["class"])
      guard !name.isEmpty else { return nil }
      return VodCategory(id: VodItem.firstString(raw["type_id"], raw["id"]), name: name)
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

  /// 分类名 → type_id（F5 按需加载用）；找不到返回空串。
  func categoryID(for name: String) -> String {
    vodCategories.first { $0.name == name }?.id ?? ""
  }

  /// 按真实分类名精确匹配（不再用关键词 contains 模糊猜测，避免"喜剧片"被剧集吞）。
  func items(inCategory category: String) -> [VodItem] {
    guard !category.isEmpty, category != "全部" else { return items }
    return categoryIndex[category] ?? []
  }

  // F5：分类按需加载（空分类 chip 点开才拉，不阻塞首屏）
  private var categoryLoading: Set<String> = []
  private var categoryCallbacks: [String: [(Bool) -> Void]] = [:]

  /// 按需加载某个分类：已有数据直接 done(true)；否则向前 8 个站点请求 ac=list&tid。
  /// 同 categoryID 的并发请求合并；失败不修改现有 items。
  func loadCategoryIfNeeded(categoryID: String, categoryName: String, done: @escaping (Bool) -> Void) {
    if !items(inCategory: categoryName).isEmpty {
      done(true)
      return
    }
    if categoryLoading.contains(categoryID) {
      categoryCallbacks[categoryID, default: []].append(done)
      return
    }
    categoryLoading.insert(categoryID)
    categoryCallbacks[categoryID, default: []].append(done)

    let now = Date()
    let targets = sites.filter { site in
      guard let until = failedSites[site.api]?.addingTimeInterval(siteBackoff) else { return true }
      return until <= now
    }.prefix(8).map { $0 }
    guard !targets.isEmpty else {
      finishCategory(categoryID, success: false)
      return
    }
    let group = DispatchGroup()
    let lock = NSLock()
    var collected: [VodItem] = []
    for site in targets {
      guard let url = endpoint(site: site, params: ["ac": "list", "tid": categoryID, "pg": "1"]) else { continue }
      group.enter()
      NetworkClient.shared.fetchText(
        url.absoluteString,
        cacheKey: site.api + "|cat|" + categoryID + "|1",
        ttl: NetworkClient.TTL.list,
        priority: .interactive,
        timeout: 6,
        retries: 0
      ) { [weak self] text in
        defer { group.leave() }
        guard let strongSelf = self, let text, !text.isEmpty else { return }
        let data = Data(text.utf8)
        let parsed = site.isXML
          ? strongSelf.parseItemsXML(data: data, base: site.api, site: site)
          : strongSelf.parseItemsJSON(data: data, base: site.api, site: site)
        lock.lock()
        collected.append(contentsOf: parsed)
        strongSelf.failedSites.removeValue(forKey: site.api)
        lock.unlock()
      }
    }
    group.notify(queue: .main) { [weak self] in
      guard let strongSelf = self else { return }
      guard !collected.isEmpty else {
        strongSelf.finishCategory(categoryID, success: false)
        return
      }
      // 按 itemKey 去重追加到现有 items，保序且不覆盖已有数据。
      var seen = Set(strongSelf.items.map { strongSelf.itemKey($0) })
      var merged = strongSelf.items
      for item in collected where seen.insert(strongSelf.itemKey(item)).inserted {
        merged.append(item)
      }
      strongSelf.assignItems(merged)
      strongSelf.schedulePersist()
      strongSelf.finishCategory(categoryID, success: true)
    }
  }

  private func finishCategory(_ categoryID: String, success: Bool) {
    categoryLoading.remove(categoryID)
    let callbacks = categoryCallbacks.removeValue(forKey: categoryID) ?? []
    DispatchQueue.main.async { callbacks.forEach { $0(success) } }
  }

  // MARK: - maccms 列表拉取

  private func fetchAllItems(
    silent: Bool = false,
    generation: UInt64? = nil
  ) {
    let gen = generation ?? loadGeneration
    guard gen == loadGeneration else { return }
    let baseline = items
    let lock = NSLock()
    // 失败退避不再因非静默刷新整体清空：只由 clearCache/reset 或站点成功结果解除。
    // 多源场景下站点可达数百，全部并发拉取会把主线程回调与解析拖垮；按硬上限截断。
    let targets = Array(sites.prefix(maxFetchSites))
    let targetAPIs = Set(targets.map { $0.api })
    fetchedSiteAPIs.formUnion(targetAPIs)
    guard !targets.isEmpty else {
      if !silent, items.isEmpty {
        state = .failed("未找到可用采集站，请到「我的 · 订阅源」添加")
      }
      return
    }

    let group = DispatchGroup()
    var slotResults = [[VodItem]](repeating: [], count: targets.count)
    var collectedCategories: [VodCategory] = []
    var dirty = false
    var mergeWork: DispatchWorkItem?

    // 按站点索引稳定归并 + 去重，生成展示顺序。
    func merged(from slots: [[VodItem]]) -> [VodItem] {
      var seen: Set<String> = []
      var out: [VodItem] = []
      for slot in slots {
        // 站内唯一用 (siteApi, vodId)：不同站撞号不再互相挤掉。
        for item in slot where seen.insert(itemKey(item)).inserted {
          out.append(item)
        }
      }
      return out
    }

    /// 每 280ms 最多合并一次；站点回调只写 slot + 标 dirty，合并全部离开主线程。
    func scheduleMerge() {
      lock.lock()
      guard mergeWork == nil else { lock.unlock(); return }
      let work = DispatchWorkItem { [weak self] in
        guard let self else { return }
        lock.lock()
        mergeWork = nil
        guard dirty, gen == self.loadGeneration else { lock.unlock(); return }
        dirty = false
        let slots = slotResults
        lock.unlock()
        let snapshot = self.mergedWithBaseline(merged(from: slots), baseline, targetAPIs)
        DispatchQueue.main.async {
          self.applyIncremental(snapshot, silent: silent, generation: gen)
        }
      }
      mergeWork = work
      lock.unlock()
      computeQueue.asyncAfter(deadline: .now() + 0.28, execute: work)
    }

    for (index, site) in targets.enumerated() {
      let now = Date()
      lock.lock()
      let backoffUntil = failedSites[site.api]?.addingTimeInterval(siteBackoff) ?? Date.distantPast
      lock.unlock()
      if backoffUntil > now { continue }  // 退避期站点不参与本轮。

      guard let url = endpoint(site: site, params: ["ac": "list"]) else { continue }
      let cacheKey = site.api + "|home"
      lock.lock()
      let hit = cache[cacheKey]
      lock.unlock()
      if let hit, Date().timeIntervalSince(hit.date) < cacheTTL {
        // 命中缓存也只收集到 slot，统一交给 computeQueue 合并一次。
        lock.lock()
        slotResults[index] = hit.items
        dirty = true
        lock.unlock()
        scheduleMerge()
        continue
      }
      group.enter()
      NetworkClient.shared.fetchText(
        url.absoluteString,
        cacheKey: site.api + "|list",
        ttl: NetworkClient.TTL.list,
        priority: .background,
        timeout: 5,
        retries: 0
      ) { [weak self] text in
        defer { group.leave() }
        guard let strongSelf = self, gen == strongSelf.loadGeneration else { return }
        guard let text, !text.isEmpty else {
          lock.lock()
          strongSelf.failedSites[site.api] = Date().addingTimeInterval(Double.random(in: 0...30))
          lock.unlock()
          return
        }
        let data = Data(text.utf8)
        let parsed = site.isXML
          ? strongSelf.parseItemsXML(data: data, base: site.api, site: site)
          : strongSelf.parseItemsJSON(data: data, base: site.api, site: site)
        // 真实分类：与列表同一次 ac=list 响应里解析 class[]，按站点索引归并。
        let cats = strongSelf.parseCategories(data: data, isXML: site.isXML)
        lock.lock()
        if !parsed.isEmpty {
          strongSelf.cache[cacheKey] = (date: Date(), items: parsed)
          slotResults[index] = parsed
          dirty = true
          strongSelf.failedSites.removeValue(forKey: site.api)
        }
        collectedCategories.append(contentsOf: cats)
        lock.unlock()
        scheduleMerge()
      }
    }

    group.notify(queue: computeQueue) { [weak self] in
      guard let strongSelf = self, gen == strongSelf.loadGeneration else { return }
      lock.lock()
      mergeWork?.cancel()
      mergeWork = nil
      let slots = slotResults
      let cats = collectedCategories
      lock.unlock()
      // 最终合并 / 封面闸门 / 分类去重全部在后台队列完成。
      let final = strongSelf.mergedWithBaseline(merged(from: slots), baseline, targetAPIs)
      let stable = strongSelf.restorePicQuality(final, from: baseline, allowedAPIs: targetAPIs)
      var unique: [VodCategory] = []
      if !cats.isEmpty {
        var seenCat = Set<String>()
        unique = cats.filter { seenCat.insert($0.name).inserted }
      }
      DispatchQueue.main.async {
        guard gen == strongSelf.loadGeneration else { return }
        // 结果立即应用，并取消尚在排队的节流任务，避免旧快照回写。
        strongSelf.applyWork?.cancel()
        strongSelf.applyWork = nil
        strongSelf.pendingApply = nil
        if !unique.isEmpty { strongSelf.vodCategories = unique }
        if !stable.isEmpty { strongSelf.assignItems(stable) }
        if strongSelf.items.isEmpty {
          if !silent { strongSelf.state = .failed("暂时没有加载到内容，下拉重试") }
        } else if case .loading = strongSelf.state {
          strongSelf.state = .loaded
        }
        strongSelf.schedulePersist()
      }
    }
  }

  /// 增量应用：首个站点返回就把状态切到 loaded；280ms 内的多次快照只落一次。
  private func applyIncremental(_ newItems: [VodItem], silent: Bool, generation: UInt64) {
    guard !newItems.isEmpty, generation == loadGeneration else { return }
    pendingApply = newItems
    pendingApplySilent = silent
    applyWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let strongSelf = self, let snapshot = strongSelf.pendingApply,
            generation == strongSelf.loadGeneration else { return }
      strongSelf.pendingApply = nil
      strongSelf.applyWork = nil
      strongSelf.assignItems(snapshot)
      // 兜底：只要已有内容且仍在 loading 就切 loaded，静默刷新也不再长时间卡在加载态。
      if !strongSelf.items.isEmpty, case .loading = strongSelf.state {
        strongSelf.state = .loaded
      }
    }
    applyWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
  }

  /// 合并规则：
  /// 1) 站内按 (siteApi, vodId) 唯一，避免跨站撞号互相挤掉；
  /// 2) 跨站按规范化片名归并，封面非空优先，平手取槽位靠前；
  /// 3) 落选者记入 altSources，供详情页全源线路聚合；
  /// 4) baseline 只回补当前生效站点（或旧缓存空 siteApi）的条目，且按规范化片名判重，
  ///    同名不再追加第二张卡片，只给已有条目补封面。
  fileprivate func mergedWithBaseline(
    _ snapshot: [VodItem],
    _ baseline: [VodItem],
    _ allowedAPIs: Set<String>
  ) -> [VodItem] {
    var slots: [[VodItem]] = []
    var slotIndexByKey: [String: Int] = [:]
    var merged: [VodItem] = []
    var nameIndex: [String: Int] = [:]

    func absorb(_ item: VodItem, slot: Int) {
      let siteKey = itemKey(item)
      // 站内唯一：同一站同一 id 只保留第一次出现的条目。
      if slotIndexByKey[siteKey] != nil { return }
      slotIndexByKey[siteKey] = slot
      let norm = Self.normalizedTitle(item.name)
      var target = item
      if !norm.isEmpty, let at = nameIndex[norm] {
        let winner = merged[at]
        let shouldReplace = winner.pic.isEmpty && !item.pic.isEmpty
        if shouldReplace {
          // 好封面胜出，但保留胜出者的站点身份；落选者进入 altSources（Set 去重 O(1)）。
          var refs = item.altSources
          var refSet = Set(refs)
          if !winner.siteApi.isEmpty || !winner.id.isEmpty {
            let ref = VodSourceRef(siteApi: winner.siteApi, vodId: winner.id, siteName: winner.siteName)
            if refSet.insert(ref).inserted { refs.append(ref) }
          }
          target = item.withAltSources(refs)
          merged[at] = target
          slots[slot].append(target)
          return
        }
        var refs = winner.altSources
        var refSet = Set(refs)
        let ref = VodSourceRef(siteApi: item.siteApi, vodId: item.id, siteName: item.siteName)
        if refSet.insert(ref).inserted { refs.append(ref) }
        merged[at] = winner.withAltSources(refs)
        return
      }
      if !norm.isEmpty { nameIndex[norm] = merged.count }
      merged.append(target)
      slots[slot].append(target)
    }

    // snapshot 本身已按站点槽位顺序排好；这里按槽位分组做站内唯一。
    for item in snapshot {
      let slot = slots.count
      slots.append([])
      absorb(item, slot: slot)
    }
    // 为了跨站归并时"平手取槽位靠前"，按每项的站点 api 归位槽位。
    // 上面的 append 顺序等价于原 snapshot 顺序；槽位号只用于稳定性判断。
    var result = merged
    var seen = Set(result.map { itemKey($0) })
    var baselineNameIndex: [String: Int] = [:]
    for (index, item) in result.enumerated() {
      let norm = Self.normalizedTitle(item.name)
      if !norm.isEmpty { baselineNameIndex[norm] = index }
    }
    for old in baseline {
      // 已删除源 / 切单源后不在本轮 targets 里的条目绝不回补，避免被 persistCache 固化。
      guard old.siteApi.isEmpty || allowedAPIs.contains(old.siteApi) else { continue }
      guard seen.insert(itemKey(old)).inserted else { continue }
      let norm = Self.normalizedTitle(old.name)
      if !norm.isEmpty, let at = baselineNameIndex[norm] {
        // 同名跨站只保留一条；仅在本轮条目缺封面时继承 baseline 封面。
        if result[at].pic.isEmpty, !old.pic.isEmpty {
          result[at] = result[at].withPic(old.pic)
        }
        continue
      }
      if !norm.isEmpty { baselineNameIndex[norm] = result.count }
      result.append(old)
    }
    // 一次性建两张 baseline 查表，替代结尾的 O(N×M) first(where:) 扫描。
    var byKey: [String: String] = [:]
    var byNorm: [String: String] = [:]
    for old in baseline {
      guard !old.pic.isEmpty, old.siteApi.isEmpty || allowedAPIs.contains(old.siteApi) else { continue }
      byKey[itemKey(old)] = old.pic
      let norm = Self.normalizedTitle(old.name)
      if !norm.isEmpty, byNorm[norm] == nil { byNorm[norm] = old.pic }
    }
    return result.map { item in
      guard item.pic.isEmpty else { return item }
      var good = byKey[itemKey(item)]
      let norm = Self.normalizedTitle(item.name)
      if good == nil, !norm.isEmpty { good = byNorm[norm] }
      return good.map { item.withPic($0) } ?? item
    }
  }

  /// 片名规范化：trim、全角转半角、去所有空白，用于跨站同名归并。
  fileprivate static func normalizedTitle(_ raw: String) -> String {
    var out = ""
    for scalar in raw.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars {
      var value = scalar.value
      if value >= 0xFF01 && value <= 0xFF5E { value -= 0xFEE0 }
      if value == 0x3000 { value = 0x20 }
      guard let normalized = UnicodeScalar(value), !Character(normalized).isWhitespace else { continue }
      out.append(Character(normalized))
    }
    return out.lowercased()
  }

  /// 最终质量闸门：本轮有效封面数少于基线时，把仍生效站点的有封面条目补回再持久化。
  /// 与 mergedWithBaseline 同样按生效站点过滤，并按规范化片名判重，避免删源后"复活"或重复卡片。
  private func restorePicQuality(
    _ current: [VodItem],
    from baseline: [VodItem],
    allowedAPIs: Set<String>
  ) -> [VodItem] {
    let eligible = baseline.filter { $0.siteApi.isEmpty || allowedAPIs.contains($0.siteApi) }
    let currentPics = current.filter { !$0.pic.isEmpty }.count
    let baselinePics = eligible.filter { !$0.pic.isEmpty }.count
    guard currentPics < baselinePics else { return current }
    var out = current
    var seen = Set(out.map { itemKey($0) })
    var nameIndex: [String: Int] = [:]
    for (index, item) in out.enumerated() {
      let norm = Self.normalizedTitle(item.name)
      if !norm.isEmpty { nameIndex[norm] = index }
    }
    for old in eligible where !old.pic.isEmpty {
      let norm = Self.normalizedTitle(old.name)
      if !norm.isEmpty, let at = nameIndex[norm] {
        if out[at].pic.isEmpty { out[at] = out[at].withPic(old.pic) }
        continue
      }
      if seen.insert(itemKey(old)).inserted {
        if !norm.isEmpty { nameIndex[norm] = out.count }
        out.append(old)
      }
    }
    return out
  }

  fileprivate func itemKey(_ item: VodItem) -> String {
    // 站内核对身份用 siteApi|vodId；siteApi 为空的旧缓存退化为 id。
    "\(item.siteApi)|\(item.id)"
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

  private func parseItemsJSON(
    data: Data,
    base: String = "",
    site: MaccmsSite? = nil
  ) -> [VodItem] {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any] else { return [] }
    // 容错 list：数组 / 单字典 / 混合都能解析（对齐 V2 `_asList`）。
    let list = VodItem.asList(dict["list"])
    return list.compactMap { raw -> VodItem? in
      guard var item = VodItem(json: raw) else { return nil }
      item.siteApi = site?.api ?? ""
      item.siteName = site?.name ?? ""
      item.pic = Self.normalizePic(item.pic, base: base)
      return item
    }
  }

  /// 解析 maccms XML（`at/xml`）：用 XMLParser 提取 <video> 节点字段。
  private func parseItemsXML(
    data: Data,
    base: String = "",
    site: MaccmsSite? = nil
  ) -> [VodItem] {
    let parser = XMLItemsParser()
    guard parser.parse(data) else { return [] }
    return parser.items.map { original in
      var item = original
      item.siteApi = site?.api ?? ""
      item.siteName = site?.name ?? ""
      item.pic = Self.normalizePic(item.pic, base: base)
      return item
    }
  }

  /// 封面规范化：trim → `//` 补 scheme → 相对路径按站点 api 补全。
  private static func normalizePic(_ raw: String, base: String) -> String {
    var pic = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !pic.isEmpty else { return "" }
    if pic.hasPrefix("//") { pic = "https:" + pic }
    guard !pic.hasPrefix("http://"), !pic.hasPrefix("https://") else { return pic }
    if base.isEmpty { return pic }
    return NetworkClient.absolutePic(pic, base: base)
  }

  // MARK: - 搜索

  /// 跨站点搜索（ac=detail&wd）— 渐进式返回。
  ///
  /// 旧实现等 DispatchGroup.notify（所有站点 + interactive 通道排队）才回调一次：
  /// 15+ 源下慢源 6s 超时会排到 12s+，首屏长时间空白，调试桥 8s 直接超时。
  /// 现在：首个有结果的站点 0.12s 内即刷新 UI，后续结果增量追加；
  /// 单源 3.5s 超时、整轮 4.5s 硬收口，超时源写入退避供下一轮跳过。
  func search(
    keyword: String,
    onUpdate: @escaping ([VodItem]) -> Void,
    onFinish: (() -> Void)? = nil
  ) {
    let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else {
      DispatchQueue.main.async { onUpdate([]); onFinish?() }
      return
    }
    // sites 本身就是当前生效源（单源/全部）解析出的站点集合；退避期内的死源直接跳过。
    let now = Date()
    let targets = sites.filter { site in
      guard let until = failedSites[site.api]?.addingTimeInterval(siteBackoff) else { return true }
      return until <= now
    }
    guard !targets.isEmpty else {
      DispatchQueue.main.async { onUpdate([]); onFinish?() }
      return
    }

    let lock = NSLock()
    var collected: [VodItem] = []
    var seen: Set<String> = []
    var settled = false
    var latestSnapshot: [VodItem] = []
    var flushWork: DispatchWorkItem?

    func publish(_ snapshot: [VodItem]) {
      DispatchQueue.main.async { onUpdate(snapshot) }
    }

    func schedulePublish() {
      lock.lock()
      flushWork?.cancel()
      let work = DispatchWorkItem {
        lock.lock()
        let snapshot = latestSnapshot
        lock.unlock()
        publish(snapshot)
      }
      flushWork = work
      lock.unlock()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    func finish() {
      lock.lock()
      guard !settled else { lock.unlock(); return }
      settled = true
      flushWork?.cancel()
      let snapshot = latestSnapshot
      lock.unlock()
      DispatchQueue.main.async {
        onUpdate(snapshot)
        onFinish?()
      }
    }

    // 4.5s 硬窗口：到点即收口，不让最后一个慢源拖住用户。
    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 4.5) { finish() }

    for site in targets {
      guard let url = endpoint(site: site, params: ["ac": "detail", "wd": q]) else { continue }
      NetworkClient.shared.fetchText(
        url.absoluteString,
        cacheKey: site.api + "|search|" + q,
        ttl: NetworkClient.TTL.search,
        priority: .interactive,
        timeout: 3.5,
        retries: 0
      ) { [weak self] text in
        guard let text, !text.isEmpty else {
          lock.lock(); self?.failedSites[site.api] = Date(); lock.unlock()
          return
        }
        guard let strongSelf = self else { return }
        let data = Data(text.utf8)
        let parsed = site.isXML
          ? strongSelf.parseItemsXML(data: data, base: site.api, site: site)
          : strongSelf.parseItemsJSON(data: data, base: site.api, site: site)
        guard !parsed.isEmpty else { return }
        lock.lock()
        guard !settled else { lock.unlock(); return }
        for item in parsed where seen.insert(strongSelf.itemKey(item)).inserted {
          collected.append(item)
        }
        // 标题命中关键词的排前面，避免无关结果占首屏。
        latestSnapshot = strongSelf.rankSearchResults(collected, keyword: q)
        strongSelf.failedSites.removeValue(forKey: site.api)
        lock.unlock()
        schedulePublish()
      }
    }
  }

  /// 兼容单次回调接口：首个有效结果或 4.5s 收口时回调一次，不再等全源。
  func search(keyword: String, done: @escaping ([VodItem]) -> Void) {
    let lock = NSLock()
    var delivered = false
    search(keyword: keyword, onUpdate: { items in
      guard !items.isEmpty else { return }
      lock.lock()
      let first = !delivered
      delivered = true
      lock.unlock()
      if first { done(items) }
    }, onFinish: {
      lock.lock()
      let first = !delivered
      delivered = true
      lock.unlock()
      if first { done([]) }
    })
  }

  private func rankSearchResults(_ items: [VodItem], keyword: String) -> [VodItem] {
    let q = keyword.lowercased()
    return items.enumerated().sorted { a, b in
      let na = a.element.name.lowercased()
      let nb = b.element.name.lowercased()
      let sa = na == q ? 2 : (na.contains(q) ? 1 : 0)
      let sb = nb == q ? 2 : (nb.contains(q) ? 1 : 0)
      if sa != sb { return sa > sb }
      return a.offset < b.offset
    }.map(\.element)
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
          ? strongSelf.parseDetailXML(data: data, fallbackID: id, base: site.api, site: site)
          : strongSelf.parseDetailJSON(data: data, fallbackID: id, base: site.api, site: site)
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

  // MARK: - 全源线路聚合（详情页：所有源里同一部片的线路，标源名）

  /// 渐进回调：主站线路先到先显示，其余站点按槽位顺序追加；失败 / 超时静默跳过。
  /// - finished=false：还有站点在聚合；finished=true：全部结束。
  func aggregatedDetail(
    for item: VodItem,
    onUpdate: @escaping (_ lines: [VodPlayLine], _ meta: AggregateMeta, _ finished: Bool) -> Void
  ) {
    aggregateGeneration += 1
    let token = aggregateGeneration
    let key = Self.normalizedTitle(item.name)
    if let hit = aggregateCache[key],
       Date().timeIntervalSince(hit.at) < NetworkClient.TTL.detail {
      DispatchQueue.main.async { onUpdate(hit.lines, hit.meta, true) }
      return
    }

    let now = Date()
    let lock = NSLock()
    let availableSites = sites.filter { site in
      guard let until = failedSites[site.api]?.addingTimeInterval(siteBackoff) else { return true }
      return until <= now
    }
    let siteByAPI = Dictionary(availableSites.map { ($0.api, $0) }, uniquingKeysWith: { first, _ in first })

    struct DetailTarget {
      let api: String
      let vodID: String
      let siteName: String
      let isMain: Bool
    }
    var targets: [DetailTarget] = []
    var seenTarget = Set<String>()
    func addTarget(_ api: String, _ vodID: String, _ siteName: String, _ isMain: Bool) {
      guard !api.isEmpty, !vodID.isEmpty, siteByAPI[api] != nil else { return }
      let identity = api + "#" + vodID
      guard seenTarget.insert(identity).inserted else { return }
      targets.append(DetailTarget(api: api, vodID: vodID, siteName: siteName, isMain: isMain))
    }
    addTarget(item.siteApi, item.id, item.siteName, true)
    for ref in item.altSources {
      addTarget(ref.siteApi, ref.vodId, ref.siteName, false)
    }

    // 历史条目没有 altSources 时才回退 wd 标题搜索，且最多 5 个非主站。
    let useTitleFallback = targets.isEmpty
    var ordered: [MaccmsSite] = []
    if useTitleFallback {
      let mainSite = availableSites.first { $0.api == item.siteApi } ?? availableSites.first
      if let mainSite { ordered.append(mainSite) }
      ordered.append(contentsOf: availableSites.filter { $0.api != mainSite?.api }.prefix(5))
      guard !ordered.isEmpty else {
        DispatchQueue.main.async { onUpdate([], AggregateMeta(), true) }
        return
      }
    }

    var snapshots: [String: [VodPlayLine]] = [:]
    var meta = AggregateMeta()
    let group = DispatchGroup()

    func emit(finished: Bool) {
      // 字典遍历必须在锁内完成：回调线程上无锁读 snapshots 会与写并发崩溃。
      lock.lock()
      var out: [VodPlayLine] = []
      var seen: Set<String> = []
      func append(_ lines: [VodPlayLine]) {
        for line in lines {
          let signature = line.episodes.map { $0.url }.joined(separator: "|")
          guard seen.insert(signature).inserted else { continue }
          out.append(line)
        }
      }
      if useTitleFallback {
        for site in ordered {
          guard let lines = snapshots[site.api] else { continue }
          append(lines)
        }
      } else {
        for target in targets {
          guard let lines = snapshots[target.api + "#" + target.vodID] else { continue }
          append(lines)
        }
      }
      let metaSnapshot = meta
      lock.unlock()
      DispatchQueue.main.async {
        guard token == self.aggregateGeneration else { return }
        onUpdate(out, metaSnapshot, finished)
        if finished, !out.isEmpty {
          self.aggregateCache[key] = AggregateCacheEntry(at: Date(), lines: out, meta: metaSnapshot)
        }
      }
    }

    if useTitleFallback {
      for site in ordered {
        group.enter()
        let isMain = site.api == ordered.first?.api
        let params: [String: String] = isMain && !item.id.isEmpty
          ? ["ac": "detail", "ids": item.id]
          : ["ac": "detail", "wd": item.name]
        guard let url = endpoint(site: site, params: params) else {
          group.leave()
          continue
        }
        let cacheKey = site.api + "|agg|" + key + "|" + (isMain ? "ids" : "wd")
        NetworkClient.shared.fetchText(
          url.absoluteString, cacheKey: cacheKey, ttl: NetworkClient.TTL.detail,
          priority: .interactive, timeout: 6, retries: 0
        ) { [weak self] text in
          guard let self else { group.leave(); return }
          var lines: [VodPlayLine] = []
          var siteMeta = AggregateMeta()
          let missingIDs: [String]
          if let text, !text.isEmpty {
            let result = self.parseAggregateRows(
              data: Data(text.utf8), site: site,
              expectedName: item.name, expectedYear: item.year
            )
            lines = result.lines
            missingIDs = result.missingIDs
            if isMain { siteMeta = AggregateMeta(content: result.content, pic: result.pic) }
          } else {
            missingIDs = []
          }

          func finishSite() {
            lock.lock()
            snapshots[site.api] = lines
            if isMain {
              if !siteMeta.content.isEmpty { meta.content = siteMeta.content }
              if !siteMeta.pic.isEmpty { meta.pic = siteMeta.pic }
            }
            lock.unlock()
            emit(finished: false)
            group.leave()
          }

          guard !missingIDs.isEmpty else { finishSite(); return }
          let nestedGroup = DispatchGroup()
          let nestedLock = NSLock()
          for vid in missingIDs {
            guard let nestedURL = self.endpoint(site: site, params: ["ac": "detail", "ids": vid]) else { continue }
            nestedGroup.enter()
            NetworkClient.shared.fetchText(
              nestedURL.absoluteString,
              cacheKey: site.api + "|detail|" + vid,
              ttl: NetworkClient.TTL.detail,
              priority: .interactive,
              timeout: 6,
              retries: 0
            ) { nestedText in
              defer { nestedGroup.leave() }
              guard let nestedText, !nestedText.isEmpty else { return }
              let data = Data(nestedText.utf8)
              let parsed = site.isXML
                ? self.parseDetailXML(data: data, fallbackID: vid, base: site.api, site: site)
                : self.parseDetailJSON(data: data, fallbackID: vid, base: site.api, site: site)
              guard let detail = parsed, self.nameMatches(detail.name, item.name) else { return }
              nestedLock.lock()
              lines.append(contentsOf: detail.lines)
              if isMain {
                if !detail.content.isEmpty { siteMeta.content = detail.content }
                if !detail.pic.isEmpty { siteMeta.pic = detail.pic }
              }
              nestedLock.unlock()
            }
          }
          nestedGroup.notify(queue: .global(qos: .utility)) { finishSite() }
        }
      }
    } else {
      for target in targets {
        guard let site = siteByAPI[target.api],
              let url = endpoint(site: site, params: ["ac": "detail", "ids": target.vodID]) else { continue }
        group.enter()
        let snapshotKey = target.api + "#" + target.vodID
        NetworkClient.shared.fetchText(
          url.absoluteString,
          cacheKey: target.api + "|detail|" + target.vodID,
          ttl: NetworkClient.TTL.detail,
          priority: .interactive,
          timeout: 6,
          retries: 0
        ) { [weak self] text in
          defer { group.leave() }
          guard let self else { return }
          var lines: [VodPlayLine] = []
          var siteMeta = AggregateMeta()
          if let text, !text.isEmpty {
            let data = Data(text.utf8)
            let parsed = site.isXML
              ? self.parseDetailXML(data: data, fallbackID: target.vodID, base: site.api, site: site)
              : self.parseDetailJSON(data: data, fallbackID: target.vodID, base: site.api, site: site)
            if let parsed, self.nameMatches(parsed.name, item.name) {
              lines = parsed.lines.map { line in
                var tagged = line
                if tagged.sourceName.isEmpty {
                  tagged.sourceName = target.siteName.isEmpty ? Self.displaySiteName(site) : target.siteName
                }
                return tagged
              }
              if target.isMain {
                siteMeta = AggregateMeta(
                  content: parsed.content,
                  pic: Self.normalizePic(parsed.pic, base: site.api)
                )
              }
            }
          }
          lock.lock()
          snapshots[snapshotKey] = lines
          if target.isMain {
            if !siteMeta.content.isEmpty { meta.content = siteMeta.content }
            if !siteMeta.pic.isEmpty { meta.pic = siteMeta.pic }
          }
          lock.unlock()
          emit(finished: false)
        }
      }
    }

    group.notify(queue: .main) {
      emit(finished: true)
    }
  }

  private struct AggregateParseResult {
    var lines: [VodPlayLine] = []
    var missingIDs: [String] = []
    var content: String = ""
    var pic: String = ""
  }

  /// 解析聚合响应：JSON list 多允许多个同名条目；XML 用 detail 解析器。
  private func parseAggregateRows(
    data: Data,
    site: MaccmsSite,
    expectedName: String,
    expectedYear: String
  ) -> AggregateParseResult {
    var result = AggregateParseResult()
    let sourceName = Self.displaySiteName(site)
    if site.isXML {
      let parser = XMLDetailParser(fallbackID: "")
      guard parser.parse(data), let detail = parser.detail,
            nameMatches(detail.name, expectedName) else { return result }
      let lines = detail.lines.map { line -> VodPlayLine in
        var tagged = line
        tagged.sourceApi = site.api
        tagged.sourceName = sourceName
        return tagged
      }
      result.content = detail.content
      result.pic = Self.normalizePic(detail.pic, base: site.api)
      if !lines.isEmpty {
        result.lines = lines
      } else if !detail.id.isEmpty {
        result.missingIDs = [detail.id]
      }
      return result
    }
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any] else { return result }
    for row in VodItem.asList(dict["list"]) {
      let title = VodItem.firstString(row["vod_name"], row["name"], row["title"])
      guard nameMatches(title, expectedName) else { continue }
      let year = VodItem.firstString(row["vod_year"], row["year"])
      guard Self.yearCompatible(year, expectedYear) else { continue }
      // 简介 / 大封面即使本行没有播放地址也要带回，主站命中后即可渐进显示。
      let content = VodItem.firstString(row["vod_content"], row["content"])
      if result.content.isEmpty, !content.isEmpty { result.content = content }
      let rawPic = VodItem.firstString(row["vod_pic"], row["pic"], row["vod_pic_thumb"],
                                       row["vod_pic_slide"], row["small_pic"])
      if result.pic.isEmpty, !rawPic.isEmpty {
        result.pic = Self.normalizePic(rawPic, base: site.api)
      }
      let playText = VodItem.firstString(row["vod_play_url"], row["play_url"])
      if !playText.isEmpty {
        let parsed = Self.parseLines(
          from: VodItem.firstString(row["vod_play_from"], row["play_from"]),
          text: playText, sourceApi: site.api, sourceName: sourceName
        )
        result.lines.append(contentsOf: parsed)
      } else {
        let vid = VodItem.firstString(row["vod_id"], row["id"])
        if !vid.isEmpty { result.missingIDs.append(vid) }
      }
    }
    return result
  }

  private func nameMatches(_ candidate: String, _ expected: String) -> Bool {
    let a = Self.normalizedTitle(candidate)
    let b = Self.normalizedTitle(expected)
    return !a.isEmpty && a == b
  }

  private static func yearCompatible(_ candidate: String, _ expected: String) -> Bool {
    guard !candidate.isEmpty, !expected.isEmpty else { return true }
    return candidate == expected
  }

  private static func displaySiteName(_ site: MaccmsSite) -> String {
    if !site.name.isEmpty { return site.name }
    return URL(string: site.api)?.host ?? site.api
  }

  private func parseDetailJSON(
    data: Data,
    fallbackID: String,
    base: String = "",
    site: MaccmsSite? = nil
  ) -> VodDetail? {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any] else { return nil }
    let list = VodItem.asList(dict["list"])
    guard let row = list.first else { return nil }
    let rawPic = VodItem.firstString(row["vod_pic"], row["pic"], row["vod_pic_thumb"],
                                     row["vod_pic_slide"], row["small_pic"])
    let sourceName = site?.name ?? ""
    let sourceApi = site?.api ?? ""
    return VodDetail(
      id: VodItem.firstString(row["vod_id"], row["id"]).isEmpty
        ? fallbackID : VodItem.firstString(row["vod_id"], row["id"]),
      name: {
        let n = VodItem.firstString(row["vod_name"], row["name"], row["title"])
        return n.isEmpty ? "未命名" : n
      }(),
      pic: Self.normalizePic(rawPic, base: base),
      content: VodItem.firstString(row["vod_content"], row["content"]),
      remarks: VodItem.firstString(row["vod_remarks"], row["remarks"], row["note"]),
      lines: Self.parseLines(
        from: VodItem.firstString(row["vod_play_from"], row["play_from"]),
        text: VodItem.firstString(row["vod_play_url"], row["play_url"]),
        sourceApi: sourceApi, sourceName: sourceName
      )
    )
  }

  private func parseDetailXML(
    data: Data,
    fallbackID: String,
    base: String = "",
    site: MaccmsSite? = nil
  ) -> VodDetail? {
    let parser = XMLDetailParser(fallbackID: fallbackID)
    guard parser.parse(data) else { return nil }
    guard var detail = parser.detail else { return nil }
    detail = VodDetail(id: detail.id, name: detail.name,
                       pic: Self.normalizePic(detail.pic, base: base),
                       content: detail.content, remarks: detail.remarks,
                       lines: detail.lines.map { line in
                         var tagged = line
                         tagged.sourceApi = site?.api ?? ""
                         tagged.sourceName = site?.name ?? ""
                         return tagged
                       })
    return detail
  }

  /// maccms 线路格式：from = "线路A$$$线路B"；url = "第1集$http...#第2集$http...$$$..."。
  fileprivate static func parseLines(
    from: String,
    text: String,
    sourceApi: String = "",
    sourceName: String = ""
  ) -> [VodPlayLine] {
    guard !text.isEmpty else { return [] }
    let froms = from.components(separatedBy: "$$$")
    let blocks = text.components(separatedBy: "$$$")
    var lines: [VodPlayLine] = []
    for (i, block) in blocks.enumerated() {
      let rawName = i < froms.count
        ? froms[i].trimmingCharacters(in: .whitespacesAndNewlines) : ""
      let lineName = rawName.isEmpty ? "线路 \(i + 1)" : rawName
      if let line = parseLineBlock(name: lineName, text: block,
                                   sourceApi: sourceApi, sourceName: sourceName) {
        lines.append(line)
      }
    }
    return lines
  }

  /// 单条线路块解析（`名称$地址#名称$地址`），JSON 与 XML 共用。
  fileprivate static func parseLineBlock(
    name: String,
    text: String,
    sourceApi: String = "",
    sourceName: String = ""
  ) -> VodPlayLine? {
    var episodes: [VodEpisode] = []
    for segment in text.components(separatedBy: "#") {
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
    guard !episodes.isEmpty else { return nil }
    return VodPlayLine(name: name, episodes: episodes,
                       sourceApi: sourceApi, sourceName: sourceName)
  }

  // MARK: - 网络

  /// 统一走 NetworkClient：放行自签证书、GBK 解码、okhttp UA、失败重试。
  private func fetchData(
    url: URL,
    cacheKey: String? = nil,
    ttl: TimeInterval = NetworkClient.TTL.config,
    priority: NetworkClient.Priority = .background,
    timeout: TimeInterval = 5,
    retries: Int = 0,
    done: @escaping (Data?) -> Void
  ) {
    NetworkClient.shared.fetchData(
      url.absoluteString, cacheKey: cacheKey, ttl: ttl,
      priority: priority, timeout: timeout, retries: retries, done: done
    )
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
      // at/xml 用 <id>/<name>/<pic>/<type>/<note>/<year>/<area>/<class>，
      // 兼容 maccms 的 vod_* 风格标签。多候选取第一个非空值。
      let value: ([String]) -> String = { keys in
        for key in keys {
          let text = self.current[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
          if !text.isEmpty { return text }
        }
        return ""
      }
      let id = value(["vod_id", "id"])
      if !id.isEmpty {
        let title = value(["vod_name", "name"])
        items.append(VodItem(
          id: id,
          name: title.isEmpty ? "未命名" : title,
          pic: value(["vod_pic", "pic", "vod_pic_thumb", "vod_pic_slide", "small_pic"]),
          remarks: value(["vod_remarks", "remarks", "note"]),
          category: value(["type_name", "vod_class", "type", "class"]),
          year: value(["vod_year", "year"]),
          area: value(["vod_area", "area"]),
          tag: value(["vod_tag", "tag", "vod_class", "class"])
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
  /// at/xml 详情常见 `<dl><dd flag="线路名">名称$地址#...</dd></dl>`。
  private var inDD = false
  private var ddFlag = ""
  private var ddText = ""
  private var ddLines: [VodPlayLine] = []

  init(fallbackID: String) { self.fallbackID = fallbackID }

  func parse(_ data: Data) -> Bool {
    let parser = XMLParser(data: data)
    parser.delegate = self
    return parser.parse()
  }

  func parser(_ parser: XMLParser, didStartElement name: String,
              namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String] = [:]) {
    let lower = name.lowercased()
    element = lower
    if lower == "video" { current = [:] }
    if lower == "dd" {
      inDD = true
      ddFlag = (attributes["flag"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      ddText = ""
    }
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) {
    if inDD {
      ddText += string
      return
    }
    guard !element.isEmpty else { return }
    current[element] = (current[element] ?? "") + string
  }

  func parser(_ parser: XMLParser, didEndElement name: String,
              namespaceURI: String?, qualifiedName qName: String?) {
    let lower = name.lowercased()
    if lower == "dd", inDD {
      let lineName = ddFlag.isEmpty ? "线路 \(ddLines.count + 1)" : ddFlag
      if let line = TVRepository.parseLineBlock(name: lineName, text: ddText) {
        ddLines.append(line)
      }
      inDD = false
      ddText = ""
      ddFlag = ""
      element = ""
      return
    }
    if lower == "video" {
      let value: ([String]) -> String = { keys in
        for key in keys {
          let s = self.current[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
          if !s.isEmpty { return s }
        }
        return ""
      }
      let id = value(["vod_id", "id"])
      let title = value(["vod_name", "name"])
      let legacyLines = TVRepository.parseLines(from: value(["vod_play_from", "play_from"]),
                                                text: value(["vod_play_url", "play_url"]))
      detail = VodDetail(
        id: id.isEmpty ? fallbackID : id,
        name: title.isEmpty ? "未命名" : title,
        pic: value(["vod_pic", "pic", "vod_pic_thumb", "small_pic"]),
        content: value(["vod_content", "content"]),
        remarks: value(["vod_remarks", "remarks", "note"]),
        lines: ddLines.isEmpty ? legacyLines : ddLines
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
